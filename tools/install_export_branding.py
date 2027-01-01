#!/usr/bin/env python3
"""Install export branding checks in the existing Curious Eyes GitHub workflows.

The same steps can be installed manually if the workflows have been customized.
Do not replace workflow files, package identity, signing or deployment settings.
"""
import argparse
from pathlib import Path
import re
import subprocess
import sys

from configure_branding import atomic_replace


def _insert_step(text, anchor, title, command):
    # Work with the existing workflow's normal step indentation. Refuse to
    # guess at unusual workflows, or overwrite a manually customized step.
    pattern = re.compile(r"(?m)^( +)- name: " + re.escape(anchor) + r"[ \t]*$")
    anchors = list(pattern.finditer(text))
    if len(anchors) != 1:
        raise ValueError(f"Expected exactly one step named '{anchor}'. See manual installation.")
    match = anchors[0]
    indent = match.group(1)
    block = f"{indent}- name: {title}\n{indent}  run: {command}\n"
    if block in text:
        return text
    if re.search(r"(?m)^ +- name: " + re.escape(title) + r"[ \t]*$", text):
        raise ValueError(f"Step '{title}' already exists with different contents. Review it manually.")
    return text[:match.start()] + block + "\n" + text[match.start():]


def patch_workflow(text, platform):
    if platform == "Web":
        path = "build/web/index.html"
        # The saved workflow exports this exact file; do not assume it for
        # a customized workflow that exports to a different location.
        verify_anchor = "Verify exported files"
        title = "Finalize and verify Web branding"
        command = f"python3 tools/finalize_web_branding.py {path}"
        expected = r'--export-release\s+["\']Web["\']\s+' + re.escape(path)
    elif platform == "Android":
        path = "build/android/CuriousEyes.apk"
        verify_anchor = "Verify APK and signature"
        title = "Verify packaged Android launcher icons"
        command = f"godot --headless --path . --script tools/level_editor/verify_android_branding.gd -- {path}"
        expected = r'--export-debug\s+["\']Android["\']\s+' + re.escape(path)
    else:
        raise ValueError(f"Unknown platform: {platform}")
    if not re.search(expected + r'(?=\s|$)', text):
        raise ValueError(f"Expected existing {platform} export to {path}. See manual installation.")
    updated = _insert_step(text, "Import project resources", "Configure Curious Eyes export branding",
                           f"python3 tools/configure_branding.py --require-platform {platform}")
    return _insert_step(updated, verify_anchor, title, command)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--project", type=Path, default=Path(__file__).resolve().parents[1])
    parser.add_argument("--web-workflow", default=".github/workflows/deploy-web.yml")
    parser.add_argument("--android-workflow", default=".github/workflows/android-build.yml")
    parser.add_argument("--check", action="store_true", help="Report pending edits without writing anything.")
    args = parser.parse_args()
    root = args.project.resolve()
    try:
        changes = []
        # Validate BOTH workflows before writing or changing project settings.
        for platform, filename in [("Web", args.web_workflow), ("Android", args.android_workflow)]:
            path = (root / filename).resolve()
            if not path.is_relative_to(root) or not path.is_file():
                raise ValueError(f"Workflow not found inside project: {filename}")
            old = path.read_text(encoding="utf-8")
            changes.append((path, old, patch_workflow(old, platform)))
        cmd = [sys.executable, str(Path(__file__).with_name("configure_branding.py")),
               "--project", str(root), "--require-platform", "Web", "--require-platform", "Android"]
        if args.check:
            result = subprocess.run(cmd + ["--check"], check=False)
            pending = any(old != new for _, old, new in changes)
            print("Workflow branding needs updating." if pending else "Workflow branding up to date.")
            return 1 if pending or result.returncode else 0
        subprocess.run(cmd, check=True)
        for path, old, new in changes:
            if old != new:
                atomic_replace(path, new, root / ".godot" / "branding" / "workflows")
                print(f"Updated {path.relative_to(root)}")
        print("Export branding configured. Existing export paths, signing and deployment steps preserved.")
        return 0
    except (OSError, ValueError, subprocess.CalledProcessError) as exc:
        parser.exit(1, f"Cannot install automatically: {exc}\nSee docs/export_branding_fix.md.\n")


if __name__ == "__main__":
    raise SystemExit(main())
