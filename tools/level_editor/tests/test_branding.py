import sys
import tempfile
import threading
import unittest
from pathlib import Path
from urllib.error import HTTPError
from urllib.request import urlopen

sys.path.insert(0, str(Path(__file__).resolve().parents[2]))
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from configure_branding import update_project, update_exports, PROJECT_SETTINGS, WEB_SETTINGS
from configure_android_icons import ICONS
from server import Project, Handler, ThreadingHTTPServer

class BrandTests(unittest.TestCase):
    def test_preserve_project_configuration_and_are_idempotent(self):
        original = '[application]\nconfig/name="Custom Game"\nconfig/icon="res://icon.svg"\nboot_splash/show_image=false\n\n[display]\nwindow/size/viewport_width=1080\n'
        updated = update_project(original)
        self.assertIn('config/name="Custom Game"', updated)
        self.assertIn('[display]\nwindow/size/viewport_width=1080\n', updated)
        for key, value in PROJECT_SETTINGS.items():
            self.assertEqual(updated.count(f"{key}={value}"), 1)
        self.assertEqual(update_project(updated), updated)

    def test_preserve_android_signing_and_web_shell(self):
        original = '[preset.0]\nplatform="Android"\nexclude_filter="tools/level_editor/*"\n\n[preset.0.options]\npackage/unique_name="com.example.game"\nkeystore/release="private.jks"\nlauncher_icons/main_192x192="old.png"\n\n[preset.1]\nplatform="Web"\n\n[preset.1.options]\nhtml/custom_html_shell="res://web/custom_shell.html"\nprogressive_web_app/enabled=false\n'
        updated, android, web = update_exports(original)
        self.assertEqual((android, web), (1, 1))
        for line in ['exclude_filter="tools/level_editor/*"', 'package/unique_name="com.example.game"', 'keystore/release="private.jks"', 'html/custom_html_shell="res://web/custom_shell.html"', 'progressive_web_app/enabled=false']:
            self.assertIn(line, updated)
        for key, value in ICONS.items():
            self.assertIn(f'{key}="{value}"', updated)
        for key, value in WEB_SETTINGS.items():
            self.assertIn(f'{key}={value}', updated)
        self.assertEqual(update_exports(updated), (updated, 1, 1))

    def test_no_android_web_only_creates_no_android_preset(self):
        result, android, web = update_exports('[preset.3]\nplatform="Web"\n')
        self.assertEqual((android, web), (0, 1))
        self.assertIn('[preset.3.options]', result)
        self.assertNotIn("launcher_icons/", result)

    def test_only_fixed_brand_file_served_not_added_to_level_assets(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "project.godot").touch()
            (root / "levels").mkdir()
            icon = root / "assets/ui/icons/brand_app_icon.png"
            icon.parent.mkdir(parents=True)
            icon.write_bytes(b"icon fixture")
            project = Project(root, validator=lambda mode, data: [])
            self.assertFalse(any("brand_app_icon" in path for entries in project.assets().values() for path in entries))
            srv = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
            srv.project = project
            threading.Thread(target=srv.serve_forever, daemon=True).start()
            try:
                url = f"http://127.0.0.1:{srv.server_port}"
                with urlopen(url + "/brand-icon.png") as res:
                    self.assertEqual(res.headers.get_content_type(), "image/png")
                    self.assertEqual(res.read(), icon.read_bytes())
                with urlopen(url + "/") as res:
                    self.assertIn(b'href="/brand-icon.png"', res.read())
                with self.assertRaises(HTTPError):
                    urlopen(url + "/api/asset?path=res://assets/ui/icons/brand_app_icon.png")
                icon.unlink()
                with self.assertRaises(HTTPError) as error:
                    urlopen(url + "/brand-icon.png")
                self.assertEqual(error.exception.code, 404)
            finally:
                srv.shutdown()
                srv.server_close()
