#!/usr/bin/env python3
"""Curious Eyes Step 76: non-destructive asset audit, thumbnails, imports and export staging."""
import argparse
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
IMAGE_EXT = {".png", ".webp", ".jpg", ".jpeg"}
TEXT_EXT = {".gd", ".tscn", ".tres", ".res", ".json", ".godot", ".cfg", ".gdshader", ".ini"}
DEV_EXCLUDES = ("tools/level_editor/*", "tools/*", "tests/*", "docs/*", "build/*", "assets/previews/manifest.json", "resources/release_build.json", ".github/*", "android/*", "*.keystore", "*.jks", "*.p12", "*.pem", "*.key", ".env", ".env.*", "export_credentials.cfg")
DEV_DIRS = {".godot", ".git", ".github", ".venv", "venv", "build", "tools", "tests", "docs", "__pycache__", "node_modules"}
MANIFEST = "assets/previews/manifest.json"


def root_path(root, rel):
    path = (root / rel).resolve()
    if not path.is_relative_to(root.resolve()):
        raise ValueError(f"Outside project: {rel}")
    return path


def sha(path):
    h = hashlib.sha256()
    with path.open("rb") as f:
        for block in iter(lambda: f.read(1024 * 1024), b""):
            h.update(block)
    return h.hexdigest()


def atomic_write(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as f:
        tmp = Path(f.name)
        f.write(data)
    try:
        os.replace(tmp, path)
    finally:
        tmp.unlink(missing_ok=True)


def backup(root, path):
    target = root / ".godot" / "step76_backups" / str(time.time_ns()) / path.relative_to(root)
    target.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(path, target)
    return target


def pillow():
    try:
        from PIL import Image
        return Image
    except ImportError:
        raise SystemExit("Pillow is required for asset auditing/generation. Install with python3 -m pip install -r tools/performance/requirements.txt (prefer a virtual environment).")


def raster_assets(root):
    return sorted(p for p in (root / "assets").rglob("*")
                  if p.is_file() and not p.is_symlink() and p.suffix.lower() in IMAGE_EXT)


def rel(root, path):
    return path.relative_to(root).as_posix()


def runtime_text(root):
    # Scan runtime content including *all* authored JSON, even disabled and
    # unregistered levels. Tool configs, backups and Bin are excluded.
    sources = []
    for directory, dirs, files in os.walk(root):
        dirs[:] = [d for d in dirs if not d.startswith(".") and d not in {"__pycache__", "node_modules"} and not (Path(directory) == root and d in DEV_DIRS)]
        for name in files:
            path = Path(directory) / name
            if path.is_symlink() or path.suffix.lower() not in TEXT_EXT:
                continue
            if rel(root, path) in {"export_presets.cfg", "export_credentials.cfg", MANIFEST}:
                continue
            try:
                sources.append(path.read_text(encoding="utf-8"))
            except UnicodeError:
                # Binary .res may contain a UID or dependency not visible to
                # this scanner. Caller must avoid optional pruning in that case.
                if path.suffix == ".res":
                    raise ValueError(f"Binary resource prevents safe literal reference scan: {rel(root, path)}")
    return "\n".join(sources)


def reference_set(root, paths):
    source = runtime_text(root)
    referenced = set()
    for path in paths:
        name = rel(root, path)
        if name in source:
            referenced.add(name)
            continue
        sidecar = path.with_name(path.name + ".import")
        if sidecar.is_file():
            match = re.search(r'(?m)^uid="(uid://[^"]+)"', sidecar.read_text(encoding="utf-8"))
            if match and match.group(1) in source:
                referenced.add(name)
    return referenced


def preview_edges(root):
    script = (root / "scripts/core/performance_config.gd").read_text()
    config = (root / "resources/performance_config.tres").read_text()
    def value(key):
        override = re.search(rf"(?m)^{key}\s*=\s*(\d+)\s*$", config)
        default = re.search(rf"var {key}: int = (\d+)", script)
        if not (override or default):
            raise ValueError(f"Unable to read {key}")
        return max(128, min(1536, int((override or default).group(1))))
    return value("tile_preview_edge"), value("home_preview_edge")


def preview_rel(source, edge):
    if not source.startswith("assets/") or source.startswith("assets/previews/"):
        raise ValueError(f"Invalid preview source: {source}")
    return f"assets/previews/{source[7:]}.{edge}.webp"


def preview_sources(root):
    paths = [p for p in raster_assets(root) if not rel(root, p).startswith("assets/previews/")]
    # Backgrounds plus explicitly referenced category thumbnails or a custom
    # home image. Never generate thumbnails for every hidden-object sprite.
    try:
        refs = reference_set(root, paths)
    except ValueError:
        refs = set()
    return [p for p in paths if rel(root, p).startswith("assets/backgrounds/")
            or (rel(root, p) in refs and not rel(root, p).startswith(("assets/objects/", "assets/ui/")))]


def home_sources(root):
    # Larger preview only for the configured Home image and the first
    # available fallback, not every scene in a large library.
    result = set()
    for filename in ("scripts/ui/home_screen.gd", "scenes/menus/home_screen.tscn"):
        path = root / filename
        if path.is_file():
            result.update(re.findall(r'home_background_path[^\n=]*=\s*"res://(assets/[^"]+)"', path.read_text(encoding="utf-8")))
    try:
        registry = json.loads((root / "levels/level_registry.json").read_text())
        for category in registry.get("categories", []):
            if not category.get("enabled", True):
                continue
            for entry in category.get("levels", []):
                if not entry.get("enabled", True):
                    continue
                path = str(entry.get("path", ""))
                if not path.startswith("res://"):
                    continue
                level = json.loads(root_path(root, path[6:]).read_text())
                background = level.get("background")
                if isinstance(background, str) and background.startswith("res://assets/"):
                    result.add(background[6:])
                    return result
    except (OSError, ValueError, TypeError, AttributeError):
        pass  # Custom/invalid content still gets the runtime preview fallback.
    return result


def create_previews(root, quality=88, force=False):
    Image = pillow()
    manifest_path = root / MANIFEST
    try:
        previous = json.loads(manifest_path.read_text())
    except (OSError, ValueError):
        previous = {}
    updated = dict(previous) if isinstance(previous, dict) else {}
    made = skipped = 0
    tile_edge, home_edge = preview_edges(root)
    homes = home_sources(root)
    sources = sorted(set(preview_sources(root)) | {root_path(root, name) for name in homes if root_path(root, name).is_file() and root_path(root, name).suffix.lower() in IMAGE_EXT})
    for source in sources:
        name = rel(root, source)
        digest = sha(source)
        with Image.open(source) as image:
            # preserve aspect and transparency, never upscale
            image.load()
            for edge in sorted({tile_edge, home_edge} if name in homes else {tile_edge}):
                target = root_path(root, preview_rel(name, edge))
                key = rel(root, target)
                spec = {"source_sha256": digest, "edge": edge, "quality": quality}
                if not force and updated.get(key) == spec and target.is_file() and target.stat().st_mtime_ns >= source.stat().st_mtime_ns:
                    skipped += 1
                    continue
                thumb = image.convert("RGBA" if "A" in image.getbands() or "transparency" in image.info else "RGB")
                thumb.thumbnail((edge, edge), Image.Resampling.LANCZOS)
                target.parent.mkdir(parents=True, exist_ok=True)
                with tempfile.NamedTemporaryFile(dir=target.parent, suffix=".webp", delete=False) as f:
                    tmp = Path(f.name)
                try:
                    thumb.save(tmp, format="WEBP", quality=quality, method=5)
                    # Verify format and size before publishing.
                    with Image.open(tmp) as check:
                        check.verify()
                    os.replace(tmp, target)
                finally:
                    tmp.unlink(missing_ok=True)
                updated[key] = spec
                made += 1
    if updated != previous or not manifest_path.exists():
        atomic_write(manifest_path, (json.dumps(updated, indent=2, sort_keys=True) + "\n").encode())
    return made, skipped


def imported_size(root, p):
    sidecar = p.with_name(p.name + ".import")
    if not sidecar.is_file():
        return None
    matches = re.findall(r'"res://(\.godot/imported/[^"]+\.ctex)"', sidecar.read_text(encoding="utf-8"))
    files = [root / p for p in sorted(set(matches))]
    sizes = [f.stat().st_size for f in files if f.is_file()]
    return sum(sizes) if sizes else None


def audit(root):
    Image = pillow()
    paths = raster_assets(root)
    try:
        refs = reference_set(root, paths)
    except ValueError:
        refs = None
    rows = []
    groups = Counter()
    for p in paths:
        name = rel(root, p)
        row = {"path": name, "source_bytes": p.stat().st_size, "imported_bytes": imported_size(root, p),
               "literal_reference": (name in refs) if refs is not None else None, "sha256": sha(p)}
        try:
            with Image.open(p) as im:
                w, h = im.size
                alpha = "A" in im.getbands() or "transparency" in im.info
                kind = name.split("/")[1] if "/" in name else "other"
                row.update(width=w, height=h, alpha=alpha, rgba_estimate_bytes=w*h*4, group=kind)
                row["advisories"] = []
                if kind == "backgrounds" and max(w, h) > 2560:
                    row["advisories"].append("Large background: review zoom quality vs memory")
                if kind in {"objects", "decorations"} and max(w, h) > 768:
                    row["advisories"].append("Large object: inspect authored dimensions before reducing")
                groups[kind] += 1
        except (OSError, ValueError) as exc:
            row["error"] = str(exc)
        rows.append(row)
    duplicates = Counter(x["sha256"] for x in rows)
    return {"counts": dict(groups), "source_bytes": sum(x["source_bytes"] for x in rows),
            "imported_bytes_known": sum(x["imported_bytes"] or 0 for x in rows),
            "rgba_estimate_bytes_all": sum(x.get("rgba_estimate_bytes", 0) for x in rows),
            "duplicate_groups": sum(1 for n in duplicates.values() if n > 1),
            "assets": rows}


def import_plan(root, quality=0.9):
    """Only opaque gameplay backgrounds, lossless/compatible existing settings.
    No source resizing, no sprites, no changes to custom/VRAM import modes."""
    Image = pillow()
    plans = []
    for p in raster_assets(root):
        if not rel(root, p).startswith("assets/backgrounds/"):
            continue
        sidecar = p.with_name(p.name + ".import")
        if not sidecar.is_file():
            continue
        with Image.open(p) as image:
            if ("A" in image.getbands() or "transparency" in image.info) and image.convert("RGBA").getchannel("A").getextrema() != (255, 255):
                continue
        old = sidecar.read_text(encoding="utf-8")
        mode = re.search(r"(?m)^compress/mode=(\d+)$", old)
        if not mode or mode.group(1) not in {"0", "1"}:
            continue
        if not re.search(r"(?m)^compress/lossy_quality=.+$", old):
            continue
        changed = re.sub(r"(?m)^compress/mode=\d+$", "compress/mode=1", old)
        changed = re.sub(r"(?m)^compress/lossy_quality=.+$", f"compress/lossy_quality={quality:.3f}", changed)
        if changed != old:
            plans.append((sidecar, changed))
    return plans


def update_imports(root, quality, apply=False):
    plans = import_plan(root, quality)
    for path, changed in plans:
        print(("Apply: " if apply else "Would apply: ") + rel(root, path))
        if apply:
            backup(root, path)
            atomic_write(path, changed.encode("utf-8"))
    return len(plans)


def patch_presets(text):
    # Only modify top-level preset filter properties. Signing, options,
    # features, export paths and all platform settings remain byte-identical.
    def change(match):
        section = match.group(0)
        def merge(key, additions):
            nonlocal section
            pattern = rf'(?m)^{key}[ \t]*=[ \t]*"((?:[^"\\]|\\.)*)"[ \t]*$'
            field = re.search(pattern, section)
            if not field and re.search(rf"(?m)^{key}[ \t]*=", section):
                raise ValueError(f"Unsupported {key} syntax; refusing to edit presets")
            values = [x.strip() for x in field.group(1).split(",") if x.strip()] if field else []
            merged = values + [v for v in additions if v not in values]
            value = ",".join(merged)
            if field:
                section = section[:field.start(1)] + value + section[field.end(1):]
            else:
                section = section.rstrip() + f'\n{key}="{value}"\n\n'
        merge("include_filter", ("*.json",))
        merge("exclude_filter", DEV_EXCLUDES)
        return section
    result, count = re.subn(r"(?ms)^\[preset\.\d+\][ \t]*\n.*?(?=^\[|\Z)", change, text)
    if not count:
        raise ValueError("No Godot export presets found")
    return result, count


def patch_exports(root, apply=False):
    path = root / "export_presets.cfg"
    source = path.read_text(encoding="utf-8")
    patched, count = patch_presets(source)
    if patched != source and apply:
        print("Backup:", backup(root, path))
        atomic_write(path, patched.encode("utf-8"))
    return count, source != patched


def prune_candidates(root):
    paths = raster_assets(root)
    refs = reference_set(root, paths)
    unused = {rel(root, p) for p in paths
              if rel(root, p).startswith(("assets/backgrounds/", "assets/objects/", "assets/decorations/"))
              and rel(root, p) not in refs}
    # Generated thumbnails corresponding to an unused source can go too,
    # unless something actually refers to the thumbnail directly.
    for p in paths:
        name = rel(root, p)
        if name.startswith("assets/previews/") and name not in refs:
            match = re.fullmatch(r"assets/previews/(.+)\.\d+\.webp", name)
            if match and ("assets/" + match.group(1) in unused or not (root / "assets" / match.group(1)).is_file()):
                unused.add(name)
    return sorted(unused)


def stage_export(root, destination, omit=(), downloadable=False):
    omitted = set(omit) | {name + ".import" for name in omit}
    def ignore(directory, names):
        d = Path(directory)
        return [n for n in names if (d == root and n in DEV_DIRS) or n in {"__pycache__", ".DS_Store", "export_credentials.cfg", "override.cfg"}
                or Path(n).suffix.lower() in {".keystore", ".jks", ".p12", ".pem", ".key"}
                or n == ".env" or n.startswith(".env.")
                or rel(root, d/n) in omitted]
    shutil.copytree(root, destination, ignore=ignore)
    if downloadable:
        from content_publish import strip_downloadable
        print("Removed remote-only artwork:", strip_downloadable(destination))
    config = destination / "export_presets.cfg"
    patched, _ = patch_presets(config.read_text(encoding="utf-8"))
    config.write_text(patched, encoding="utf-8")
    # The cloned tree has no .godot UID cache yet. Resolve UID autoloads in
    # just the temporary project the same way the isolated test harness does.
    project_file = destination / "project.godot"
    project_text = project_file.read_text(encoding="utf-8")
    uid_paths = {f.read_text(encoding="utf-8").strip(): "res://" + rel(destination, f).removesuffix(".uid")
                 for f in destination.rglob("*.gd.uid")}
    def resolve(match):
        uid = match.group(1)
        if uid not in uid_paths:
            raise ValueError(f"Cannot resolve staged autoload UID {uid}")
        return '"*' + uid_paths[uid] + '"'
    project_file.write_text(re.sub(r'"\*(uid://[^"]+)"', resolve, project_text), encoding="utf-8")
    # The live-content check is copied into the isolated tree, never exported.
    validator = root / "tests/validate_live_content.gd"
    if validator.is_file():
        check = destination / "tests/validate_live_content.gd"
        check.parent.mkdir(exist_ok=True)
        shutil.copy2(validator, check)


def godot_command():
    return (os.environ.get("GODOT_BIN") or shutil.which("godot") or shutil.which("godot4")
            or "/Applications/Godot.app/Contents/MacOS/Godot")


def export_staged(root, preset, output, prune, debug, pack):
    output = Path(output).resolve()
    if output.exists():
        raise ValueError(f"Output already exists: {output}. Use a fresh path.")
    output.parent.mkdir(parents=True, exist_ok=True)
    omit = prune_candidates(root) if prune else []
    print("Optional literal-reference pruning:", len(omit), "images")
    for name in omit:
        print("  omit", name)
    with tempfile.TemporaryDirectory(prefix="curious-eyes-export-") as tmp:
        stage = Path(tmp) / "project"
        source_presets = (root / "export_presets.cfg").read_text(encoding="utf-8")
        android = any(re.search(r'(?m)^name="' + re.escape(preset) + r'"$', section) and 'platform="Android"' in section
                      for section in re.split(r'(?m)^\[preset\.\d+\]$', source_presets)[1:])
        web = any(re.search(r'(?m)^name="' + re.escape(preset) + r'"$', section) and 'platform="Web"' in section
                  for section in re.split(r'(?m)^\[preset\.\d+\]$', source_presets)[1:])
        stage_export(root, stage, omit, downloadable=android or web)
        if android:
            config = stage / "export_presets.cfg"
            from release import select_preset, replace_section, set_field
            key, _ = select_preset(config.read_text(), "Android", preset)
            config.write_text(replace_section(config.read_text(), key + ".options", lambda s: set_field(s,"permissions/internet","true")))
        # Isolate any autoload reads/writes performed by Godot during check.
        # --script tests skip normal saves; editor import does not run the game.
        # Existing user signing env vars and Godot SDK settings are inherited;
        # local credential files are NEVER copied. Use the existing CI env.
        binary = godot_command()
        result = subprocess.run([binary, "--headless", "--path", str(stage), "--editor", "--import", "--quit"],
                                capture_output=True, text=True)
        print(result.stdout)
        print(result.stderr, file=sys.stderr)
        if result.returncode or "SCRIPT ERROR:" in result.stdout + result.stderr or "Parse Error:" in result.stdout + result.stderr:
            raise RuntimeError("Staged Godot import failed")
        if (stage / "tests/validate_live_content.gd").is_file():
            subprocess.run([binary, "--headless", "--path", str(stage), "--script", "res://tests/validate_live_content.gd"], check=True)
        args = [binary, "--headless", "--path", str(stage),
                "--export-pack" if pack else ("--export-debug" if debug else "--export-release"),
                preset, str(output)]
        subprocess.run(args, check=True)
        if not output.is_file() or output.stat().st_size <= 0:
            raise RuntimeError("Godot did not create the expected output")
    print(f"Exported {output} ({output.stat().st_size:,} bytes)")


def mb(num):
    return f"{num / 1048576:.2f} MiB"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="command", required=True)
    audit_parser = sub.add_parser("audit")
    audit_parser.add_argument("--json", type=Path, help="Optional path for detailed audit JSON")
    prev = sub.add_parser("previews")
    prev.add_argument("--quality", type=int, default=88, choices=range(75, 101), metavar="75-100")
    prev.add_argument("--force", action="store_true")
    imp = sub.add_parser("imports")
    imp.add_argument("--quality", type=float, default=0.90)
    imp.add_argument("--apply", action="store_true")
    exp = sub.add_parser("configure-exports")
    exp.add_argument("--apply", action="store_true")
    sub.add_parser("prune-plan")
    build = sub.add_parser("export")
    build.add_argument("--preset", required=True)
    build.add_argument("--output", required=True)
    build.add_argument("--prune-unused", action="store_true")
    build.add_argument("--debug", action="store_true")
    build.add_argument("--pack-only", action="store_true")
    args = parser.parse_args()
    root = ROOT
    try:
        if args.command == "audit":
            data = audit(root)
            print("Images by folder:", data["counts"])
            print("Source files:", mb(data["source_bytes"]))
            print("Existing imported texture files (known):", mb(data["imported_bytes_known"]))
            print("Hypothetical all-images RGBA:", mb(data["rgba_estimate_bytes_all"]), "(not runtime usage)")
            print("Exact duplicate content groups:", data["duplicate_groups"])
            for row in sorted(data["assets"], key=lambda r: r.get("rgba_estimate_bytes", 0), reverse=True)[:15]:
                print(row["path"], f'{row.get("width", "?")}x{row.get("height", "?")}', mb(row["source_bytes"]), "; ".join(row.get("advisories", [])))
            if args.json:
                atomic_write(args.json.resolve(), (json.dumps(data, indent=2) + "\n").encode())
        elif args.command == "previews":
            made, skipped = create_previews(root, args.quality, args.force)
            print(f"Preview images generated: {made}; unchanged: {skipped}. Reimport in Godot.")
        elif args.command == "imports":
            if not 0.85 <= args.quality <= 1.0:
                raise ValueError("Background quality must be between 0.85 and 1.0")
            print(f"{update_imports(root, args.quality, args.apply)} sidecar updates. Original artwork remains untouched.")
        elif args.command == "configure-exports":
            count, changed = patch_exports(root, args.apply)
            print(f"{count} presets; {'filters updated' if changed and args.apply else 'changes proposed (use --apply)' if changed else 'already configured'}")
        elif args.command == "prune-plan":
            values = prune_candidates(root)
            print("Potentially unused literal-reference images (review dynamic paths before opting in):")
            for value in values:
                print(value)
            print(f"{len(values)} candidates; original project unchanged.")
        elif args.command == "export":
            export_staged(root, args.preset, args.output, args.prune_unused, args.debug, args.pack_only)
    except (OSError, ValueError, RuntimeError, subprocess.CalledProcessError) as exc:
        print("Asset pipeline:", exc, file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
