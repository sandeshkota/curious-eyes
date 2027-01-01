import subprocess
import shutil
import os
import sys
import tempfile
import unittest
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tools"))
from configure_branding import PROJECT_SETTINGS
from configure_android_icons import ICONS
from finalize_web_branding import finalize, HeadIcons, rewrite_head
from install_export_branding import patch_workflow


def workflow(platform):
    if platform == "Web":
        export = 'godot --headless --path . --export-release "Web" build/web/index.html'
        verify = "Verify exported files"
    else:
        export = 'godot --headless --path . --export-debug "Android" build/android/CuriousEyes.apk'
        verify = "Verify APK and signature"
    return f"""name: Build {platform}
jobs:
  build:
    steps:
      - name: Prepare private signing environment
        run: echo unchanged
      - name: Import project resources
        run: godot --headless --path . --editor --import
      - name: Export
        run: |
          {export}
      - name: {verify}
        run: echo verified
      - name: Upload artifact
        uses: actions/upload-artifact@v4
"""


class ExportBrandingTests(unittest.TestCase):
    def test_web_removes_stale_links_only(self):
        old = """<!doctype html>
<html><head>
  <title>Curious Eyes</title>
  <link rel='shortcut icon' href='/favicon.ico'>
  <link href="old.png" REL="ICON" type="image/png" />
  <link rel='apple-touch-icon-precomposed' href='old-touch.png'>
  <link rel='mask-icon' href='old.svg'>
  <link rel='stylesheet' href='main.css'>
  <meta name='description' content='An adventure'>
  <link rel='manifest' href='manifest.json'>
  <!-- <link rel='icon' href='comment.png'> -->
  <script>const fragment = "<link rel='icon' href='not-a-tag.png'>";</script>
</head><body><canvas></canvas><script>startGame();</script></body></html>"""
        new = rewrite_head(old, "curious-eyes-icon-new.png", "curious-eyes-touch-new.png")
        self.assertEqual([x[2]["href"] for x in HeadIcons(new).icons],
                         ["curious-eyes-icon-new.png", "curious-eyes-touch-new.png"])
        for keep in ["<title>Curious Eyes</title>", "href='main.css'", "href='manifest.json'",
                     "comment.png", "not-a-tag.png", "<body><canvas></canvas><script>startGame();</script></body>"]:
            self.assertIn(keep, new)
        for remove in ["href='/favicon.ico'", 'href="old.png"', "href='old-touch.png'", "href='old.svg'"]:
            self.assertNotIn(remove, new)
        self.assertEqual(rewrite_head(new, "curious-eyes-icon-new.png", "curious-eyes-touch-new.png"), new)

    def test_missing_head_fails(self):
        with self.assertRaises(ValueError):
            rewrite_head("<body>Game</body>", "icon.png", "touch.png")

    def test_no_icon_or_custom_head_placeholder_required(self):
        new = rewrite_head("<html><head><title>Test</title></head><body>game</body></html>", "i.png", "t.png")
        self.assertEqual(len(HeadIcons(new).icons), 2)

    def test_real_brand_bytes_copied_with_relative_content_versioned_names(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            assets = root / "assets/ui/icons"
            assets.mkdir(parents=True)
            for name in ["brand_app_icon.png", "brand_web_180.png"]:
                (assets / name).write_bytes((ROOT / "assets/ui/icons" / name).read_bytes())
            page = root / "build/web/index.html"
            page.parent.mkdir(parents=True)
            page.write_text("<html><head><link rel='icon' href='old.ico'></head><body>game</body></html>")
            (page.parent / "index.icon.png").write_bytes(b"old")
            icon, touch = finalize(root, page)
            self.assertTrue(icon.startswith("curious-eyes-icon-"))
            self.assertTrue(touch.startswith("curious-eyes-touch-"))
            self.assertNotIn("/", icon)
            self.assertEqual((page.parent / icon).read_bytes(), (assets / "brand_app_icon.png").read_bytes())
            self.assertEqual((page.parent / "index.icon.png").read_bytes(), (assets / "brand_app_icon.png").read_bytes())
            self.assertEqual((page.parent / touch).read_bytes(), (assets / "brand_web_180.png").read_bytes())
            self.assertTrue((root / ".godot/branding/web/index.html.before_branding").is_file())
            before = page.read_bytes()
            self.assertEqual(finalize(root, page), (icon, touch))
            self.assertEqual(page.read_bytes(), before)
            self.assertFalse(any(p.name.endswith(".before_branding") for p in page.parent.iterdir()))

    def test_workflows_patch_and_are_idempotent(self):
        for platform in ["Web", "Android"]:
            original = workflow(platform)
            edited = patch_workflow(original, platform)
            self.assertIn("Prepare private signing environment\n        run: echo unchanged", edited)
            self.assertIn(f"python3 tools/configure_branding.py --require-platform {platform}", edited)
            self.assertLess(edited.index("Configure Curious Eyes export branding"), edited.index("Import project resources"))
            after = "Finalize and verify Web branding" if platform == "Web" else "Verify packaged Android launcher icons"
            self.assertLess(edited.index("--export-"), edited.index(after))
            self.assertLess(edited.index(after), edited.index("Upload artifact"))
            self.assertEqual(patch_workflow(edited, platform), edited)
            self.assertEqual(edited.count("name: Upload artifact"), 1)

    def test_workflow_refuses_changed_output_path_or_missing_anchor(self):
        with self.assertRaises(ValueError):
            patch_workflow(workflow("Web").replace("build/web/index.html", "docs/game.html"), "Web")
        with self.assertRaises(ValueError):
            patch_workflow(workflow("Android").replace("Verify APK and signature", "Validate APK"), "Android")

    def test_strict_platform_requirement_does_not_change_project(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            assets = root / "assets/ui/icons"
            assets.mkdir(parents=True)
            for asset in (ROOT / "assets/ui/icons").glob("*.png"):
                (assets / asset.name).write_bytes(asset.read_bytes())
            project = root / "project.godot"
            original = '[application]\nconfig/icon="res://icon.svg"\n'
            project.write_text(original)
            (root / "export_presets.cfg").write_text('[preset.0]\nplatform="Web"\n')
            result = subprocess.run([sys.executable, str(ROOT / "tools/configure_branding.py"), "--project", str(root), "--require-platform", "Android"], capture_output=True)
            self.assertNotEqual(result.returncode, 0)
            self.assertEqual(project.read_text(), original)

    def test_installer_changes_only_expected_configuration_and_workflow_steps(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            assets = root / "assets/ui/icons"
            assets.mkdir(parents=True)
            for asset in (ROOT / "assets/ui/icons").glob("*.png"):
                (assets / asset.name).write_bytes(asset.read_bytes())
            project = root / "project.godot"
            project.write_text('[application]\nconfig/icon="res://icon.svg"\n[display]\nwindow/handheld/orientation=1\n')
            presets = root / "export_presets.cfg"
            presets.write_text('[preset.0]\nplatform="Web"\nexclude_filter="tools/level_editor/*"\n[preset.0.options]\nhtml/custom_html_shell="res://web/custom_shell.html"\n[preset.1]\nplatform="Android"\n[preset.1.options]\npackage/unique_name="com.example.game"\nkeystore/release="private.jks"\nversion/code=10\n')
            workflows = root / ".github/workflows"
            workflows.mkdir(parents=True)
            web, android = workflows / "deploy-web.yml", workflows / "android-build.yml"
            web.write_text(workflow("Web"))
            android.write_text(workflow("Android"))
            command = [sys.executable, str(ROOT / "tools/install_export_branding.py"), "--project", str(root)]
            result = subprocess.run(command, capture_output=True, text=True)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertIn("window/handheld/orientation=1", project.read_text())
            for key, value in PROJECT_SETTINGS.items():
                self.assertIn(f"{key}={value}", project.read_text())
            for key, value in ICONS.items():
                self.assertIn(f'{key}="{value}"', presets.read_text())
            for line in ['exclude_filter="tools/level_editor/*"', 'html/custom_html_shell="res://web/custom_shell.html"', 'package/unique_name="com.example.game"', 'keystore/release="private.jks"', 'version/code=10']:
                self.assertIn(line, presets.read_text())
            snapshot = [p.read_bytes() for p in (project, presets, web, android)]
            result = subprocess.run(command + ["--check"], capture_output=True, text=True)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(snapshot, [p.read_bytes() for p in (project, presets, web, android)])

    def test_installer_does_not_write_if_workflow_missing(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            path = root / ".github/workflows/deploy-web.yml"
            path.parent.mkdir(parents=True)
            original = workflow("Web")
            path.write_text(original)
            result = subprocess.run([sys.executable, str(ROOT / "tools/install_export_branding.py"), "--project", str(root)], capture_output=True)
            self.assertNotEqual(result.returncode, 0)
            self.assertEqual(path.read_text(), original)


    def test_packaged_android_icons_verified_and_wrong_or_missing_rejected(self):
        godot = os.environ.get("GODOT_BIN") or shutil.which("godot") or shutil.which("godot4")
        if not godot:
            mac = Path("/Applications/Godot.app/Contents/MacOS/Godot")
            godot = str(mac) if mac.is_file() else None
        if not godot:
            self.skipTest("Godot executable unavailable")
        names = {
            "icon": "android_launcher.png",
            "icon_foreground": "android_adaptive_foreground.png",
            "icon_background": "android_adaptive_background.png",
            "icon_monochrome": "android_adaptive_monochrome.png",
        }
        with tempfile.TemporaryDirectory() as temp:
            for case in ["good", "wrong", "missing"]:
                path = Path(temp) / (case + ".apk")
                with zipfile.ZipFile(path, "w") as z:
                    for key, source in names.items():
                        if case == "missing" and key == "icon_monochrome":
                            continue
                        if case == "wrong" and key == "icon":
                            source = "android_adaptive_background.png"
                        z.write(ROOT / "assets/ui/icons" / source, f"res/mipmap-xxxhdpi-v4/{key}.png")
                result = subprocess.run([godot, "--headless", "--path", str(ROOT), "--script",
                                         "tools/level_editor/verify_android_branding.gd", "--", str(path)],
                                        capture_output=True, text=True, timeout=30)
                self.assertEqual(result.returncode, 0 if case == "good" else 1, result.stdout + result.stderr)
                self.assertIn("APK branding " + ("PASS" if case == "good" else "FAIL"), result.stdout)
