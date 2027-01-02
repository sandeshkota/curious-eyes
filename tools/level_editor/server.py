#!/usr/bin/env python3
"""Loopback-only level authoring server. Python 3.10+, standard library only."""
import argparse
import base64
import copy
import hashlib
import json
import math
import mimetypes
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import sys
import threading
from datetime import datetime, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlsplit

EDITOR = Path(__file__).resolve().parent
ROOT = EDITOR.parents[1]
PATTERN = "tools/level_editor/*"
IMAGE_EXTENSIONS = {".png", ".jpg", ".jpeg", ".webp", ".svg"}
ID = re.compile(r"[A-Za-z0-9_-]{1,100}\Z")
MARKER = "CE_EDITOR_VALIDATION "
MAX_BODY = 4 * 1024 * 1024
STATIC = {"": "index.html", "/": "index.html", "/app.js": "app.js", "/geometry.js": "geometry.js", "/editor_model.js": "editor_model.js", "/quality.js": "quality.js", "/editor_features.js": "editor_features.js", "/decoration_model.js": "decoration_model.js", "/level_generator.js": "level_generator.js", "/generator_ui.js": "generator_ui.js", "/generation_tools.js": "generation_tools.js", "/style.css": "style.css", "/publishing_ui.js": "publishing_ui.js"}


class Problem(Exception):
    def __init__(self, message, status=400, errors=None):
        super().__init__(message)
        self.status, self.errors = status, errors or []


def encode(data):
    return (json.dumps(data, indent=2, ensure_ascii=False, allow_nan=False) + "\n").encode()


def digest(data):
    return hashlib.sha256(data).hexdigest()


def parse(data):
    return json.loads(data, parse_constant=lambda value: (_ for _ in ()).throw(ValueError("Invalid number: " + value)))


def contained(base, relative):
    base = base.resolve()
    p = (base / relative).resolve()
    if not p.is_relative_to(base):
        raise Problem("Path outside permitted directory")
    return p


def atomic_write(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, name = tempfile.mkstemp(prefix=".ce-", dir=path.parent)
    try:
        with os.fdopen(fd, "wb") as f:
            f.write(data)
            f.flush()
            os.fsync(f.fileno())
        os.replace(name, path)
    finally:
        if os.path.exists(name):
            os.unlink(name)


def patch_exports(source):
    """Only edit exclude_filter in preset sections, retaining all other text."""
    parts = re.split(r"(?m)(^\[preset\.\d+\][ \t]*\r?\n)", source)
    for i in range(1, len(parts), 2):
        body = parts[i + 1]
        # The options section belongs to the untouched tail of this block.
        section, sep, tail = body.partition("\n[")
        match = re.search(r'(?m)^exclude_filter[ \t]*=[ \t]*"((?:[^"\\]|\\.)*)"[ \t]*\r?$', section)
        if match:
            value = match.group(1)
            if PATTERN not in [v.strip() for v in value.split(",")]:
                value = value + ("," if value else "") + PATTERN
                section = section[:match.start(1)] + value + section[match.end(1):]
        else:
            newline = "\r\n" if "\r\n" in body else "\n"
            section = section.rstrip("\r\n") + newline + f'exclude_filter="{PATTERN}"' + newline
        parts[i + 1] = section + sep + tail
    return "".join(parts), (len(parts) - 1) // 2


class Project:
    def __init__(self, root=ROOT, config=None, validator=None):
        self.root = Path(root).resolve()
        self.levels = contained(self.root, "levels")
        self.registry = contained(self.levels, "level_registry.json")
        self.backups = contained(self.root, ".godot/level_editor/backups")
        self.bin = contained(self.root, "tools/level_editor/bin")
        self.retired = contained(self.root, "tools/level_editor/retired_level_ids.json")
        self.zones_file = contained(self.root, "tools/level_editor/placement_zones.json")
        self.tutorial_assets = contained(self.root, "assets/tutorial")
        self.config = copy.deepcopy(config if config is not None else parse((EDITOR / "editor_config.json").read_bytes()))
        self.validator = validator or self.godot_validate
        self._profile_cache = None
        self.lock = threading.RLock()
        self.asset_dirs = {}
        additional = self.config.get("decoration_directories", ["assets/decorations"])
        if not isinstance(additional, list) or not all(isinstance(d, str) for d in additional):
            raise Problem("Invalid decoration_directories in editor_config.json")
        objects = self.config.get("object_directories")
        if not isinstance(objects, list) or not all(isinstance(d, str) for d in objects):
            raise Problem("Invalid object_directories in editor_config.json")
        self.config["decoration_directories"] = list(dict.fromkeys([*objects, *additional]))
        for kind in ("background", "object", "decoration"):
            dirs = self.config[kind + "_directories"]
            if not isinstance(dirs, list) or not dirs:
                raise Problem("Invalid asset directories in editor_config.json")
            self.asset_dirs[kind] = [contained(self.root, d) for d in dirs]
        if not (self.root / "project.godot").is_file():
            raise Problem("Godot project.godot not found")

    def backup(self, path, content):
        rel = path.relative_to(self.root)
        stamp = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%S%fZ")
        dest = contained(self.backups, rel.parent / (rel.name + "." + stamp + ".bak"))
        atomic_write(dest, content)

    def exports(self, apply=False):
        path = self.root / "export_presets.cfg"
        if not path.exists():
            return {"ok": False, "message": "No export presets yet. Run --configure-exports after creating them."}
        old = path.read_bytes()
        patched, count = patch_exports(old.decode("utf-8"))
        if not count:
            return {"ok": False, "message": "No export preset sections found."}
        changed = patched.encode() != old
        if changed and apply:
            self.backup(path, old)
            atomic_write(path, patched.encode())
        return {"ok": not changed or apply, "count": count, "changed": changed and apply,
                "message": f"{count} export preset(s): " + ("editor exclusion configured" if not changed or apply else "editor exclusion missing")}

    def asset_path(self, value, kind=None):
        if not isinstance(value, str) or not value.startswith("res://"):
            raise Problem("Asset must be a res:// path")
        path = contained(self.root, value[6:])
        dirs = self.asset_dirs[kind] if kind else sum(self.asset_dirs.values(), [])
        if path.is_relative_to(self.tutorial_assets) or not any(path.is_relative_to(d) for d in dirs) or path.suffix.lower() not in IMAGE_EXTENSIONS or not path.is_file():
            raise Problem("Asset not found in permitted asset folders: " + value, 404)
        return path

    def assets(self):
        result = {}
        for kind, dirs in self.asset_dirs.items():
            entries = set()
            for d in dirs:
                for p in d.rglob("*"):
                    if p.is_file() and p.suffix.lower() in IMAGE_EXTENSIONS and p.resolve().is_relative_to(d) and not p.resolve().is_relative_to(self.tutorial_assets):
                        entries.add("res://" + p.relative_to(self.root).as_posix())
            result[kind] = sorted(entries)
        return result

    def _zone_store(self):
        if not self.zones_file.exists():
            return {"schema_version": 1, "backgrounds": {}}
        try:
            data = parse(self.zones_file.read_bytes())
        except (ValueError, OSError) as e:
            raise Problem("Placement zones file could not be read; repair it before editing.", 409) from e
        if not isinstance(data, dict) or data.get("schema_version") != 1 or not isinstance(data.get("backgrounds"), dict):
            raise Problem("Unsupported placement zones file format.", 409)
        return data

    @staticmethod
    def _validate_zones(zones):
        if not isinstance(zones, list) or len(zones) > 64:
            raise Problem("Placement zones must be an array of at most 64 entries.")
        ids = set()
        for zone in zones:
            if not isinstance(zone, dict):
                raise Problem("Invalid placement zone.")
            zid, name = zone.get("id"), zone.get("name")
            if not isinstance(zid, str) or not ID.fullmatch(zid) or zid in ids:
                raise Problem("Placement zones need unique valid IDs.")
            ids.add(zid)
            if not isinstance(name, str) or not name.strip() or len(name) > 100:
                raise Problem("Placement zone name must contain 1–100 characters.")
            if zone.get("kind") not in ("any", "target", "decoration"):
                raise Problem("Invalid placement zone type.")
            filters = zone.get("filters", "")
            if not isinstance(filters, str) or len(filters) > 300:
                raise Problem("Placement zone filter is too long.")
            vals = [zone.get(k) for k in ("x", "y", "width", "height")]
            if any(isinstance(v, bool) or not isinstance(v, (float, int)) or (isinstance(v, float) and not math.isfinite(v)) for v in vals):
                raise Problem("Placement zone needs finite normalized coordinates.")
            x, y, w, h = vals
            if not (0 <= x < 1 and 0 <= y < 1 and 0.005 <= w <= 1 and 0.005 <= h <= 1 and x + w <= 1.000000001 and y + h <= 1.000000001):
                raise Problem("Placement zone must be inside the background and at least 0.5% wide and high.")
        return zones

    def read_zones(self, background):
        self.asset_path(background, "background")
        with self.lock:
            zones = self._validate_zones(self._zone_store()["backgrounds"].get(background, []))
            return {"background": background, "zones": zones, "version": digest(encode(zones))}

    def save_zones(self, body):
        background = body.get("background")
        self.asset_path(background, "background")
        zones = self._validate_zones(body.get("zones"))
        with self.lock:
            data = self._zone_store()
            old = self._validate_zones(data["backgrounds"].get(background, []))
            if body.get("version") != digest(encode(old)):
                raise Problem("Placement zones changed externally. Reload zones and try again.", 409)
            if zones != old:
                if self.zones_file.exists():
                    self.backup(self.zones_file, self.zones_file.read_bytes())
                if zones:
                    data["backgrounds"][background] = zones
                else:
                    data["backgrounds"].pop(background, None)
                atomic_write(self.zones_file, encode(data))
            return {"background": background, "zones": zones, "version": digest(encode(zones))}

    def level_path(self, value):
        if not isinstance(value, str) or not value.startswith("res://levels/"):
            raise Problem("Level path must start with res://levels/")
        path = contained(self.levels, value[len("res://levels/"):])
        if path.suffix != ".json" or path == self.registry:
            raise Problem("Invalid level file path")
        return path

    def list_levels(self):
        result = []
        for path in sorted(self.levels.rglob("*.json")):
            if path == self.registry or not path.resolve().is_relative_to(self.levels):
                continue
            try:
                data = parse(path.read_bytes())
                if isinstance(data, dict) and "targets" in data:
                    result.append({"path": "res://" + path.relative_to(self.root).as_posix(), "id": data.get("id"), "name": data.get("name")})
            except (ValueError, OSError):
                continue
        return result

    def read(self, path):
        p = self.level_path(path)
        if not p.is_file():
            raise Problem("Level not found", 404)
        raw = p.read_bytes()
        return {"data": parse(raw), "path": path, "version": digest(raw)}

    def registry_data(self):
        raw = self.registry.read_bytes()
        return {"data": parse(raw), "version": digest(raw)}

    def godot_executable(self):
        exe = self.config.get("godot_executable") or os.environ.get("GODOT_BIN") or shutil.which("godot") or shutil.which("godot4")
        mac = "/Applications/Godot.app/Contents/MacOS/Godot"
        if not exe and Path(mac).is_file():
            exe = mac
        if not exe:
            raise Problem("Godot not found. Set godot_executable in editor_config.json or GODOT_BIN.", 503)
        return exe

    def quality_limit(self, key, default, maximum):
        quality = self.config.get("quality", {})
        value = quality.get(key, default) if isinstance(quality, dict) else default
        if isinstance(value, bool) or not isinstance(value, (int, float)) or not 1 <= value <= maximum:
            return default
        return int(value)

    def godot_validate(self, kind, data):
        exe = self.godot_executable()
        try:
            with tempfile.TemporaryDirectory(prefix="curious-eyes-editor-") as d:
                candidate = Path(d) / "candidate.json"
                candidate.write_bytes(encode(data))
                result = subprocess.run([exe, "--headless", "--path", str(self.root), "--script",
                                         str(EDITOR / "validate_level.gd"), "--", kind, str(candidate)],
                                        capture_output=True, text=True, timeout=(self.quality_limit("stress_timeout_seconds", 90, 300) if kind == "stress" else self.quality_limit("bulk_timeout_seconds", 120, 600) if kind == "bulk" else self.config.get("validation_timeout_seconds", 30)))
        except (OSError, subprocess.TimeoutExpired) as e:
            raise Problem("Godot validation could not run: " + str(e), 503) from e
        if "SCRIPT ERROR:" in result.stderr:
            raise Problem("Godot validation could not finish. Check the editor/game scripts.", 503, [result.stderr[-3000:]])
        for line in reversed(result.stdout.splitlines()):
            if kind in {"stress", "bulk"} and line.startswith("CE_EDITOR_RESULT ") and result.returncode == 0:
                return parse(line[len("CE_EDITOR_RESULT "):])
            if kind == "preview" and line.startswith("CE_EDITOR_PREVIEW ") and result.returncode == 0 and "SCRIPT ERROR:" not in result.stderr:
                return parse(line[len("CE_EDITOR_PREVIEW "):])
            if line.startswith(MARKER):
                errors = parse(line[len(MARKER):])
                if not errors and (result.returncode != 0 or "SCRIPT ERROR:" in result.stderr):
                    break
                if kind in {"preview", "stress", "bulk"}:
                    raise Problem(kind.capitalize() + " validation failed", 422, errors)
                return errors
        raise Problem("Godot validation failed to start or finish. Import the project in Godot first.", 503,
                      [result.stderr[-3000:] or result.stdout[-3000:]])

    def verify_level_paths(self, data):
        if not isinstance(data, dict) or not isinstance(data.get("id"), str) or not ID.fullmatch(data["id"]):
            raise Problem("Level ID must contain only letters, digits, underscores or hyphens (1–100 characters).")
        # Restrict all asset paths accepted over the editor API.
        if data.get("background") is not None:
            self.asset_path(data["background"], "background")
        if isinstance(data.get("targets"), list):
            for target in data["targets"]:
                if isinstance(target, dict) and isinstance(target.get("sprite"), dict):
                    self.asset_path(target["sprite"].get("path"), "object")
        if isinstance(data.get("decorations"), list):
            for decoration in data["decorations"]:
                if isinstance(decoration, dict) and isinstance(decoration.get("sprite"), dict):
                    self.asset_path(decoration["sprite"].get("path"), "decoration")
    def verify_level(self, data):
        self.verify_level_paths(data)
        errors = self.validator("level", data)
        if errors:
            raise Problem("Level validation failed", 422, errors)
        return {"ok": True, "warnings": self.level_warnings(data)}

    def level_warnings(self, data):
        config = data.get("randomization", {})
        count = int(config.get("target_count", len(data["targets"]))) if config.get("enabled") else len(data["targets"])
        profile = self.difficulty_profiles().get(str(data.get("difficulty", "")).strip().lower(), {})
        if not isinstance(profile, dict):
            profile = {}
        low, high = profile.get("recommended_min"), profile.get("recommended_max")
        warning = None
        if isinstance(low, (int, float)) and isinstance(high, (int, float)) and 0 <= low <= high:
            if not low <= count <= high:
                warning = f"Recommended {int(low)}–{int(high)} targets for this profile; currently {count}."
        elif count != self.config["expected_target_count"]:
            warning = f"Expected {self.config['expected_target_count']} targets; currently {count}."
        return (["No background selected."] if not data.get("background") else []) + ([warning] if warning else [])

    def stress(self, request):
        data = request.get("data")
        self.verify_level_paths(data)
        trials, seed = request.get("trials"), request.get("seed")
        maximum = self.quality_limit("stress_max_trials", 100, 200)
        if type(trials) is not int or not 1 <= trials <= maximum:
            raise Problem(f"Trials must be a whole number from 1 to {maximum}.")
        if type(seed) is not int or not 0 <= seed <= 2147483647:
            raise Problem("Seed must be an integer from 0 to 2147483647.")
        if not isinstance(data.get("randomization"), dict) or data["randomization"].get("enabled") is not True:
            raise Problem("Enable replay randomization before stress testing.")
        return self.validator("stress", {"data": data, "trials": trials, "seed": seed})

    def bulk_validate(self, request):
        include_drafts = request.get("include_drafts", True)
        if type(include_drafts) is not bool:
            raise Problem("include_drafts must be a boolean.")
        # Snapshot saved files under the editor's lock; never write any content.
        with self.lock:
            registry = self.registry_data()["data"]
            rows, items, registered, registry_warnings = [], [], set(), []
            categories = registry.get("categories", []) if isinstance(registry, dict) else []
            if not isinstance(categories, list):
                categories = []

            def add_row(path, category, expected, status):
                row = {"path": str(path), "category": category, "id": str(expected or ""), "name": "",
                       "status": status, "errors": [], "warnings": [], "openable": False}
                rows.append(row)
                try:
                    level = self.read(path)["data"]
                    if isinstance(level, dict):
                        row["name"] = str(level.get("name", ""))
                        row["id"] = str(level.get("id", expected or ""))
                    self.verify_level_paths(level)
                    row["openable"] = True
                    items.append({"index": len(rows)-1, "expected_id": expected if isinstance(expected, str) else "", "data": level})
                except (Problem, ValueError, OSError, TypeError) as error:
                    row["errors"].append(str(error))
                    if isinstance(error, Problem):
                        row["errors"].extend(error.errors)

            for category in categories:
                if not isinstance(category, dict):
                    continue
                name = str(category.get("name") or category.get("id") or "Unnamed category")
                levels = category.get("levels")
                if not isinstance(levels, list):
                    continue
                if not levels:
                    registry_warnings.append(f"{name}: no registered levels.")
                for entry in levels:
                    if not isinstance(entry, dict):
                        continue
                    path = entry.get("path")
                    if isinstance(path, str):
                        registered.add(path)
                    enabled = category.get("enabled", True) is True and entry.get("enabled", True) is True
                    add_row(path, name, entry.get("id"), "Enabled" if enabled else "Disabled")
            if include_drafts:
                for path in sorted(self.levels.rglob("*.json")):
                    if path == self.registry or not path.is_file() or not path.resolve().is_relative_to(self.levels):
                        continue
                    relative = "res://" + path.relative_to(self.root).as_posix()
                    if relative not in registered:
                        add_row(relative, "Unregistered", "", "Draft")
            response = self.validator("bulk", {"registry": registry, "items": items})
            if not isinstance(response, dict) or not isinstance(response.get("items"), list):
                raise Problem("Bulk validation returned an invalid response.", 503)
            by_index = {entry["index"]: entry["data"] for entry in items}
            # Godot's JSON parser may expose whole numbers as floats.
            if any(not isinstance(v, dict) or isinstance(v.get("index"), bool)
                   or not isinstance(v.get("index"), (int, float)) or v["index"] not in by_index
                   or not isinstance(v.get("errors"), list) for v in response["items"]):
                raise Problem("Bulk validation returned an invalid row.", 503)
            if sorted(v["index"] for v in response["items"]) != sorted(by_index):
                raise Problem("Bulk validation did not return every checked level.", 503)
            for item in response["items"]:
                row = rows[int(item["index"])]
                row["errors"].extend(item["errors"])
                if not row["errors"]:
                    data = by_index[item["index"]]
                    row["warnings"].extend(self.level_warnings(data))
                    row["warnings"].extend(item.get("warnings", []))
            return {"registry_errors": response["registry_errors"], "registry_warnings": registry_warnings,
                    "rows": rows, "passed": sum(not r["errors"] and not r["warnings"] for r in rows),
                    "warned": sum(not r["errors"] and bool(r["warnings"]) for r in rows),
                    "failed": sum(bool(r["errors"]) for r in rows)}

    def generation_batch_limit(self):
        generator = self.config.get("generator", {})
        value = generator.get("batchLimit", 20) if isinstance(generator, dict) else 20
        return value if type(value) is int and 1 <= value <= 40 else 20

    def generated_batch_report(self, request, *, snapshot=None):
        """Read-only validation of new candidates; the same check runs on commit."""
        candidates = request.get("levels")
        if not isinstance(candidates, list) or not 1 <= len(candidates) <= self.generation_batch_limit():
            raise Problem(f"Choose 1–{self.generation_batch_limit()} generated levels.")
        with self.lock:
            snapshot = snapshot or self.registry_data()
            if request.get("registry_version") != snapshot["version"]:
                raise Problem("Registry changed since generation. Refresh and generate again.", 409)
            registry = snapshot["data"]
            reserved = set(self.retired_ids())
            reserved_paths = set()
            for row in self.list_levels():
                reserved.add(row["id"])
                reserved_paths.add(self.level_path(row["path"]))
            for item, _, _ in self.bin_records():
                reserved.add(item["id"])
                reserved_paths.add(self.level_path(item["path"]))
            for cat in registry["categories"]:
                for entry in cat["levels"]:
                    reserved.add(entry["id"])
                    reserved_paths.add(self.level_path(entry["path"]))
            reports, items = [], []
            for i, data in enumerate(candidates):
                ident = data.get("id") if isinstance(data, dict) else None
                row = {"index": i, "id": ident if isinstance(ident, str) else "", "errors": [], "warnings": []}
                reports.append(row)
                try:
                    self.verify_level_paths(data)
                    if not data.get("background") or not isinstance(data.get("targets"), list) or not data["targets"]:
                        raise Problem("Generated level needs a background and targets.")
                    path = "res://levels/" + ident + ".json"
                    p = self.level_path(path)
                    if ident in reserved or p in reserved_paths or p.exists() or p != self.levels / (ident + ".json") or (self.levels / (ident + ".json")).is_symlink():
                        raise Problem("Level ID or path already exists, is reserved by Bin/registry, or was retired: " + ident, 409)
                    reserved.add(ident)
                    reserved_paths.add(p)
                    items.append({"index": i, "expected_id": ident, "data": data})
                except (Problem, ValueError, TypeError, OSError) as e:
                    row["errors"].append(str(e))
                    if isinstance(e, Problem):
                        row["errors"].extend(e.errors)
            registry_errors = []
            if items:
                answer = self.validator("bulk", {"registry": registry, "items": items, "strict_generation": True})
                expected = {v["index"]: v["data"] for v in items}
                if not isinstance(answer, dict) or not isinstance(answer.get("items"), list) or not isinstance(answer.get("registry_errors"), list):
                    raise Problem("Generated batch validation did not finish.", 503)
                seen = set()
                for item in answer["items"]:
                    if (not isinstance(item, dict) or type(item.get("index")) not in (int, float)
                            or item["index"] not in expected or item["index"] in seen
                            or not isinstance(item.get("errors"), list) or not isinstance(item.get("warnings", []), list)):
                        raise Problem("Generated batch returned an invalid validation row.", 503)
                    idx = int(item["index"])
                    seen.add(idx)
                    reports[idx]["errors"].extend(item["errors"])
                    reports[idx]["warnings"].extend(item.get("warnings", []))
                    if not reports[idx]["errors"]:
                        reports[idx]["warnings"].extend(self.level_warnings(expected[idx]))
                if seen != set(expected):
                    raise Problem("Generated batch did not validate every candidate.", 503)
                registry_errors = answer["registry_errors"]
            return {"rows": reports, "registry_errors": registry_errors,
                    "valid": sum(not v["errors"] for v in reports),
                    "failed": sum(bool(v["errors"]) for v in reports)}

    def save_generated_batch(self, request):
        """Create approved new levels only. Optionally append them as disabled.
        All validation and conflict checks happen before writes. Exclusive file
        creation cannot overwrite even a file created by another process.
        Roll back files we created if a later write/registry check fails.
        """
        with self.lock:
            snapshot = self.registry_data()
            report = self.generated_batch_report(request, snapshot=snapshot)
            if report["failed"]:
                details = [f'{row["id"] or row["index"]}: {e}' for row in report["rows"] for e in row["errors"]]
                raise Problem("No generated levels saved. Fix failed candidates.", 422, details)
            levels = request["levels"]
            category = request.get("category")
            if category is not None and (not isinstance(category, str) or not category):
                raise Problem("Choose a destination category or save unregistered drafts.")
            registry = copy.deepcopy(snapshot["data"])
            destination = None
            if category is not None:
                destination = next((c for c in registry["categories"] if c["id"] == category), None)
                if destination is None:
                    raise Problem("Destination category no longer exists.", 409)
                # Generated content is never published automatically.
                for data in levels:
                    destination["levels"].append({"id": data["id"], "path": "res://levels/"+data["id"]+".json", "enabled": False})
                errors = self.validator("registry", registry)
                if errors:
                    raise Problem("No generated levels saved. Registry validation failed.", 422, errors)
            # Catch a change outside the editor during Godot validation.
            if self.registry_data()["version"] != snapshot["version"]:
                raise Problem("Registry changed during validation. Nothing saved.", 409)
            live = {row["id"] for row in self.list_levels()}
            live.update(self.retired_ids())
            binned = self.bin_records()
            live.update(row["id"] for row, _, _ in binned)
            binned_paths = {self.level_path(row["path"]) for row, _, _ in binned}
            prepared = []
            for data in levels:
                self.verify_level_paths(data)
                path = "res://levels/" + data["id"] + ".json"
                p = self.level_path(path)
                if data["id"] in live or p in binned_paths or p.exists() or p != self.levels / (data["id"] + ".json") or (self.levels / (data["id"] + ".json")).is_symlink():
                    raise Problem("Level conflict appeared during validation. Nothing saved.", 409)
                prepared.append((p, encode(data), path, data))
            created = []
            try:
                # Stage files on the same volume. Hard-linking staged complete
                # bytes into a new name is atomic and exclusive.
                with tempfile.TemporaryDirectory(prefix=".ce-batch-", dir=self.levels) as tmp:
                    for i, (p, raw, path, data) in enumerate(prepared):
                        temporary = Path(tmp) / (str(i) + ".json")
                        with temporary.open("xb") as f:
                            f.write(raw)
                            f.flush()
                            os.fsync(f.fileno())
                        os.link(temporary, p)
                        created.append((p, raw))
                    if self.registry_data()["version"] != snapshot["version"]:
                        raise Problem("Registry changed during batch save.", 409)
                    if destination is not None:
                        old = self.registry.read_bytes()
                        if digest(old) != snapshot["version"]:
                            raise Problem("Registry changed during batch save.", 409)
                        self.backup(self.registry, old)
                        atomic_write(self.registry, encode(registry))
            except Exception:
                # Preserve any externally edited file, and never remove files
                # referenced by an externally changed registry.
                current_registry = self.registry_data()["data"]
                protected = {self.level_path(e["path"]) for c in current_registry["categories"] for e in c["levels"]}
                for p, raw in reversed(created):
                    if p not in protected and p.is_file() and p.read_bytes() == raw:
                        p.unlink()
                raise
            return {"ok": True, "levels": [{"path": path, "id": data["id"], "name": data["name"], "version": digest(raw)}
                    for _, raw, path, data in prepared],
                    "registry": self.registry_data(),
                    "message": f"Saved {len(prepared)} generated level(s) " + ("as disabled levels." if destination is not None else "as unregistered drafts.")}

    def save(self, request):
        with self.lock:
            data = request.get("data")
            validated = self.verify_level(data)
            path = request.get("path") or ("res://levels/" + data["id"] + ".json")
            p = self.level_path(path)
            self.ensure_not_binned(data["id"], path)
            if data["id"] in self.retired_ids():
                raise Problem("This level ID was permanently retired. Choose a new ID.", 409)
            token = request.get("version")
            if p.exists():
                old = p.read_bytes()
                if token != digest(old):
                    raise Problem("File already exists or changed externally. Reopen it or choose a new ID.", 409)
                if parse(old).get("id") != data["id"]:
                    raise Problem("Existing level ID cannot change. Use Duplicate Level.", 409)
            elif token is not None:
                raise Problem("Level was removed externally. Reopen or create a new level.", 409)
            else:
                old = None
            for entry in self.list_levels():
                if entry["id"] == data["id"] and self.level_path(entry["path"]) != p:
                    raise Problem("Another file already has this level ID.", 409)
            # Protect registered ID/path pairs, even if the registered file is missing.
            for cat in self.registry_data()["data"]["categories"]:
                for entry in cat["levels"]:
                    if entry["id"] == data["id"] and self.level_path(entry["path"]) != p:
                        raise Problem("Registry uses this ID at a different path.", 409)
                    if entry["path"] == path and entry["id"] != data["id"]:
                        raise Problem("Registry uses this path for a different ID.", 409)
            raw = encode(data)
            if old is not None and raw != old:
                self.backup(p, old)
            if raw != old:
                atomic_write(p, raw)
            return {**validated, "path": path, "version": digest(raw)}

    def register(self, request):
        with self.lock:
            level = self.read(request.get("path"))
            if level["version"] != request.get("version"):
                raise Problem("The saved level changed externally. Reopen before registering.", 409)
            self.verify_level(level["data"])
            snapshot = self.registry_data()
            if snapshot["version"] != request.get("registry_version"):
                raise Problem("Registry changed externally. Refresh before registering.", 409)
            data = copy.deepcopy(snapshot["data"])
            cat = next((c for c in data["categories"] if c["id"] == request.get("category")), None)
            if cat is None:
                raise Problem("Select an existing category.")
            level_id = level["data"]["id"]
            self.ensure_not_binned(level_id, level["path"])
            if level_id in self.retired_ids():
                raise Problem("This level ID was permanently retired. Choose a new ID.", 409)
            enabled = request.get("enabled", True)
            if not isinstance(enabled, bool):
                raise Problem("Enabled must be boolean")
            for existing in data["categories"]:
                for entry in existing["levels"]:
                    if entry["id"] == level_id or entry["path"] == level["path"]:
                        if existing is cat and entry["id"] == level_id and entry["path"] == level["path"]:
                            return {"ok": True, "unchanged": True, "message": "Already registered; existing enabled status preserved.", **snapshot}
                        raise Problem("Level ID or path already registered in another entry.", 409)
            cat["levels"].append({"id": level_id, "path": level["path"], "enabled": enabled})
            return self.write_registry(snapshot, data, "Level registered.", level=level)

    def write_registry(self, snapshot, data, message, *, level=None):
        """Validate and replace the registry as one operation, with a backup."""
        errors = self.validator("registry", data)
        if errors:
            raise Problem("Registry validation failed", 422, errors)
        if level is not None and self.read(level["path"])["version"] != level["version"]:
            raise Problem("Level changed during validation. Reopen and retry.", 409)
        old = self.registry.read_bytes()
        if digest(old) != snapshot["version"]:
            raise Problem("Registry changed during validation. Refresh and retry.", 409)
        raw = encode(data)
        self.backup(self.registry, old)
        atomic_write(self.registry, raw)
        return {"ok": True, "data": data, "version": digest(raw), "message": message}

    @staticmethod
    def apply_world_code(data, category, request):
        """Normalize ASCII codes identically to the runtime; no plaintext in registry."""
        code = request.get("unlock_code", "")
        clear = request.get("clear_unlock_code", False)
        if not isinstance(code, str) or not isinstance(clear, bool):
            raise Problem("Invalid world code fields.")
        code = code.strip()
        if clear and code:
            raise Problem("Remove or replace the code, not both.")
        if clear:
            category.pop("unlock_code_hash", None)
        if not code:
            return
        if not re.fullmatch(r"[A-Za-z0-9_-]{4,64}", code):
            raise Problem("World codes use 4–64 letters, numbers, hyphens or underscores.")
        hashed = digest(code.upper().encode("ascii"))
        if any(c is not category and c.get("unlock_code_hash") == hashed for c in data["categories"]):
            raise Problem("This world code is already assigned to another category.", 409)
        category["unlock_code_hash"] = hashed

    def world_aliases(self):
        if str(EDITOR.parent) not in sys.path:
            sys.path.insert(0, str(EDITOR.parent))
        from world_ids import assignments
        data = self.registry_data()["data"]
        return assignments(data["categories"], data.get("retired_world_share_ids", []))

    def assign_world_ids(self, request):
        with self.lock:
            snapshot = self.checked_registry(request)
            data = copy.deepcopy(snapshot["data"])
            if str(EDITOR.parent) not in sys.path:
                sys.path.insert(0, str(EDITOR.parent))
            from world_ids import assign_missing
            count = assign_missing(data)
            if not count:
                return {"ok": True, **snapshot, "message": "All worlds already have permanent IDs."}
            return self.write_registry(snapshot, data, f"Assigned {count} permanent World IDs.")

    def update_category(self, request):
        with self.lock:
            snapshot = self.checked_registry(request)
            data = copy.deepcopy(snapshot["data"])
            category = next((c for c in data["categories"] if c["id"] == request.get("id")), None)
            if category is None:
                raise Problem("Category no longer exists.", 404)
            name, description, enabled = request.get("name"), request.get("description", ""), request.get("enabled")
            if not isinstance(name, str) or not name.strip() or len(name.strip()) > 100:
                raise Problem("Enter a category name of 1–100 characters.")
            if not isinstance(description, str) or len(description) > 1000 or not isinstance(enabled, bool):
                raise Problem("Invalid category description or enabled flag.")
            daily_enabled = request.get("daily_challenge_enabled", category.get("daily_challenge_enabled", True))
            if not isinstance(daily_enabled, bool):
                raise Problem("Daily challenge eligibility must be boolean.")
            distribution = request.get("distribution", category.get("distribution", "bundled"))
            if distribution not in ("bundled", "downloadable"):
                raise Problem("Invalid world distribution.")
            category.update(name=name.strip(), description=description.strip(), enabled=enabled)
            if "distribution" in request:
                category["distribution"] = distribution
            if "daily_challenge_enabled" in request:
                category["daily_challenge_enabled"] = daily_enabled
            self.apply_world_code(data, category, request)
            return self.write_registry(snapshot, data, "Category updated.")

    def delete_category(self, request):
        """Remove only registry membership; leave all level JSON files intact."""
        with self.lock:
            snapshot = self.checked_registry(request)
            data = copy.deepcopy(snapshot["data"])
            category = next((c for c in data["categories"] if c["id"] == request.get("id")), None)
            if category is None:
                raise Problem("Category no longer exists.", 404)
            if request.get("confirm_id") != category["id"]:
                raise Problem("Confirm the category ID before deleting it.")
            count = len(category["levels"])
            alias = self.world_aliases()[category["id"]]
            retired = data.setdefault("retired_world_share_ids", [])
            if alias not in retired:
                retired.append(alias)
            data["categories"].remove(category)
            return self.write_registry(snapshot, data,
                f'Category deleted. {count} level registration(s) removed; existing level files are now Unregistered.')

    def set_level_enabled(self, request):
        with self.lock:
            snapshot = self.checked_registry(request)
            data = copy.deepcopy(snapshot["data"])
            category = next((c for c in data["categories"] if c["id"] == request.get("category")), None)
            if category is None:
                raise Problem("Category no longer exists.", 404)
            entry = next((e for e in category["levels"] if e["id"] == request.get("id") and e["path"] == request.get("path")), None)
            if entry is None:
                raise Problem("Level registration no longer matches. Refresh and retry.", 409)
            enabled = request.get("enabled")
            if not isinstance(enabled, bool):
                raise Problem("Enabled must be boolean.")
            level = None
            if enabled:
                level = self.read(entry["path"])
                if level["data"].get("id") != entry["id"]:
                    raise Problem("Level ID does not match the registry.", 409)
                self.verify_level(level["data"])
            entry["enabled"] = enabled
            return self.write_registry(snapshot, data, "Level enabled." if enabled else "Level disabled.", level=level)

    def set_level_daily(self, request):
        """Toggle daily eligibility without enabling, moving or rewriting a level."""
        with self.lock:
            snapshot = self.checked_registry(request)
            data = copy.deepcopy(snapshot["data"])
            category = next((c for c in data["categories"] if c["id"] == request.get("category")), None)
            if category is None:
                raise Problem("Category no longer exists.", 404)
            entry = next((e for e in category["levels"] if e["id"] == request.get("id") and e["path"] == request.get("path")), None)
            if entry is None:
                raise Problem("Level registration no longer matches. Refresh and retry.", 409)
            eligible = request.get("daily_challenge_enabled")
            if not isinstance(eligible, bool):
                raise Problem("Daily challenge eligibility must be boolean.")
            entry["daily_challenge_enabled"] = eligible
            return self.write_registry(snapshot, data, "Daily challenge eligibility updated.")

    def create_category(self, request):
        """Add an empty category without changing any authored level."""
        with self.lock:
            snapshot = self.checked_registry(request)
            data = copy.deepcopy(snapshot["data"])
            category_id = request.get("id")
            name = request.get("name")
            description = request.get("description", "")
            enabled = request.get("enabled", True)
            if not isinstance(category_id, str) or not ID.fullmatch(category_id) or category_id.lower() in {"bin", "__unregistered__", "unregistered"}:
                raise Problem("Use a unique category ID (letters, digits, underscores or hyphens); Bin and Unregistered are reserved.")
            if not isinstance(name, str) or not name.strip() or len(name.strip()) > 100:
                raise Problem("Enter a category name of 1–100 characters.")
            if not isinstance(description, str) or len(description) > 1000 or not isinstance(enabled, bool):
                raise Problem("Invalid category description or enabled flag.")
            if any(c["id"].lower() == category_id.lower() for c in data["categories"]):
                raise Problem("Category ID already exists.", 409)
            daily_enabled = request.get("daily_challenge_enabled", True)
            if not isinstance(daily_enabled, bool):
                raise Problem("Daily challenge eligibility must be boolean.")
            category = {"id": category_id, "name": name.strip(), "description": description.strip(), "enabled": enabled, "levels": []}
            if "distribution" in request:
                if request["distribution"] not in ("bundled", "downloadable"):
                    raise Problem("Invalid world distribution.")
                category["distribution"] = request["distribution"]
            if "daily_challenge_enabled" in request:
                category["daily_challenge_enabled"] = daily_enabled
            self.apply_world_code(data, category, request)
            existing = self.world_aliases()
            if str(EDITOR.parent) not in sys.path:
                sys.path.insert(0, str(EDITOR.parent))
            from world_ids import assignments
            category["share_id"] = assignments([category], reserved=set(existing.values()) | set(data.get("retired_world_share_ids", [])))[category_id]
            data["categories"].append(category)
            return self.write_registry(snapshot, data, "Category created: " + category["name"])

    def move_level(self, request):
        """Transfer an existing registry entry, never rewrite the level JSON."""
        with self.lock:
            level = self.read(request.get("path"))
            if level["version"] != request.get("version"):
                raise Problem("The saved level changed externally. Reopen before moving.", 409)
            snapshot = self.registry_data()
            if snapshot["version"] != request.get("registry_version"):
                raise Problem("Registry changed externally. Refresh before moving.", 409)
            data = copy.deepcopy(snapshot["data"])
            categories = data["categories"]
            destination = next((c for c in categories if c["id"] == request.get("category")), None)
            if destination is None:
                raise Problem("Select an existing destination category.")
            level_id = level["data"]["id"]
            self.ensure_not_binned(level_id, level["path"])
            matches = [(c, i, entry) for c in categories for i, entry in enumerate(c["levels"])
                       if entry["id"] == level_id or entry["path"] == level["path"]]
            if len(matches) != 1:
                raise Problem("Expected exactly one registered entry for this level.", 409)
            source, index, entry = matches[0]
            if entry["id"] != level_id or entry["path"] != level["path"]:
                raise Problem("Registry ID and path do not match this level.", 409)
            if source["id"] != request.get("source_category"):
                raise Problem("Source category no longer matches. Refresh before moving.", 409)
            if source is destination:
                return {"ok": True, "unchanged": True, "message": "Level is already in that category.", **snapshot}
            self.verify_level(level["data"])
            # Preserve the original entry, including enabled and future fields.
            destination["levels"].append(source["levels"].pop(index))
            return self.write_registry(snapshot, data,
                f'Level moved from {source["name"]} to {destination["name"]}.', level=level)


    def bin_path(self, level_id):
        if not isinstance(level_id, str) or not ID.fullmatch(level_id):
            raise Problem("Invalid Bin level ID")
        return contained(self.bin, level_id + ".json")

    def read_bin(self, level_id):
        archive = self.bin_path(level_id)
        if not archive.is_file():
            raise Problem("Level not found in Bin", 404)
        raw = archive.read_bytes()
        try:
            entry = parse(raw)
            if entry["schema_version"] != 1 or entry["id"] != level_id:
                raise ValueError("Invalid Bin metadata")
            level_raw = base64.b64decode(entry["level_base64"], validate=True)
            level = parse(level_raw)
            if level.get("id") != level_id:
                raise ValueError("Bin level ID mismatch")
            path = self.level_path(entry["path"])
            if entry["path"] != "res://" + path.relative_to(self.root).as_posix():
                raise ValueError("Invalid original level path")
            if entry["entry"] is not None and (entry["entry"]["id"] != level_id or entry["entry"]["path"] != entry["path"]):
                raise ValueError("Bin registry entry mismatch")
        except (ValueError, KeyError, TypeError, AttributeError) as e:
            raise Problem("Bin archive is invalid: " + level_id, 409) from e
        return entry, level_raw, digest(raw)

    def bin_records(self):
        if not self.bin.exists():
            return []
        result = []
        for path in sorted(self.bin.glob("*.json")):
            if not path.is_file() or not path.resolve().is_relative_to(self.bin):
                continue
            item, raw, version = self.read_bin(path.stem)
            result.append((item, raw, version))
        return result

    def registry_matches(self, data, level_id, path):
        return [(c, i, entry) for c in data["categories"] for i, entry in enumerate(c["levels"])
                if entry["id"] == level_id or self.level_path(entry["path"]) == self.level_path(path)]

    def ensure_not_binned(self, level_id, path):
        for item, _, _ in self.bin_records():
            if item["id"] == level_id or self.level_path(item["path"]) == self.level_path(path):
                raise Problem("The level ID or path is reserved by Bin. Restore or permanently delete it first.", 409)

    def bin_conflict(self, item, registry, live):
        return (self.level_path(item["path"]).exists()
                or any(l["id"] == item["id"] for l in live)
                or bool(self.registry_matches(registry, item["id"], item["path"])))

    def list_bin(self):
        with self.lock:
            registry = self.registry_data()["data"]
            live = self.list_levels()
            return [{"id": item["id"], "name": parse(raw).get("name", item["id"]),
                     "path": item["path"], "category": item["category"],
                     "category_name": item["category_name"], "deleted_at": item["deleted_at"],
                     "version": version, "conflict": self.bin_conflict(item, registry, live)}
                    for item, raw, version in self.bin_records()]

    def retired_ids(self):
        if not self.retired.exists():
            return []
        value = parse(self.retired.read_bytes())
        if not isinstance(value, list) or any(not isinstance(x, str) or not ID.fullmatch(x) for x in value):
            raise Problem("Invalid retired level IDs", 409)
        return value

    def difficulty_profiles(self):
        # Use the same Godot resource as gameplay rather than duplicating
        # the values in JavaScript. Cache while resource/script are unchanged.
        sources = [self.root / "resources/difficulty_profiles.tres",
                   self.root / "scripts/core/difficulty_profiles.gd"]
        if not all(p.is_file() for p in sources):
            return {}
        try:
            key = tuple((p.stat().st_mtime_ns, p.stat().st_size) for p in sources)
            if self._profile_cache is not None and self._profile_cache[0] == key:
                return self._profile_cache[1]
            result = subprocess.run([self.godot_executable(), "--headless", "--path", str(self.root), "--script",
                                     str(EDITOR / "validate_level.gd"), "--", "profiles"],
                                    capture_output=True, text=True, timeout=self.config.get("validation_timeout_seconds", 30))
            if result.returncode == 0 and "SCRIPT ERROR:" not in result.stderr:
                for line in reversed(result.stdout.splitlines()):
                    if line.startswith("CE_EDITOR_PROFILES "):
                        data = parse(line[len("CE_EDITOR_PROFILES "):])
                        if isinstance(data, dict):
                            self._profile_cache = key, data
                            return data
        except (OSError, ValueError, Problem, subprocess.TimeoutExpired):
            pass
        # Editing can still proceed offline; validation before save remains
        # mandatory and the editor labels unavailable defaults explicitly.
        return {}

    def bootstrap(self):
        with self.lock:
            return {"assets": self.assets(), "levels": self.list_levels(), "registry": self.registry_data(),
                    "bin": self.list_bin(), "retired_ids": self.retired_ids(), "world_aliases": self.world_aliases(), "difficulty_profiles": self.difficulty_profiles(), "config": {k: v for k, v in self.config.items() if k != "godot_executable"}}

    def checked_registry(self, request):
        snapshot = self.registry_data()
        if snapshot["version"] != request.get("registry_version"):
            raise Problem("Registry changed externally. Refresh and retry.", 409)
        return snapshot

    def trash_level(self, request):
        """Archive the original bytes and registry entry before removing either live reference."""
        with self.lock:
            path = request.get("path")
            level = self.read(path)
            p = self.level_path(path)
            if path != "res://" + p.relative_to(self.root).as_posix() or level["version"] != request.get("version"):
                raise Problem("The saved level changed externally. Reopen before moving to Bin.", 409)
            level_id = level["data"]["id"]
            self.ensure_not_binned(level_id, path)
            if any(l["id"] == level_id and self.level_path(l["path"]) != p for l in self.list_levels()):
                raise Problem("Another active file has this level ID. Resolve before moving to Bin.", 409)
            archive = self.bin_path(level_id)
            snapshot = self.checked_registry(request)
            data = copy.deepcopy(snapshot["data"])
            matches = self.registry_matches(data, level_id, path)
            if len(matches) > 1 or (matches and (matches[0][2]["id"] != level_id or matches[0][2]["path"] != path)):
                raise Problem("Registry ID/path conflict. Resolve before moving to Bin.", 409)
            source, index, entry = matches[0] if matches else (None, None, None)
            expected_source = source["id"] if source else None
            if request.get("source_category") != expected_source:
                raise Problem("Source category has changed. Refresh before moving to Bin.", 409)
            raw = p.read_bytes()
            if digest(raw) != level["version"]:
                raise Problem("Level changed externally. Reopen and retry.", 409)
            # Preserve exact original bytes, enabled state, metadata and order.
            record = {"schema_version": 1, "id": level_id, "path": path,
                      "category": expected_source, "category_name": source["name"] if source else "Unregistered",
                      "index": index, "entry": entry, "deleted_at": datetime.now(timezone.utc).isoformat(),
                      "level_base64": base64.b64encode(raw).decode("ascii")}
            if source:
                source["levels"].pop(index)
            # Durable recoverable copy comes first. The archive is not in levels/.
            atomic_write(archive, encode(record))
            result = None
            original_registry = self.registry.read_bytes()
            try:
                if source:
                    if digest(original_registry) != snapshot["version"]:
                        raise Problem("Registry changed before Bin operation.", 409)
                    result = self.write_registry(snapshot, data, "Level moved to Bin.", level=level)
                elif self.registry_data()["version"] != snapshot["version"]:
                    raise Problem("Registry changed before Bin operation.", 409)
                if p.read_bytes() != raw:
                    raise Problem("Level changed during Bin operation.", 409)
                p.unlink()
            except Exception:
                # Roll back only a registry version we wrote; never overwrite external changes.
                # Keep the archive if rollback cannot be verified.
                if result and self.registry_data()["version"] == result["version"]:
                    atomic_write(self.registry, original_registry)
                if p.is_file() and p.read_bytes() == raw and self.registry_data()["version"] == snapshot["version"]:
                    archive.unlink()
                raise
            return {"ok": True, "message": "Level moved to Bin.", "registry": self.registry_data(), "bin": self.list_bin()}

    def restore_level(self, request):
        with self.lock:
            item, raw, version = self.read_bin(request.get("id"))
            if version != request.get("version"):
                raise Problem("Bin entry changed. Refresh before restoring.", 409)
            snapshot = self.checked_registry(request)
            data = copy.deepcopy(snapshot["data"])
            if self.bin_conflict(item, data, self.list_levels()):
                raise Problem("An active level or registry entry conflicts with this Bin item. Resolve it first.", 409)
            destination_id = request.get("category", item["category"])
            destination = next((c for c in data["categories"] if c["id"] == destination_id), None) if destination_id is not None else None
            if destination_id is not None and destination is None:
                raise Problem("Select an existing destination category or Unregistered.")
            level = parse(raw)
            if destination:
                self.verify_level(level)
                entry = copy.deepcopy(item["entry"]) if item["entry"] is not None else {"id": item["id"], "path": item["path"], "enabled": True}
                if destination_id == item["category"] and isinstance(item["index"], int):
                    destination["levels"].insert(max(0, min(item["index"], len(destination["levels"]))), entry)
                else:
                    destination["levels"].append(entry)
            archive = self.bin_path(item["id"])
            path = self.level_path(item["path"])
            original_registry = self.registry.read_bytes()
            if digest(original_registry) != snapshot["version"] or path.exists():
                raise Problem("Registry or level path changed. Refresh and retry.", 409)
            result = None
            # Restore the live file first; the validator checks registered file existence.
            atomic_write(path, raw)
            try:
                if destination:
                    result = self.write_registry(snapshot, data, "Level restored.", level={"path": item["path"], "version": digest(raw)})
                elif self.registry_data()["version"] != snapshot["version"]:
                    raise Problem("Registry changed during restore.", 409)
                if digest(archive.read_bytes()) != version:
                    raise Problem("Bin entry changed during restore.", 409)
                archive.unlink()
            except Exception:
                if result and self.registry_data()["version"] == result["version"]:
                    atomic_write(self.registry, original_registry)
                if path.is_file() and path.read_bytes() == raw and self.registry_data()["version"] == snapshot["version"]:
                    path.unlink()
                raise
            return {"ok": True, "message": "Level restored.", "path": item["path"],
                    "registry": self.registry_data(), "bin": self.list_bin()}

    def delete_bin_level(self, request):
        with self.lock:
            item, _, version = self.read_bin(request.get("id"))
            if version != request.get("version"):
                raise Problem("Bin entry changed. Refresh before deleting.", 409)
            if request.get("confirm_id") != item["id"]:
                raise Problem("Type the exact level ID to confirm permanent deletion.")
            registry = self.checked_registry(request)["data"]
            if self.bin_conflict(item, registry, self.list_levels()):
                raise Problem("An active level or registry entry conflicts with this Bin item. Resolve it first.", 409)
            archive = self.bin_path(item["id"])
            if digest(archive.read_bytes()) != version:
                raise Problem("Bin entry changed during deletion. Refresh and retry.", 409)
            # Retire only the ID (not artwork or level contents) so a future
            # level cannot accidentally inherit an old player's completion.
            old_ids = self.retired.read_bytes() if self.retired.exists() else None
            atomic_write(self.retired, encode(sorted(set(self.retired_ids()) | {item["id"]})))
            try:
                archive.unlink()
            except OSError:
                if old_ids is None:
                    self.retired.unlink()
                else:
                    atomic_write(self.retired, old_ids)
                raise
            return {"ok": True, "message": "Level permanently deleted from Bin.", "bin": self.list_bin()}



class Handler(BaseHTTPRequestHandler):
    def guard(self):
        port = self.server.server_port
        hosts = {f"localhost:{port}", f"127.0.0.1:{port}"}
        if self.headers.get("Host") not in hosts:
            raise Problem("Invalid local host", 403)
        origin = self.headers.get("Origin")
        if origin and origin not in {"http://" + h for h in hosts}:
            raise Problem("Cross-origin request rejected", 403)

    def send_bytes(self, body, content_type, status=200):
        self.send_response(status)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("Content-Security-Policy", "default-src 'self'; img-src 'self' data:; style-src 'self'; script-src 'self'; object-src 'none'; frame-ancestors 'none'; base-uri 'none'")
        self.end_headers()
        self.wfile.write(body)

    def respond(self, data, status=200):
        self.send_bytes(encode(data), "application/json; charset=utf-8", status)

    def dispatch(self, method):
        try:
            self.guard()
            url = urlsplit(self.path)
            q = parse_qs(url.query)
            p = self.server.project
            if method == "GET":
                if url.path in STATIC:
                    file = EDITOR / STATIC[url.path]
                    self.send_bytes(file.read_bytes(), mimetypes.guess_type(file)[0] or "text/plain")
                elif url.path == "/brand-icon.png":
                    # A single fixed brand asset, never a general filesystem route.
                    file = contained(p.root, "assets/ui/icons/brand_app_icon.png")
                    if not file.is_file():
                        raise Problem("Brand icon not installed", 404)
                    self.send_bytes(file.read_bytes(), "image/png")
                elif url.path == "/api/bootstrap":
                    self.respond(p.bootstrap())
                elif url.path == "/api/asset":
                    file = p.asset_path(q.get("path", [""])[0])
                    self.send_bytes(file.read_bytes(), mimetypes.guess_type(file)[0] or "application/octet-stream")
                elif url.path == "/api/zones":
                    self.respond(p.read_zones(q.get("background", [""])[0]))
                elif url.path == "/api/publishing":
                    from publishing import Dashboard
                    with p.lock:
                        self.respond(Dashboard(p).status())
                elif url.path == "/api/level":
                    self.respond(p.read(q.get("path", [""])[0]))
                else:
                    raise Problem("Not found", 404)
            else:
                if self.headers.get_content_type() != "application/json":
                    raise Problem("JSON request required", 415)
                length = int(self.headers.get("Content-Length", "0"))
                if not 0 < length <= MAX_BODY:
                    raise Problem("Invalid request size", 413)
                body = parse(self.rfile.read(length))
                if not isinstance(body, dict):
                    raise Problem("Expected JSON object")
                if url.path == "/api/zones":
                    self.respond(p.save_zones(body))
                elif url.path == "/api/validate":
                    self.respond(p.verify_level(body.get("data")))
                elif url.path == "/api/preview":
                    p.verify_level(body.get("data"))
                    self.respond(p.godot_validate("preview", {"data": body["data"], "previous": body.get("previous", {})}))
                elif url.path == "/api/stress":
                    self.respond(p.stress(body))
                elif url.path == "/api/bulk-validate":
                    self.respond(p.bulk_validate(body))
                elif url.path == "/api/validate-generated-batch":
                    self.respond(p.generated_batch_report(body))
                elif url.path == "/api/save-generated-batch":
                    self.respond(p.save_generated_batch(body))
                elif url.path == "/api/save":
                    self.respond(p.save(body))
                elif url.path == "/api/register":
                    self.respond(p.register(body))
                elif url.path in {"/api/publishing/connect", "/api/publishing/review", "/api/publishing/rollback", "/api/publishing/publish", "/api/publishing/retry"}:
                    from publishing import Dashboard, PublishError
                    with p.lock:
                        dashboard = Dashboard(p)
                        try:
                            if url.path.endswith("/connect"):
                                result = dashboard.connect(body)
                            elif url.path.endswith("/review"):
                                result = dashboard.build(body)
                            elif url.path.endswith("/rollback"):
                                if not isinstance(body.get("commit"), str) or not body["commit"]:
                                    raise PublishError("Select a previous catalog commit.")
                                result = dashboard.build(body, rollback=body["commit"])
                            elif url.path.endswith("/publish"):
                                result = dashboard.publish(body)
                            else:
                                result = dashboard.push_pending(body)
                            self.respond(result)
                        except PublishError as e:
                            raise Problem(str(e), 409) from e
                        except ImportError as e:
                            raise Problem("Pillow is required. Start with the Prepare and Start Editor launcher.", 503) from e
                elif url.path == "/api/publish-content":
                    with p.lock:
                        p.checked_registry(body)
                        import sys
                        if str(EDITOR.parent) not in sys.path:
                            sys.path.insert(0, str(EDITOR.parent))
                        from content_publish import publish
                        try:
                            self.respond(publish(p.root, p.root / "build/content-publish", validator=p.verify_level))
                        except ImportError as e:
                            raise Problem("Pillow is required. Start with the Prepare and Start Editor launcher or install tools/performance/requirements.txt.") from e
                elif url.path == "/api/assign-world-ids":
                    self.respond(p.assign_world_ids(body))
                elif url.path == "/api/create-category":
                    self.respond(p.create_category(body))
                elif url.path == "/api/update-category":
                    self.respond(p.update_category(body))
                elif url.path == "/api/delete-category":
                    self.respond(p.delete_category(body))
                elif url.path == "/api/set-level-enabled":
                    self.respond(p.set_level_enabled(body))
                elif url.path == "/api/set-level-daily":
                    self.respond(p.set_level_daily(body))
                elif url.path == "/api/move-level":
                    self.respond(p.move_level(body))
                elif url.path == "/api/trash-level":
                    self.respond(p.trash_level(body))
                elif url.path == "/api/restore-level":
                    self.respond(p.restore_level(body))
                elif url.path == "/api/delete-bin-level":
                    self.respond(p.delete_bin_level(body))
                else:
                    raise Problem("Not found", 404)
        except Problem as e:
            self.respond({"ok": False, "message": str(e), "errors": e.errors}, e.status)
        except (ValueError, KeyError, TypeError) as e:
            self.respond({"ok": False, "message": "Invalid data: " + str(e)}, 400)
        except OSError as e:
            self.respond({"ok": False, "message": "File operation failed: " + str(e)}, 500)

    def do_GET(self):
        self.dispatch("GET")

    def do_POST(self):
        self.dispatch("POST")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--port", type=int)
    group = parser.add_mutually_exclusive_group()
    group.add_argument("--configure-exports", action="store_true")
    group.add_argument("--check-exports", action="store_true")
    args = parser.parse_args()
    project = Project()
    result = project.exports(apply=not args.check_exports)
    print(result["message"], flush=True)
    if args.configure_exports or args.check_exports:
        return 0 if result["ok"] else 1
    port = args.port if args.port is not None else project.config["port"]
    with ThreadingHTTPServer(("127.0.0.1", port), Handler) as server:
        server.project = project
        print(f"Curious Eyes Level Editor: http://localhost:{server.server_port}", flush=True)
        try:
            server.serve_forever()
        except KeyboardInterrupt:
            print("\nEditor stopped.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
