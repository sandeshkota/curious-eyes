#!/usr/bin/env python3
"""Generate immutable, data-only Curious Eyes level packages into a local content checkout."""
from __future__ import annotations
import argparse
import base64
import copy
import hashlib
import io
import json
import re
import sys
import zipfile
from pathlib import Path
from asset_pipeline import atomic_write, root_path, reference_set
from world_ids import assignments, assign_missing

ROOT = Path(__file__).resolve().parents[1]
ID = re.compile(r"[A-Za-z0-9_-]{1,100}\Z")
MAX_PACKAGE = 32 * 1048576
MAX_IMAGE = 8388608
MAX_ENTRIES = 256

def encode(data):
    return (json.dumps(data, ensure_ascii=False, sort_keys=True, indent=2, allow_nan=False) + "\n").encode()

def digest(data):
    return hashlib.sha256(data).hexdigest()

def read(path):
    return json.loads(path.read_text(encoding="utf-8"))

def ident(value):
    if not isinstance(value, str) or not ID.fullmatch(value):
        raise ValueError(f"Invalid content ID: {value!r}")
    return value

def source_path(root, value, prefix):
    if not isinstance(value, str) or not value.startswith("res://" + prefix) or ".." in value.split("/") or "\\" in value:
        raise ValueError(f"Invalid asset/level path: {value!r}")
    path = root_path(root, value[6:])
    if not path.is_file() or not path.is_relative_to((root / prefix).resolve()):
        raise ValueError(f"Missing source: {value}")
    return path

def references(data):
    """Yield writable fields for actual level assets, including decorations."""
    if data.get("background") is not None:
        yield data, "background"
    for key in ("targets", "decorations"):
        rows = data.get(key, [])
        if not isinstance(rows, list) or len(rows) > 100:
            raise ValueError(f"{key} must contain at most 100 items")
        for row in rows:
            if "sprite" in row:
                yield row["sprite"], "path"

def png(path):
    if path.suffix.lower() not in {".png",".webp",".jpg",".jpeg"}:
        raise ValueError(f"Downloadable packages require raster PNG/WebP/JPEG assets: {path}")
    from PIL import Image
    with Image.open(path) as im:
        w, h = im.size
        if min(w, h) < 1 or max(w, h) > 4096 or w*h > MAX_IMAGE:
            raise ValueError(f"Image exceeds 4096px / 8MP limits: {path}")
        result = io.BytesIO()
        im.convert("RGBA").save(result, "PNG", optimize=True)
        return result.getvalue()

def thumbnail(root, raw):
    if not raw.get("background"):
        return ""
    from PIL import Image
    with Image.open(source_path(root, raw["background"], "assets/")) as im:
        im.thumbnail((96,96), Image.Resampling.LANCZOS)
        buf = io.BytesIO()
        im.convert("RGB").quantize(colors=64).save(buf, "PNG", optimize=True)
        return base64.b64encode(buf.getvalue()).decode("ascii")

def package(root, raw, level_id, limit=MAX_PACKAGE):
    data = copy.deepcopy(raw)
    if data.get("id") != ident(level_id) or data.get("schema_version") != 1:
        raise ValueError("Level ID/schema mismatch")
    if not isinstance(data.get("name"), str) or not 1 <= len(data["name"].strip()) <= 100:
        raise ValueError("Invalid level name")
    scene = data.get("scene_size", {})
    if any(type(scene.get(k)) not in (int,float) or not 1 <= scene[k] <= 8192 or scene[k] != int(scene[k]) for k in ("width","height")):
        raise ValueError("Invalid scene dimensions")
    files = {}
    converted = {}
    for row, field in references(data):
        source = source_path(root, row[field], "assets/")
        if source not in converted:
            body = png(source)
            name = f"assets/{digest(body)}.png"
            files[name] = body
            converted[source] = name
        row[field] = converted[source]
    files["level.json"] = encode(data)
    if len(files["level.json"]) > 1048576 or len(files) > MAX_ENTRIES:
        raise ValueError("Too many package files or oversized level JSON")
    if sum(map(len, files.values())) > limit:
        raise ValueError("Package exceeds size limit")
    buffer = io.BytesIO()
    with zipfile.ZipFile(buffer, "w", compression=zipfile.ZIP_STORED, allowZip64=False) as z:
        for name, body in sorted(files.items()):
            entry = zipfile.ZipInfo(name, (1980,1,1,0,0,0))
            entry.compress_type = zipfile.ZIP_STORED
            z.writestr(entry, body)
    body = buffer.getvalue()
    if len(body) > limit:
        raise ValueError("Package exceeds size limit")
    return body

def configured_limit(root):
    config = root / "resources/content_config.tres"
    if config.is_file():
        m = re.search(r"(?m)^max_package_mb\s*=\s*(\d+)\s*$", config.read_text())
        if m:
            return min(128, max(1, int(m.group(1)))) * 1048576
    return MAX_PACKAGE

def publish(root, destination, validator=None, limit=None):
    root, destination = Path(root).resolve(), Path(destination).resolve()
    if destination == root or (destination / "project.godot").exists() or (destination.is_relative_to(root) and not destination.is_relative_to(root / "build")):
        raise ValueError("Choose a separate content checkout or build/content-publish, not the game source.")
    limit = configured_limit(root) if limit is None else limit
    registry = read(root / "levels/level_registry.json")
    aliases = assignments(registry["categories"], registry.get("retired_world_share_ids", []))
    catalog = {"schema_version":1, "protocol":1, "categories":[]}
    ids, level_count, size, reused = set(), 0, 0, 0
    thumbnail_budget = 400_000
    staged = []
    for category in registry["categories"]:
        cid = ident(category["id"])
        if cid in ids:
            raise ValueError(f"Duplicate category ID {cid}")
        ids.add(cid)
        for entry in category["levels"]:
            lid = ident(entry["id"])
            if lid in ids:
                raise ValueError(f"Duplicate content ID {lid}")
            ids.add(lid)
        if category.get("distribution", "bundled") != "downloadable" or not category.get("enabled", True):
            continue
        world = {key: category[key] for key in ("id","name","description","unlock_code_hash") if key in category}
        world["share_id"] = aliases[cid]
        world["levels"] = []
        for entry in category["levels"]:
            if not entry.get("enabled", True):
                continue
            raw = read(source_path(root, entry["path"], "levels/"))
            if validator:
                validator(raw)
            else:
                # CLI uses the exact same Godot validation as the editor.
                from level_editor.server import Project, Problem
                try:
                    Project(root).verify_level(raw)
                except Problem as e:
                    raise ValueError(f"{entry['id']}: {e}; " + "; ".join(e.errors)) from e
            body = package(root, raw, entry["id"], limit)
            sha = digest(body)
            filename = f"worlds/{cid}/levels/{entry['id']}_{sha}.zip"
            row = {"id":entry["id"], "name":raw["name"], "bytes":len(body), "sha256":sha}
            thumb = thumbnail(root, raw)
            if thumb and len(thumb) <= min(12000,thumbnail_budget):
                row["thumbnail"] = thumb
                thumbnail_budget -= len(thumb)
            world["levels"].append(row)
            staged.append((filename, body))
            size += len(body)
            level_count += 1
        if world["levels"]:
            if len(world["levels"]) > 100:
                raise ValueError("Too many levels in world (max 100)")
            catalog["categories"].append(world)
            staged.append((f"worlds/{cid}/manifest.json", encode(world)))
    if len(catalog["categories"]) > 100 or level_count > 2000 or len(encode(catalog)) > 1048576:
        raise ValueError("Catalog exceeds protocol limits")
    # No catalog is changed until every new package has been built/validated.
    for filename, body in staged:
        target = root_path(destination, filename)
        if target.is_file() and target.read_bytes() == body:
            reused += filename.endswith(".zip")
            continue
        atomic_write(target, body)
    destination.mkdir(parents=True, exist_ok=True)
    (destination / ".nojekyll").touch()
    atomic_write(destination / "catalog.json", encode(catalog))
    return {"ok": True, "message": f"Generated {level_count} level package(s) ({reused} unchanged, {size/1048576:.1f} MB). Copy/commit the output directory contents to the content repository.", "output":str(destination), "worlds":len(catalog["categories"]), "levels":level_count, "bytes":size, "reused":reused}

def strip_downloadable(stage):
    """Run ONLY in disposable Web or Android export staging. Keep shared and directly referenced art."""
    stage = Path(stage)
    path = stage / "levels/level_registry.json"
    registry = read(path)
    assigned = assign_missing(registry)
    remote = [c for c in registry["categories"] if c.get("distribution") == "downloadable"]
    if not remote:
        if assigned:
            atomic_write(path, encode(registry))
        return 0
    keep = [c for c in registry["categories"] if c.get("distribution") != "downloadable"]
    if not any(c.get("enabled",True) and any(l.get("enabled",True) for l in c["levels"]) for c in keep):
        raise ValueError("Keep at least one enabled bundled starter level for offline play.")
    kept_paths = {l["path"] for c in keep for l in c["levels"]}
    candidates = set()
    for category in remote:
        if category.get("thumbnail"):
            try:
                candidates.add(source_path(stage, category["thumbnail"], "assets/"))
            except ValueError:
                if category.get("enabled", True):
                    raise
        for entry in category["levels"]:
            if entry["path"] in kept_paths:
                continue
            try:
                level = source_path(stage, entry["path"], "levels/")
            except ValueError:
                if category.get("enabled", True) and entry.get("enabled", True):
                    raise
                continue
            if level == path:
                raise ValueError("Registry cannot be a level")
            data = read(level)
            if data.get("id") != entry["id"]:
                raise ValueError("Level ID mismatch during export staging")
            for row, field in references(data):
                try:
                    candidates.add(source_path(stage, row[field], "assets/"))
                except ValueError:
                    if category.get("enabled", True) and entry.get("enabled", True):
                        raise
            level.unlink()
    registry["categories"] = keep
    atomic_write(path, encode(registry))
    # Reference scan runs AFTER remote JSON removal. Includes other authored
    # JSON, runtime resources, UID references, and isolated tutorial artwork.
    used = reference_set(stage, candidates)
    removed = 0
    for candidate in candidates:
        name = candidate.relative_to(stage).as_posix()
        if name in used:
            continue
        candidate.unlink()
        candidate.with_name(candidate.name + ".import").unlink(missing_ok=True)
        preview = stage / "assets/previews" / candidate.relative_to(stage / "assets")
        for image in preview.parent.glob(preview.name + ".*.webp"):
            image.unlink()
            image.with_name(image.name + ".import").unlink(missing_ok=True)
        removed += 1
    return removed

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, default=ROOT / "build/content-publish")
    parser.add_argument("--max-package-mb", type=int, default=None, choices=range(1,129))
    args = parser.parse_args()
    try:
        print(json.dumps(publish(ROOT, args.output, limit=args.max_package_mb*1048576 if args.max_package_mb else None), indent=2))
    except (ValueError, OSError, ImportError, RuntimeError) as exc:
        print(f"Content generation failed: {exc}", file=sys.stderr)
        return 1
    return 0
if __name__ == "__main__":
    sys.exit(main())
