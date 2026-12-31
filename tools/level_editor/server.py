#!/usr/bin/env python3
"""Loopback-only level authoring server. Python 3.10+, standard library only."""
import argparse
import copy
import hashlib
import json
import mimetypes
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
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
STATIC = {"": "index.html", "/": "index.html", "/app.js": "app.js", "/geometry.js": "geometry.js", "/editor_model.js": "editor_model.js", "/style.css": "style.css"}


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
        self.config = config if config is not None else parse((EDITOR / "editor_config.json").read_bytes())
        self.validator = validator or self.godot_validate
        self.lock = threading.RLock()
        self.asset_dirs = {}
        for kind in ("background", "object"):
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
        if not any(path.is_relative_to(d) for d in dirs) or path.suffix.lower() not in IMAGE_EXTENSIONS or not path.is_file():
            raise Problem("Asset not found in permitted asset folders: " + value, 404)
        return path

    def assets(self):
        result = {}
        for kind, dirs in self.asset_dirs.items():
            entries = set()
            for d in dirs:
                for p in d.rglob("*"):
                    if p.is_file() and p.suffix.lower() in IMAGE_EXTENSIONS and p.resolve().is_relative_to(d):
                        entries.add("res://" + p.relative_to(self.root).as_posix())
            result[kind] = sorted(entries)
        return result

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

    def godot_validate(self, kind, data):
        exe = self.config.get("godot_executable") or os.environ.get("GODOT_BIN") or shutil.which("godot") or shutil.which("godot4")
        mac = "/Applications/Godot.app/Contents/MacOS/Godot"
        if not exe and Path(mac).is_file():
            exe = mac
        if not exe:
            raise Problem("Godot not found. Set godot_executable in editor_config.json or GODOT_BIN.", 503)
        try:
            with tempfile.TemporaryDirectory(prefix="curious-eyes-editor-") as d:
                candidate = Path(d) / "candidate.json"
                candidate.write_bytes(encode(data))
                result = subprocess.run([exe, "--headless", "--path", str(self.root), "--script",
                                         str(EDITOR / "validate_level.gd"), "--", kind, str(candidate)],
                                        capture_output=True, text=True, timeout=self.config.get("validation_timeout_seconds", 30))
        except (OSError, subprocess.TimeoutExpired) as e:
            raise Problem("Godot validation could not run: " + str(e), 503) from e
        for line in reversed(result.stdout.splitlines()):
            if line.startswith(MARKER):
                errors = parse(line[len(MARKER):])
                if not errors and (result.returncode != 0 or "SCRIPT ERROR:" in result.stderr):
                    break
                return errors
        raise Problem("Godot validation failed to start or finish. Import the project in Godot first.", 503,
                      [result.stderr[-3000:] or result.stdout[-3000:]])

    def verify_level(self, data):
        if not isinstance(data, dict) or not isinstance(data.get("id"), str) or not ID.fullmatch(data["id"]):
            raise Problem("Level ID must contain only letters, digits, underscores or hyphens (1–100 characters).")
        # Restrict all asset paths accepted over the editor API.
        if data.get("background") is not None:
            self.asset_path(data["background"], "background")
        if isinstance(data.get("targets"), list):
            for target in data["targets"]:
                if isinstance(target, dict) and isinstance(target.get("sprite"), dict):
                    self.asset_path(target["sprite"].get("path"), "object")
        errors = self.validator("level", data)
        if errors:
            raise Problem("Level validation failed", 422, errors)
        return {"ok": True, "warnings": (["No background selected."] if not data.get("background") else []) +
                ([f"Expected {self.config['expected_target_count']} targets; currently {len(data['targets'])}."]
                 if len(data["targets"]) != self.config["expected_target_count"] else [])}

    def save(self, request):
        with self.lock:
            data = request.get("data")
            validated = self.verify_level(data)
            path = request.get("path") or ("res://levels/" + data["id"] + ".json")
            p = self.level_path(path)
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
                elif url.path == "/api/bootstrap":
                    self.respond({"assets": p.assets(), "levels": p.list_levels(), "registry": p.registry_data(),
                                  "config": {k: v for k, v in p.config.items() if k != "godot_executable"}})
                elif url.path == "/api/asset":
                    file = p.asset_path(q.get("path", [""])[0])
                    self.send_bytes(file.read_bytes(), mimetypes.guess_type(file)[0] or "application/octet-stream")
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
                if url.path == "/api/validate":
                    self.respond(p.verify_level(body.get("data")))
                elif url.path == "/api/save":
                    self.respond(p.save(body))
                elif url.path == "/api/register":
                    self.respond(p.register(body))
                elif url.path == "/api/move-level":
                    self.respond(p.move_level(body))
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
