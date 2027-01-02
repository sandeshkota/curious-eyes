import copy
import hashlib
import json
import os
from pathlib import Path
import sys
import tempfile
import unittest
import zipfile
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import release

SAMPLE = """[preset.0]
name="Web"
platform="Web"
export_filter="all_resources"
include_filter="*.json"
exclude_filter="tools/*"
[preset.0.options]
html/custom_html_shell="res://web/custom_shell.html"

[preset.1]
name="Android Release"
platform="Android"
export_filter="all_resources"
include_filter="*.json"
exclude_filter="my_private/*"
[preset.1.options]
package/unique_name="com.owner.curiouseyes"
gradle_build/use_gradle_build=false
gradle_build/export_format=0
version/code=15
version/name="0.9.0"
keystore/release_user="owner"
permissions/internet=false
"""

def fixture():
    return {"version": "1.2.3", "build": 16, "release_date": "2027-01-02",
            "channel": "development", "notes": ["Safer discovery", "New halo"],
            "show_whats_new": True, "auto_check_updates": False,
            "update_manifest_url": "", "download_url": ""}

class ReleaseTests(unittest.TestCase):
    def test_stable_release(self):
        self.assertEqual(release.validate_manifest(fixture(), True)["build"], 16)
    def test_development_not_publishable(self):
        data = dict(fixture(), version="0.1.0-dev", release_date="")
        self.assertEqual(release.validate_manifest(data)["version"], "0.1.0-dev")
        with self.assertRaises(ValueError):
            release.validate_manifest(data, True)
    def test_bad_metadata(self):
        for change in ({"build": True}, {"build": 0}, {"build": 2100000001}, {"version": "../bad"}, {"release_date":"2027-02-30"},
                       {"notes": []}, {"notes": ["a\nb"]}, {"notes": ["a"*181]}, {"auto_check_updates": True},
                       {"update_manifest_url":"http://insecure.com"}, {"download_url":"https://user:password@example.com"}):
            with self.subTest(change=change), self.assertRaises(ValueError):
                release.validate_manifest(dict(fixture(), **change), True)
    def test_android_package_and_identity_preserved(self):
        text, name = release.prepare_preset(SAMPLE, fixture(), "Android", aab=True)
        self.assertEqual(name, "Android Release")
        options = release.sections(text)["preset.1.options"]
        self.assertEqual(release.field(options, "version/name"), "1.2.3")
        self.assertEqual(release.field(options, "version/code"), "16")
        self.assertEqual(release.field(options, "gradle_build/export_format"), "1")
        self.assertEqual(release.field(options, "gradle_build/use_gradle_build"), "true")
        self.assertIn('package/unique_name="com.owner.curiouseyes"', options)
        self.assertIn('keystore/release_user="owner"', options)
        self.assertIn('launcher_icons/main_192x192=', options)
        self.assertIn("my_private/*", release.sections(text)["preset.1"])
        self.assertEqual(release.sections(text)["preset.0.options"], release.sections(SAMPLE)["preset.0.options"])
        self.assertEqual(release.field(options, "permissions/internet"), "false")
    def test_apk_and_optional_network_permission(self):
        text, _ = release.prepare_preset(SAMPLE, dict(fixture(), update_manifest_url="https://example.com/latest.json"), "Android")
        o = release.sections(text)["preset.1.options"]
        self.assertEqual(release.field(o, "gradle_build/export_format"), "0")
        self.assertEqual(release.field(o, "permissions/internet"), "true")
        self.assertEqual(release.field(o, "package/signed"), "true")
    def test_missing_or_unknown_preset(self):
        with self.assertRaises(ValueError):
            release.select_preset(SAMPLE, "Android", "not found")
    def test_web_preserves_custom_shell_and_excludes_private_dirs(self):
        text, name = release.prepare_preset(SAMPLE, fixture(), "Web")
        self.assertEqual(name, "Web")
        self.assertIn("res://web/custom_shell.html", text)
        self.assertIn("tests/*", release.sections(text)["preset.0"])
        self.assertIn("resources/release_build.json", release.sections(text)["preset.0"])
    def test_stage_only_stamps_version(self):
        with tempfile.TemporaryDirectory() as tmp:
            stage = Path(tmp)
            (stage / "resources").mkdir()
            (stage / "project.godot").write_text('[application]\nconfig/name="Curious Eyes"\nconfig/version="old"\n\n[rendering]\nfoo=true\n')
            release.stamp_stage(stage, fixture())
            self.assertIn('config/version="1.2.3"', (stage / "project.godot").read_text())
            self.assertEqual(json.loads((stage / release.MANIFEST).read_text())["channel"], "production")
            self.assertEqual(fixture()["channel"], "development")
    def test_no_enabled_content(self):
        with tempfile.TemporaryDirectory() as tmp:
            stage = Path(tmp)
            (stage / "levels").mkdir()
            (stage / "levels/level_registry.json").write_text('{"categories":[{"enabled":false,"levels":[{}]}]}')
            with self.assertRaises(ValueError):
                release.validate_playable(stage)
    def test_release_files_sha256(self):
        with tempfile.TemporaryDirectory() as tmp:
            dest = Path(tmp)
            binary = dest / "app.apk"
            binary.write_bytes(b"sample")
            release.release_metadata(dest, fixture(), [binary])
            self.assertEqual(json.loads((dest / "latest.json").read_text())["build"], 16)
            self.assertIn(hashlib.sha256(b"sample").hexdigest(), (dest / "SHA256SUMS.txt").read_text())
            self.assertIn("New halo", (dest / "release_notes.md").read_text())
    def test_web_archive_integrity_and_missing_artifact(self):
        with tempfile.TemporaryDirectory() as tmp:
            base = Path(tmp)
            web = base / "web"; web.mkdir()
            for name in ("index.html", "index.pck", "index.wasm", "index.js"):
                (web / name).write_bytes(b"sample")
            path = base / "web.zip"
            release.archive_web(web, path)
            with zipfile.ZipFile(path) as archive:
                self.assertIsNone(archive.testzip())
                self.assertIn("index.html", archive.namelist())
            (web / "index.wasm").unlink()
            with self.assertRaises(RuntimeError):
                release.archive_web(web, path)
    def test_signing_required(self):
        with patch.dict(os.environ, {}, clear=True), self.assertRaises(ValueError):
            release.require_signing()

if __name__ == "__main__":
    unittest.main()
