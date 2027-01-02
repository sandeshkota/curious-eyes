import sys
import tempfile
import unittest
from pathlib import Path
import threading
from urllib.request import Request, urlopen
from urllib.error import HTTPError
import json
import shutil

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from server import Project, Problem, Handler, ThreadingHTTPServer, patch_exports, encode, parse, EDITOR, ROOT


class EditorTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        (self.root / "project.godot").touch()
        (self.root / "levels").mkdir()
        for folder in ["assets/backgrounds", "assets/objects"]:
            p = self.root / folder
            p.mkdir(parents=True)
            (p / "test.png").write_bytes(b"fixture")
        self.registry = {"schema_version": 1, "categories": [{"id": "a", "name": "A", "levels": []}, {"id": "b", "name": "B", "levels": []}]}
        (self.root / "levels/level_registry.json").write_bytes(encode(self.registry))
        self.calls = []
        self.errors = []
        def validator(mode, data):
            self.calls.append(mode)
            return self.errors
        self.project = Project(self.root, validator=validator)
        self.data = {"schema_version": 1, "id": "level_test", "name": "Test", "level_number": 1, "difficulty": "beginner",
                     "scene_size": {"width": 100, "height": 200}, "background": "res://assets/backgrounds/test.png",
                     "targets": [{"id": "a", "name": "A", "color": "#ffffff", "position": {"x": .1, "y": .2},
                                  "sprite": {"path": "res://assets/objects/test.png", "width": 10, "height": 20}, "hitbox": {"type": "circle", "radius": 5}}]}
    def save(self, **kwargs):
        return self.project.save({"data": self.data, **kwargs})
    def registration(self, result, category="a"):
        return {"path": result["path"], "version": result["version"], "category": category, "registry_version": self.project.registry_data()["version"], "enabled": True}
    def token(self):
        return self.project.registry_data()["version"]

    def test_code_locked_category_create_update_and_clear(self):
        import hashlib
        code = " Garden-81 "
        request = {"id": "secret", "name": "Secret", "unlock_code": code,
                   "enabled": True, "registry_version": self.token()}
        created = self.project.create_category(request)
        row = created["data"]["categories"][-1]
        self.assertEqual(row["unlock_code_hash"], hashlib.sha256(b"GARDEN-81").hexdigest())
        self.assertNotIn("Garden-81", self.project.registry.read_text())
        with self.assertRaises(Problem):
            self.project.create_category({**request, "id": "other", "registry_version": self.token()})
        with self.assertRaises(Problem):
            self.project.create_category({**request, "id": "other", "unlock_code": "bad!", "registry_version": self.token()})
        updated = self.project.update_category({"id": "secret", "name": "Secret world", "enabled": True,
                                                "unlock_code": "", "registry_version": self.token()})
        self.assertEqual(updated["data"]["categories"][-1]["unlock_code_hash"], row["unlock_code_hash"])
        changed = self.project.update_category({"id": "secret", "name": "Secret world", "enabled": True,
                                                "unlock_code": "NEW-CODE", "registry_version": self.token()})
        self.assertNotEqual(changed["data"]["categories"][-1]["unlock_code_hash"], row["unlock_code_hash"])
        cleared = self.project.update_category({"id": "secret", "name": "Public", "enabled": True,
                                                "clear_unlock_code": True, "registry_version": self.token()})
        self.assertNotIn("unlock_code_hash", cleared["data"]["categories"][-1])

    def test_daily_category_configuration_and_backward_compatibility(self):
        create = {"id": "daily_world", "name": "Daily World", "enabled": True, "registry_version": self.token()}
        with self.assertRaises(Problem):
            self.project.create_category({**create, "daily_challenge_enabled": "false"})
        created = self.project.create_category({**create, "daily_challenge_enabled": False})
        self.assertFalse(created["data"]["categories"][-1]["daily_challenge_enabled"])
        update = {"id": "daily_world", "name": "Edited", "enabled": True, "registry_version": self.token()}
        old_client = self.project.update_category(update)
        self.assertFalse(old_client["data"]["categories"][-1]["daily_challenge_enabled"])
        with self.assertRaises(Problem):
            self.project.update_category({**update, "daily_challenge_enabled": True})
        with self.assertRaises(Problem):
            self.project.update_category({**update, "registry_version": self.token(), "daily_challenge_enabled": 1})
        result = self.project.update_category({**update, "registry_version": self.token(), "daily_challenge_enabled": True})
        self.assertTrue(result["data"]["categories"][-1]["daily_challenge_enabled"])

    def test_daily_level_eligibility_preserves_content_and_enabled_flag(self):
        saved = self.save()
        self.project.register({**self.registration(saved), "enabled": False})
        path = self.project.level_path(saved["path"])
        original = path.read_bytes()
        request = {"category": "a", "id": self.data["id"], "path": saved["path"],
                   "daily_challenge_enabled": False, "registry_version": self.token()}
        result = self.project.set_level_daily(request)
        entry = result["data"]["categories"][0]["levels"][0]
        self.assertFalse(entry["daily_challenge_enabled"])
        self.assertFalse(entry["enabled"])
        self.assertEqual(path.read_bytes(), original)
        before = self.project.registry_data()
        for bad in [{"registry_version": "stale"}, {"id": "wrong"}, {"category": "missing"},
                    {"path": "res://levels/wrong.json"}, {"daily_challenge_enabled": 1}]:
            with self.assertRaises(Problem):
                self.project.set_level_daily({**request, "registry_version": self.token(), **bad})
            self.assertEqual(self.project.registry_data(), before)
        self.errors = ["Rejected registry"]
        with self.assertRaises(Problem):
            self.project.set_level_daily({**request, "registry_version": self.token(), "daily_challenge_enabled": True})
        self.assertEqual(self.project.registry_data(), before)
        self.errors = []
        result = self.project.set_level_daily({**request, "registry_version": self.token(), "daily_challenge_enabled": True})
        self.assertTrue(result["data"]["categories"][0]["levels"][0]["daily_challenge_enabled"])
        self.assertFalse(result["data"]["categories"][0]["levels"][0]["enabled"])
        self.assertEqual(path.read_bytes(), original)

    def test_enable_disable_and_delete_category_preserve_level_files(self):
        saved = self.save()
        self.project.register({**self.registration(saved), "enabled": False})
        entry = self.project.registry_data()["data"]["categories"][0]["levels"][0]
        request = {"category":"a", "id":entry["id"], "path":entry["path"],
                   "enabled":True, "registry_version":self.token()}
        old_bytes = self.project.level_path(saved["path"]).read_bytes()
        with self.assertRaises(Problem):
            self.project.set_level_enabled({**request, "registry_version":"stale"})
        result = self.project.set_level_enabled(request)
        self.assertTrue(result["data"]["categories"][0]["levels"][0]["enabled"])
        self.assertEqual(self.project.level_path(saved["path"]).read_bytes(), old_bytes)
        self.project.set_level_enabled({**request, "enabled":False, "registry_version":self.token()})
        self.assertFalse(self.project.registry_data()["data"]["categories"][0]["levels"][0]["enabled"])
        with self.assertRaises(Problem):
            self.project.delete_category({"id":"a", "confirm_id":"b", "registry_version":self.token()})
        result = self.project.delete_category({"id":"a", "confirm_id":"a", "registry_version":self.token()})
        self.assertEqual([c["id"] for c in result["data"]["categories"]], ["b"])
        self.assertEqual(self.project.level_path(saved["path"]).read_bytes(), old_bytes)
        self.assertIn(saved["path"], [l["path"] for l in self.project.list_levels()])
        self.assertTrue(list(self.project.backups.rglob("*.bak")))

    def test_enable_invalid_level_and_delete_validation_failure_are_atomic(self):
        saved = self.save()
        self.project.register({**self.registration(saved), "enabled": False})
        self.errors = ["Bad content"]
        before = self.project.registry_data()
        with self.assertRaises(Problem):
            self.project.set_level_enabled({"category":"a", "id":self.data["id"], "path":saved["path"],
                                            "enabled":True, "registry_version":self.token()})
        with self.assertRaises(Problem):
            self.project.delete_category({"id":"a", "confirm_id":"a", "registry_version":self.token()})
        self.assertEqual(self.project.registry_data(), before)

    def test_save_and_backup(self):
        saved = self.save()
        self.assertEqual(self.project.read(saved["path"])["data"], self.data)
        self.assertEqual(self.project.registry_data()["data"], self.registry)
        old = self.project.read(saved["path"])
        self.data["name"] = "Changed"
        self.save(path=saved["path"], version=saved["version"])
        backups = list(self.project.backups.rglob("*.bak"))
        self.assertEqual(len(backups), 1)
        self.assertEqual(parse(backups[0].read_bytes()), old["data"])
    def test_stale_and_existing(self):
        saved = self.save()
        with self.assertRaises(Problem): self.save()
        with self.assertRaises(Problem): self.save(path=saved["path"], version="bad")
        self.data["id"] = "changed"
        with self.assertRaises(Problem): self.save(path=saved["path"], version=saved["version"])
    def test_duplicate_id_different_path(self):
        self.save()
        with self.assertRaises(Problem): self.save(path="res://levels/another.json")
    def test_validation_rejected_before_write(self):
        self.errors = ["Invalid polygon"]
        with self.assertRaises(Problem): self.save()
        self.assertEqual(self.project.list_levels(), [])
    def test_invalid_ids_and_paths(self):
        for path in ("res://levels/../project.godot", "res://levels/level_registry.json", "res://levels/../../outside.json"):
            with self.assertRaises(Problem): self.project.level_path(path)
        self.data["id"] = "../illegal"
        with self.assertRaises(Problem): self.save()
    def test_decoration_assets_reuse_objects_and_allow_dedicated_folder(self):
        folder = self.root / "assets/decorations"
        folder.mkdir()
        (folder / "plant.png").write_bytes(b"fixture")
        assets = self.project.assets()
        self.assertIn("res://assets/decorations/plant.png", assets["decoration"])
        self.assertIn("res://assets/objects/test.png", assets["decoration"])
        self.assertNotIn("res://assets/decorations/plant.png", assets["object"])
        self.data["decorations"] = [{"id": "prop", "sprite": {"path": "res://assets/decorations/plant.png"}, "position": {"x": .5, "y": .5}}]
        result = self.save()
        self.assertEqual(self.project.read(result["path"])["data"]["decorations"], self.data["decorations"])
        self.data["decorations"][0]["sprite"]["path"] = "res://project.godot"
        with self.assertRaises(Problem):
            self.project.verify_level_paths(self.data)

    def test_reusable_zones_are_versioned_and_isolated_by_background(self):
        bg = "res://assets/backgrounds/test.png"
        other = "res://assets/backgrounds/other.png"
        (self.root / "assets/backgrounds/other.png").write_bytes(b"fixture")
        original = self.project.read_zones(bg)
        self.assertEqual(original["zones"], [])
        zone = {"id": "shelf", "name": "Shelf", "kind": "target", "filters": "book,apple",
                "x": .1, "y": .2, "width": .6, "height": .3}
        stored = self.project.save_zones({"background": bg, "zones": [zone], "version": original["version"]})
        self.assertEqual(self.project.read_zones(bg), stored)
        self.assertEqual(self.project.read_zones(other)["zones"], [])
        with self.assertRaises(Problem) as ex:
            self.project.save_zones({"background": bg, "zones": [], "version": original["version"]})
        self.assertEqual(ex.exception.status, 409)
        cleared = self.project.save_zones({"background": bg, "zones": [], "version": stored["version"]})
        self.assertEqual(cleared["zones"], [])
        self.assertTrue(list(self.project.backups.rglob("*.bak")))
        self.assertEqual(self.project.list_levels(), [])
        self.assertEqual(self.project.registry_data()["data"], self.registry)

    def test_zone_validation_does_not_write_invalid_data(self):
        bg = "res://assets/backgrounds/test.png"
        version = self.project.read_zones(bg)["version"]
        zone = {"id": "one", "name": "One", "kind": "any", "filters": "",
                "x": .1, "y": .2, "width": .6, "height": .3}
        for value in ([{**zone, "x": True}], [{**zone, "width": 1}], [{**zone, "height": 0}],
                      [{**zone, "kind": "unknown"}], [{**zone, "filters": ["bad"]}], [zone, zone], "bad"):
            with self.subTest(value=value), self.assertRaises(Problem):
                self.project.save_zones({"background": bg, "version": version, "zones": value})
        self.assertFalse(self.project.zones_file.exists())
        with self.assertRaises(Problem):
            self.project.read_zones("res://assets/objects/test.png")

    def test_tutorial_assets_are_excluded_even_with_broad_asset_roots(self):
        p = self.root / "assets/tutorial"
        p.mkdir()
        (p / "practice.png").write_bytes(b"fixture")
        config = dict(self.project.config)
        config.update(background_directories=["assets"], object_directories=["assets"])
        project = Project(self.root, config=config, validator=lambda *args: [])
        for kind, paths in project.assets().items():
            self.assertFalse(any("/tutorial/" in v for v in paths), kind)
            with self.assertRaises(Problem):
                project.asset_path("res://assets/tutorial/practice.png", kind)
        with self.assertRaises(Problem):
            project.asset_path("res://assets/tutorial/practice.png")

    def test_asset_paths(self):
        self.assertEqual(len(self.project.assets()["object"]), 1)
        with self.assertRaises(Problem): self.project.asset_path("res://project.godot")
        with self.assertRaises(Problem): self.project.asset_path("res://assets/objects/test.png", "background")
        (self.root / "assets/objects/link.png").symlink_to(self.root / "project.godot")
        with self.assertRaises(Problem): self.project.asset_path("res://assets/objects/link.png")
    def test_create_category_and_register(self):
        version = self.project.registry_data()["version"]
        request = {"id": "new_world", "name": " New World ", "description": "New scenes", "enabled": False, "registry_version": version}
        result = self.project.create_category(request)
        created = result["data"]["categories"][-1]
        self.assertEqual(created, {"id": "new_world", "name": "New World", "description": "New scenes", "enabled": False, "levels": [], "share_id": "VWAJXH"})
        self.assertEqual(result["data"]["categories"][:-1], self.registry["categories"])
        self.assertEqual(len(list(self.project.backups.rglob("*.bak"))), 1)
        saved = self.save()
        registered = self.project.register(self.registration(saved, "new_world"))
        self.assertEqual(registered["data"]["categories"][-1]["levels"][0]["id"], self.data["id"])
        self.assertEqual(registered["data"]["categories"][-1]["share_id"], created["share_id"])

    def test_category_validation_and_stale_registry_are_atomic(self):
        version = self.project.registry_data()["version"]
        request = {"id": "fresh", "name": "Fresh", "registry_version": version}
        for invalid in [{"id": "a"}, {"id": "A"}, {"id": "bin"}, {"id": "../escape"}, {"id": "__unregistered__"}, {"name": " "}, {"enabled": "true"}, {"registry_version": "stale"}]:
            with self.assertRaises(Problem):
                self.project.create_category({**request, **invalid})
            self.assertEqual(self.project.registry_data()["version"], version)
        self.errors = ["Rejected registry"]
        with self.assertRaises(Problem):
            self.project.create_category(request)
        self.assertEqual(self.project.registry_data()["version"], version)
        self.assertFalse(list(self.project.backups.rglob("*.bak")))

    def test_register_and_idempotency(self):
        saved = self.save()
        req = self.registration(saved)
        result = self.project.register(req)
        self.assertEqual(result["data"]["categories"][0]["levels"][0]["id"], self.data["id"])
        self.assertEqual(result["data"]["categories"][1]["levels"], [])
        self.assertIn("registry", self.calls)
        again = self.project.register(self.registration(saved))
        self.assertTrue(again["unchanged"])
        self.assertEqual(len(list(self.project.backups.rglob("*.bak"))), 1)
        with self.assertRaises(Problem): self.project.register(self.registration(saved, "b"))
    def move_request(self, saved, source="a", destination="b"):
        return {**self.registration(saved, destination), "source_category": source}

    def test_move_preserves_entry_and_level_file(self):
        saved = self.save()
        result = self.project.register({**self.registration(saved), "enabled": False})
        data = result["data"]
        original_entry = data["categories"][0]["levels"][0]
        original_entry["future_metadata"] = {"custom": True}
        data["categories"][1]["levels"].append({"id": "existing", "path": "res://levels/existing.json", "enabled": False})
        self.project.registry.write_bytes(encode(data))
        original_level = self.project.level_path(saved["path"]).read_bytes()
        before_backup = self.project.registry.read_bytes()
        result = self.project.move_level(self.move_request(saved))
        self.assertEqual(result["data"]["categories"][0]["levels"], [])
        self.assertEqual(result["data"]["categories"][1]["levels"][-1], original_entry)
        self.assertEqual(result["data"]["categories"][1]["levels"][0]["id"], "existing")
        self.assertEqual(self.project.level_path(saved["path"]).read_bytes(), original_level)
        self.assertIn(before_backup, [p.read_bytes() for p in self.project.backups.rglob("*.bak")])
        self.assertEqual(self.project.read(saved["path"])["version"], saved["version"])
        self.assertEqual(self.calls[-2:], ["level", "registry"])

    def test_move_same_category_is_noop(self):
        saved = self.save()
        self.project.register(self.registration(saved))
        old = self.project.registry_data()
        backup_count = len(list(self.project.backups.rglob("*.bak")))
        result = self.project.move_level(self.move_request(saved, destination="a"))
        self.assertTrue(result["unchanged"])
        self.assertEqual(self.project.registry_data(), old)
        self.assertEqual(len(list(self.project.backups.rglob("*.bak"))), backup_count)

    def test_move_rejects_unregistered_and_stale_requests(self):
        saved = self.save()
        with self.assertRaises(Problem): self.project.move_level(self.move_request(saved))
        self.project.register(self.registration(saved))
        old = self.project.registry_data()
        for changes in ({"source_category": "b"}, {"category": "invalid"}, {"version": "bad"}, {"registry_version": "bad"}):
            with self.assertRaises(Problem): self.project.move_level({**self.move_request(saved), **changes})
        self.assertEqual(self.project.registry_data(), old)

    def test_move_rejects_duplicate_or_mismatched_entry(self):
        saved = self.save()
        self.project.register(self.registration(saved))
        data = self.project.registry_data()["data"]
        duplicate = data["categories"][0]["levels"][0].copy()
        data["categories"][1]["levels"].append(duplicate)
        self.project.registry.write_bytes(encode(data))
        before = self.project.registry_data()
        with self.assertRaises(Problem): self.project.move_level(self.move_request(saved))
        self.assertEqual(self.project.registry_data(), before)
        data["categories"][1]["levels"].clear()
        data["categories"][0]["levels"][0]["id"] = "wrong_id"
        self.project.registry.write_bytes(encode(data))
        before = self.project.registry_data()
        with self.assertRaises(Problem): self.project.move_level(self.move_request(saved))
        self.assertEqual(self.project.registry_data(), before)

    def test_move_validator_failure(self):
        saved = self.save()
        self.project.register(self.registration(saved))
        old = self.project.registry_data()
        self.project.validator = lambda mode, data: ["Invalid registry"] if mode == "registry" else []
        with self.assertRaises(Problem): self.project.move_level(self.move_request(saved))
        self.assertEqual(self.project.registry_data(), old)

    def test_move_rejects_external_change_during_validation(self):
        saved = self.save()
        self.project.register(self.registration(saved))
        external = self.project.registry_data()["data"]
        external["categories"][0]["name"] = "Changed externally"
        def validator(mode, data):
            if mode == "registry":
                self.project.registry.write_bytes(encode(external))
            return []
        self.project.validator = validator
        with self.assertRaises(Problem): self.project.move_level(self.move_request(saved))
        self.assertEqual(self.project.registry_data()["data"], external)

    def test_move_rejects_level_change_during_validation(self):
        saved = self.save()
        self.project.register(self.registration(saved))
        before = self.project.registry_data()
        def validator(mode, data):
            if mode == "registry":
                self.project.level_path(saved["path"]).write_bytes(encode({**self.data, "name": "External edit"}))
            return []
        self.project.validator = validator
        with self.assertRaises(Problem): self.project.move_level(self.move_request(saved))
        self.assertEqual(self.project.registry_data(), before)

    def test_register_requires_current_tokens(self):
        saved = self.save()
        req = self.registration(saved)
        with self.assertRaises(Problem): self.project.register({**req, "category": "missing"})
        with self.assertRaises(Problem): self.project.register({**req, "registry_version": "bad"})
        with self.assertRaises(Problem): self.project.register({**req, "version": "bad"})
        self.assertEqual(self.project.registry_data()["data"], self.registry)
    def test_register_validator_failure(self):
        saved = self.save()
        self.project.validator = lambda mode, data: ["Invalid registry"] if mode == "registry" else []
        with self.assertRaises(Problem): self.project.register(self.registration(saved))
        self.assertEqual(self.project.registry_data()["data"], self.registry)
    def test_unknown_properties_preserved(self):
        self.data["future_property"] = {"custom": 1}
        saved = self.save()
        self.assertEqual(self.project.read(saved["path"])["data"]["future_property"], {"custom": 1})
    def test_export_patch(self):
        source = '[preset.0]\nname="Web"\nexclude_filter="old/*"\n[preset.0.options]\ncustom="stay"\n[preset.1]\nname="Android"\ninclude_filter="*.json"\n[preset.1.options]\nkeystore/debug="secret"\n'
        patched, count = patch_exports(source)
        self.assertEqual(count, 2)
        self.assertIn('exclude_filter="old/*,tools/level_editor/*"', patched)
        self.assertEqual(patched.count("tools/level_editor/*"), 2)
        self.assertIn('keystore/debug="secret"', patched)
        self.assertIn('include_filter="*.json"', patched)
        self.assertEqual(patch_exports(patched)[0], patched)
        (self.root / "export_presets.cfg").write_text(source)
        self.assertFalse(self.project.exports()["ok"])
        self.assertTrue(self.project.exports(True)["changed"])
        self.assertTrue(self.project.exports()["ok"])
        self.assertEqual(len(list(self.project.backups.rglob("*.bak"))), 1)
    def test_HTTP(self):
        srv = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        srv.project = self.project
        t = threading.Thread(target=srv.serve_forever, daemon=True)
        t.start()
        self.addCleanup(srv.server_close)
        self.addCleanup(srv.shutdown)
        url = "http://127.0.0.1:" + str(srv.server_port)
        with urlopen(url+"/api/bootstrap") as res:
            self.assertEqual(json.load(res)["assets"]["object"], ["res://assets/objects/test.png"])
        from urllib.parse import quote
        bg = "res://assets/backgrounds/test.png"
        with urlopen(url+"/api/zones?background="+quote(bg, safe="")) as res:
            snapshot = json.load(res)
            self.assertEqual(snapshot["zones"], [])
        zone = {"id": "zone", "name": "Zone", "kind": "any", "filters": "", "x": 0, "y": 0, "width": .5, "height": .5}
        with urlopen(Request(url+"/api/zones", data=encode({"background": bg, "version": snapshot["version"], "zones": [zone]}), headers={"Content-Type":"application/json"}), timeout=5) as res:
            self.assertEqual(json.load(res)["zones"], [zone])
        for script in ["level_generator.js", "generator_ui.js"]:
            with urlopen(url+"/"+script) as res:
                self.assertEqual(res.status, 200)
        with urlopen(Request(url+"/api/save", data=encode({"data":self.data}), headers={"Content-Type":"application/json"}), timeout=5) as res:
            self.assertTrue(json.load(res)["ok"])
        saved = self.project.read("res://levels/level_test.json")
        self.project.register(self.registration(saved))
        with urlopen(Request(url+"/api/move-level", data=encode(self.move_request(saved)), headers={"Content-Type":"application/json"}), timeout=5) as res:
            result = json.load(res)
            self.assertEqual(result["data"]["categories"][1]["levels"][0]["id"], self.data["id"])
        with urlopen(Request(url+"/api/trash-level", data=encode(self.trash_request(saved, source="b")), headers={"Content-Type":"application/json"}), timeout=5) as res:
            item = json.load(res)["bin"][0]
        with urlopen(Request(url+"/api/restore-level", data=encode(self.bin_request(item, category="b")), headers={"Content-Type":"application/json"}), timeout=5) as res:
            self.assertTrue(json.load(res)["ok"])
        with self.assertRaises(HTTPError) as error:
            urlopen(Request(url+"/api/save", data=encode({"data":self.data}), headers={"Content-Type":"application/json", "Origin":"https://other.example"}))
        self.assertEqual(error.exception.code, 403)
        with self.assertRaises(HTTPError):
            urlopen(url+"/api/asset?path=res://project.godot")


    def trash_request(self, saved, source="a"):
        return {**self.registration(saved), "source_category": source}

    def bin_request(self, item, **extra):
        return {"id": item["id"], "version": item["version"],
                "registry_version": self.project.registry_data()["version"], **extra}

    def test_bin_round_trip_preserves_bytes_order_and_disabled_metadata(self):
        saved = self.save()
        self.project.register({**self.registration(saved), "enabled": False})
        registry = self.project.registry_data()["data"]
        registry["categories"][0]["levels"][0]["future"] = {"value": 42}
        registry["categories"][0]["levels"].append({"id": "other", "path": "res://levels/other.json", "enabled": False})
        self.project.registry.write_bytes(encode(registry))
        raw = self.project.level_path(saved["path"]).read_bytes()
        self.project.trash_level(self.trash_request(saved))
        self.assertFalse(self.project.level_path(saved["path"]).exists())
        self.assertFalse(any(x["id"] == self.data["id"] for x in self.project.list_levels()))
        self.assertEqual([l["id"] for l in self.project.registry_data()["data"]["categories"][0]["levels"]], ["other"])
        item = self.project.list_bin()[0]
        self.assertEqual(item["category"], "a")
        self.assertFalse(item["conflict"])
        self.assertTrue(self.project.bin.is_relative_to(self.root / "tools/level_editor"))
        self.assertRaises(Problem, self.save)
        restored = self.project.restore_level(self.bin_request(item, category="a"))
        self.assertEqual(restored["path"], saved["path"])
        self.assertEqual(self.project.level_path(saved["path"]).read_bytes(), raw)
        self.assertEqual(self.project.registry_data()["data"], registry)
        self.assertEqual(self.project.list_bin(), [])

    def test_bin_unregistered_restore_to_another_category(self):
        saved = self.save()
        self.project.trash_level(self.trash_request(saved, source=None))
        item = self.project.list_bin()[0]
        self.assertIsNone(item["category"])
        self.project.restore_level(self.bin_request(item, category="b"))
        self.assertEqual(self.project.registry_data()["data"]["categories"][1]["levels"][0]["id"], self.data["id"])

    def test_bin_restore_to_unregistered(self):
        saved = self.save()
        self.project.register(self.registration(saved))
        self.project.trash_level(self.trash_request(saved))
        self.project.restore_level(self.bin_request(self.project.list_bin()[0], category=None))
        self.assertEqual(self.project.registry_data()["data"]["categories"][0]["levels"], [])
        self.assertEqual(self.project.read(saved["path"])["data"], self.data)

    def test_bin_rejects_stale_source_and_registry_versions(self):
        saved = self.save()
        self.project.register(self.registration(saved))
        req = self.trash_request(saved)
        for mutation in ({"version": "stale"}, {"registry_version": "stale"}, {"source_category": "b"}):
            with self.assertRaises(Problem):
                self.project.trash_level({**req, **mutation})
        self.assertEqual(self.project.list_bin(), [])
        self.assertTrue(self.project.level_path(saved["path"]).exists())

    def test_bin_validator_failure_rolls_back_archive_and_registry(self):
        saved = self.save()
        self.project.register(self.registration(saved))
        before = self.project.registry_data()
        self.project.validator = lambda kind, data: ["Rejected"] if kind == "registry" else []
        with self.assertRaises(Problem):
            self.project.trash_level(self.trash_request(saved))
        self.assertEqual(self.project.registry_data(), before)
        self.assertEqual(self.project.list_bin(), [])
        self.assertTrue(self.project.level_path(saved["path"]).is_file())

    def test_bin_restore_validation_failure_retains_archive(self):
        saved = self.save()
        self.project.register(self.registration(saved))
        self.project.trash_level(self.trash_request(saved))
        item = self.project.list_bin()[0]
        self.project.validator = lambda kind, data: ["Rejected"] if kind == "registry" else []
        with self.assertRaises(Problem):
            self.project.restore_level(self.bin_request(item))
        self.assertEqual(self.project.list_bin(), [item])
        self.assertFalse(self.project.level_path(saved["path"]).exists())
        self.assertEqual(self.project.registry_data()["data"]["categories"][0]["levels"], [])

    def test_bin_conflict_prevents_overwrite_or_purge(self):
        saved = self.save()
        self.project.register(self.registration(saved))
        self.project.trash_level(self.trash_request(saved))
        item = self.project.list_bin()[0]
        self.project.level_path(saved["path"]).write_bytes(encode({**self.data, "name": "External copy"}))
        self.assertTrue(self.project.list_bin()[0]["conflict"])
        with self.assertRaises(Problem):
            self.project.restore_level(self.bin_request(item))
        with self.assertRaises(Problem):
            self.project.delete_bin_level(self.bin_request(item, confirm_id=item["id"]))
        self.assertEqual(self.project.read(saved["path"])["data"]["name"], "External copy")

    def test_bin_permanent_delete_confirmation_and_retired_id(self):
        saved = self.save()
        self.project.trash_level(self.trash_request(saved, source=None))
        item = self.project.list_bin()[0]
        with self.assertRaises(Problem):
            self.project.delete_bin_level(self.bin_request(item, confirm_id="wrong"))
        with self.assertRaises(Problem):
            self.project.delete_bin_level({**self.bin_request(item, confirm_id=item["id"]), "version": "old"})
        self.project.delete_bin_level(self.bin_request(item, confirm_id=item["id"]))
        self.assertEqual(self.project.list_bin(), [])
        self.assertFalse(self.project.bin_path(item["id"]).exists())
        self.assertIn(item["id"], self.project.retired_ids())
        self.assertRaises(Problem, self.save)
        self.assertTrue((self.root / "assets/objects/test.png").exists())

    def test_bin_persists_across_server_restart(self):
        saved = self.save()
        self.project.trash_level(self.trash_request(saved, source=None))
        reopened = Project(self.root, validator=self.project.validator)
        self.assertEqual(reopened.list_bin(), self.project.list_bin())
        self.assertEqual(reopened.bootstrap()["levels"], [])
        self.assertEqual(len(reopened.bootstrap()["bin"]), 1)


class RealGodotTests(unittest.TestCase):
    @unittest.skipUnless(shutil.which("godot") or shutil.which("godot4") or Path("/Applications/Godot.app/Contents/MacOS/Godot").is_file(), "Godot not installed")
    def test_actual_validator(self):
        project = Project(ROOT)
        for entry in project.list_levels():
            with self.subTest(level=entry["id"]):
                data = project.read(entry["path"])["data"]
                self.assertTrue(project.verify_level(data)["ok"])
        self.assertEqual(project.godot_validate("registry", project.registry_data()["data"]), [])
        data = project.read("res://levels/level_001.json")["data"]
        data["targets"][0]["hitbox"]["radius"] = -1
        self.assertTrue(project.godot_validate("level", data))

    @unittest.skipUnless(shutil.which("godot") or shutil.which("godot4") or Path("/Applications/Godot.app/Contents/MacOS/Godot").is_file(), "Godot not installed")
    def test_real_difficulty_profiles_and_overrides(self):
        project = Project(ROOT)
        profiles = project.bootstrap()["difficulty_profiles"]
        self.assertEqual(set(profiles), {"relaxed", "explorer", "expert"})
        self.assertEqual(profiles["relaxed"]["hints"], 5)
        self.assertEqual(profiles["expert"]["touch_padding"], 16)
        data = project.read("res://levels/level_001.json")["data"]
        data.update(difficulty="expert", hint_limit=4, touch_target=80, touch_padding=16.5)
        result = project.verify_level(data)
        self.assertTrue(result["ok"])
        self.assertTrue(any("20–30" in message for message in result["warnings"]))
        data["touch_target"] = 99
        self.assertTrue(any("touch_target" in error for error in project.godot_validate("level", data)))


if __name__ == "__main__":
    unittest.main(verbosity=2)
