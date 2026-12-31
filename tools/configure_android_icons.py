#!/usr/bin/env python3
"""Update Android launcher icon paths without replacing export/signing settings."""
import argparse
import re
import os
from pathlib import Path

ICONS = {
    "launcher_icons/main_192x192": "res://assets/ui/icons/android_launcher.png",
    "launcher_icons/adaptive_foreground_432x432": "res://assets/ui/icons/android_adaptive_foreground.png",
    "launcher_icons/adaptive_background_432x432": "res://assets/ui/icons/android_adaptive_background.png",
    "launcher_icons/adaptive_monochrome_432x432": "res://assets/ui/icons/android_adaptive_monochrome.png",
}
HEADER = re.compile(r"(?m)^\[([^\]\r\n]+)\][ \t]*$")


def update(text):
    matches = list(HEADER.finditer(text))
    android = set()
    for i, m in enumerate(matches):
        name = m.group(1)
        end = matches[i+1].start() if i+1 < len(matches) else len(text)
        if re.fullmatch(r"preset\.\d+", name) and re.search(r'^platform\s*=\s*"Android"\s*$', text[m.end():end], re.M):
            android.add(name)
    if not android:
        return text, 0
    sections = []
    start = 0
    seen = set()
    for i, m in enumerate(matches):
        sections.append(text[start:m.start()])
        end = matches[i+1].start() if i+1 < len(matches) else len(text)
        section = text[m.start():end]
        if m.group(1).endswith(".options") and m.group(1)[:-8] in android:
            seen.add(m.group(1)[:-8])
            for key, value in ICONS.items():
                pattern = r"(?m)^" + re.escape(key) + r"\s*=.*$"
                line = f'{key}="{value}"'
                if re.search(pattern, section):
                    section = re.sub(pattern, lambda _: line, section)
                else:
                    section = section.rstrip("\n") + "\n" + line + "\n\n"
        sections.append(section)
        start = end
    sections.append(text[start:])
    result = "".join(sections)
    for name in sorted(android - seen):
        result = result.rstrip("\n") + f"\n\n[{name}.options]\n\n"
        result += "\n".join(f'{k}="{v}"' for k, v in ICONS.items()) + "\n"
    return result, len(android)


def main():
    args = argparse.ArgumentParser(description=__doc__)
    args.add_argument("--project", type=Path, default=Path(__file__).resolve().parents[1])
    args.add_argument("--check", action="store_true")
    options = args.parse_args()
    path = options.project / "export_presets.cfg"
    if not path.exists():
        print("No export_presets.cfg. Add an Android preset in Godot, then run this tool.")
        return 1
    for icon in ICONS.values():
        if not (options.project / icon.removeprefix("res://")).is_file():
            print(f"Missing icon asset: {icon}")
            return 1
    original = path.read_text()
    changed, count = update(original)
    if not count:
        print("No Android export preset. Add one in Godot, then run this tool.")
        return 1
    if original == changed:
        print(f"Launcher icons already configured in {count} Android preset(s).")
        return 0
    if options.check:
        print("Android launcher icons need updating.")
        return 1
    backup = options.project / ".godot" / "launcher_icons" / "export_presets.cfg.before_step73"
    backup.parent.mkdir(parents=True, exist_ok=True)
    if not backup.exists():
        backup.write_text(original)
    temp = path.with_suffix(".cfg.step73.tmp")
    temp.write_text(changed)
    os.replace(temp, path)
    print(f"Launcher icons configured in {count} Android preset(s). Signing and other settings preserved.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
