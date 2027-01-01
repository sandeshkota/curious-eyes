#!/usr/bin/env python3
"""Apply Curious Eyes brand settings without replacing project/export configuration."""
import argparse
import os
from pathlib import Path
import re
import shutil
import tempfile

from configure_android_icons import update as update_android, ICONS

BASE = "res://assets/ui/icons/"
PROJECT_SETTINGS = {
    "config/icon": f'"{BASE}brand_app_icon.png"',
    "boot_splash/show_image": "true",
    "boot_splash/image": f'"{BASE}brand_splash.png"',
    "boot_splash/bg_color": "Color(0.035294, 0.27451, 0.247059, 1)",
    "boot_splash/stretch_mode": "0",
}
WEB_SETTINGS = {
    "html/export_icon": "true",
    "progressive_web_app/icon_144x144": f'"{BASE}brand_web_144.png"',
    "progressive_web_app/icon_180x180": f'"{BASE}brand_web_180.png"',
    "progressive_web_app/icon_512x512": f'"{BASE}brand_app_icon.png"',
}
SECTION = re.compile(r"(?m)^\[([^\]\r\n]+)\][ \t]*\r?$")


def set_section(source, name, settings, create=False):
    matches = list(SECTION.finditer(source))
    for index, match in enumerate(matches):
        if match.group(1) != name:
            continue
        end = matches[index + 1].start() if index + 1 < len(matches) else len(source)
        body = source[match.end():end]
        for key, value in settings.items():
            pattern = re.compile(r"(?m)^" + re.escape(key) + r"[ \t]*=.*$")
            line = f"{key}={value}"
            if pattern.search(body):
                body = pattern.sub(lambda _: line, body)
            else:
                body = body.rstrip("\r\n") + "\n" + line + "\n\n"
        return source[:match.end()] + body + source[end:]
    if not create:
        raise ValueError(f"Missing [{name}] section.")
    return source.rstrip("\r\n") + f"\n\n[{name}]\n\n" + "".join(
        f"{key}={value}\n" for key, value in settings.items()
    )


def update_project(source):
    return set_section(source, "application", PROJECT_SETTINGS)


def update_exports(source):
    source, android_count = update_android(source)
    matches = list(SECTION.finditer(source))
    web = []
    for index, match in enumerate(matches):
        if not re.fullmatch(r"preset\.\d+", match.group(1)):
            continue
        end = matches[index + 1].start() if index + 1 < len(matches) else len(source)
        if re.search(r'(?m)^platform[ \t]*=[ \t]*"Web"[ \t]*$', source[match.end():end]):
            web.append(match.group(1))
    for name in web:
        source = set_section(source, name + ".options", WEB_SETTINGS, create=True)
    return source, android_count, len(web)


def atomic_replace(path, content, backup_dir):
    backup_dir.mkdir(parents=True, exist_ok=True)
    backup = backup_dir / (path.name + ".before_branding")
    if not backup.exists():
        shutil.copy2(path, backup)
    fd, temporary = tempfile.mkstemp(prefix=".ce-brand-", dir=path.parent)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as handle:
            handle.write(content)
        shutil.copymode(path, temporary)
        os.replace(temporary, path)
    finally:
        if os.path.exists(temporary):
            os.unlink(temporary)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--project", type=Path, default=Path(__file__).resolve().parents[1])
    parser.add_argument("--check", action="store_true", help="Check only; never write.")
    parser.add_argument("--require-platform", choices=["Web", "Android"], action="append", default=[],
                        help="Fail if a required export platform is missing (repeatable).")
    args = parser.parse_args()
    root = args.project.resolve()
    assets = set(ICONS.values()) | {
        value.strip('"') for value in [*PROJECT_SETTINGS.values(), *WEB_SETTINGS.values()]
        if value.startswith('"res://')
    } | {BASE + "brand_mark.png"}
    for asset in sorted(assets):
        if not (root / asset.removeprefix("res://")).is_file():
            parser.error(f"Missing brand asset {asset}")
    project = root / "project.godot"
    if not project.is_file():
        parser.error(f"No project.godot at {root}")
    current = project.read_text(encoding="utf-8")
    changes = [(project, current, update_project(current))]
    android_count = web_count = 0
    presets = root / "export_presets.cfg"
    if presets.is_file():
        current = presets.read_text(encoding="utf-8")
        updated, android_count, web_count = update_exports(current)
        changes.append((presets, current, updated))
        print(f"Found {android_count} Android and {web_count} Web preset(s).")
        if not android_count:
            print("No Android preset in this project yet. Run again after adding one.")
    else:
        print("No export presets. Run again after creating your presets.")
    counts = {"Android": android_count, "Web": web_count}
    for platform in args.require_platform:
        if counts[platform] == 0:
            parser.error(f"Required {platform} export preset is missing. No changes made.")
    pending = [(path, new) for path, old, new in changes if old != new]
    if args.check:
        print("Brand settings need updating." if pending else "Brand settings up to date.")
        return int(bool(pending))
    for path, new in pending:
        atomic_replace(path, new, root / ".godot" / "branding")
        print(f"Updated {path.name}; backup in .godot/branding.")
    print("Brand settings configured. App identifiers, signing, and unrelated settings preserved.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
