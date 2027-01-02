"""Public ID registration, migration, publishing, staged export invariants."""
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import world_ids as wi
import content_publish as cp
import asset_pipeline as ap
from level_editor.server import Project, Problem
from PIL import Image


class WorldIDs(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name) / "game"
        (self.root / "levels").mkdir(parents=True)
        (self.root / "assets/backgrounds").mkdir(parents=True)
        for name in ("local", "remote"):
            Image.new("RGB", (32, 32), "green").save(self.root / f"assets/backgrounds/{name}.png")
        self.path = self.root / "levels/level_registry.json"
        self.registry = {"schema_version": 1, "categories": [
            {"id": "everyday_world", "name": "Everyday", "levels": [
                {"id": "local_1", "path": "res://levels/local.json"}]},
            {"id": "remote_world", "name": "Remote", "distribution": "downloadable", "levels": [
                {"id": "remote_1", "path": "res://levels/remote.json"}]},
        ]}
        self.path.write_bytes(cp.encode(self.registry))
        for name in ("local", "remote"):
            (self.root / f"levels/{name}.json").write_bytes(cp.encode({
                "schema_version": 1, "id": f"{name}_1", "name": name,
                "level_number": 1, "difficulty": "beginner",
                "scene_size": {"width": 32, "height": 32},
                "background": f"res://assets/backgrounds/{name}.png", "targets": []}))
        (self.root / "project.godot").write_text('[application]\nconfig/name="Fixture"\n')
        (self.root / "export_presets.cfg").write_text('[preset.0]\nname="Web"\nplatform="Web"\nexport_filter="all_resources"\n[preset.0.options]\n')

    def test_deterministic_and_reorder_stable(self):
        cats = self.registry["categories"]
        self.assertEqual(wi.candidate("everyday_world"), "FJUZHK")
        self.assertEqual(wi.assignments(cats), wi.assignments(list(reversed(cats))))
        self.assertEqual(wi.normalize(" fjuz-hk "), "FJUZHK")
        self.assertTrue(wi.valid("FJUZHK"))
        self.assertFalse(wi.valid("0I1OAB"))

    def test_reservations_and_collisions(self):
        alias = wi.candidate("remote_world")
        rows = [{"id": "remote_world"}, {"id": "existing", "share_id": alias}]
        self.assertEqual(wi.assignments(rows)["remote_world"], wi.candidate("remote_world", 1))
        self.assertNotEqual(wi.assignments([rows[0]], [alias])["remote_world"], alias)
        with self.assertRaises(ValueError):
            wi.assignments([{"id": "a", "share_id": alias}], [alias])
        with self.assertRaises(ValueError):
            wi.assignments([{"id": "a"}, {"id": "a"}])
        with self.assertRaises(ValueError):
            wi.assignments([{"id": "a", "share_id": "invalid"}])

    def test_migration_changes_only_aliases_and_is_idempotent(self):
        original = self.path.read_bytes()
        self.assertEqual(wi.migrate(self.root), 2)
        migrated = cp.read(self.path)
        for cat in migrated["categories"]:
            self.assertTrue(wi.valid(cat.pop("share_id")))
        self.assertEqual(migrated, self.registry)
        self.assertEqual(list(self.root.glob(".godot/level_editor/backups/*.json"))[0].read_bytes(), original)
        after = self.path.read_bytes()
        self.assertEqual(wi.migrate(self.root), 0)
        self.assertEqual(after, self.path.read_bytes())

    def test_published_alias_matches_stage_and_source_unchanged(self):
        original = self.path.read_bytes()
        out = Path(self.tmp.name) / "published"
        cp.publish(self.root, out, validator=lambda _: None)
        cat = cp.read(out / "catalog.json")["categories"][0]
        self.assertEqual(cat["share_id"], wi.candidate("remote_world"))
        self.assertEqual(cp.read(out / "worlds/remote_world/manifest.json")["share_id"], cat["share_id"])
        for target in ("web", "android"):
            staged = Path(self.tmp.name) / target
            ap.stage_export(self.root, staged, downloadable=True)
            self.assertFalse((staged / "levels/remote.json").exists())
            self.assertFalse((staged / "assets/backgrounds/remote.png").exists())
            self.assertTrue((staged / "assets/backgrounds/local.png").exists())
            self.assertEqual(cp.read(staged / "levels/level_registry.json")["categories"][0]["share_id"], "FJUZHK")
        self.assertEqual(self.path.read_bytes(), original)
        self.assertTrue((self.root / "levels/remote.json").exists())

    def test_editor_assign_new_and_retire_alias(self):
        p = Project(self.root, validator=lambda *_: [])
        token = lambda: p.registry_data()["version"]
        with self.assertRaises(Problem):
            p.assign_world_ids({"registry_version": "stale"})
        migrated = p.assign_world_ids({"registry_version": token()})
        self.assertEqual(migrated["data"]["categories"][0]["share_id"], "FJUZHK")
        row = {"id": "new", "name": "New", "enabled": True}
        created = p.create_category({**row, "registry_version": token()})
        alias = created["data"]["categories"][-1]["share_id"]
        renamed = p.update_category({**row, "name": "Renamed", "registry_version": token()})
        self.assertEqual(renamed["data"]["categories"][-1]["share_id"], alias)
        deleted = p.delete_category({"id": "new", "confirm_id": "new", "registry_version": token()})
        self.assertIn(alias, deleted["data"]["retired_world_share_ids"])
        recreated = p.create_category({**row, "registry_version": token()})
        self.assertNotEqual(recreated["data"]["categories"][-1]["share_id"], alias)


if __name__ == "__main__":
    unittest.main()
