import json
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch
import os

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from server import Project, Problem, encode

class GeneratedBatchTests(unittest.TestCase):
    def setUp(self):
        t = tempfile.TemporaryDirectory()
        self.addCleanup(t.cleanup)
        self.root = Path(t.name)
        (self.root/"project.godot").touch()
        (self.root/"levels").mkdir()
        for f in ("assets/backgrounds/room.png","assets/objects/apple.png"):
            p = self.root/f
            p.parent.mkdir(parents=True,exist_ok=True)
            p.write_bytes(b"fixture")
        self.registry = {"schema_version":1,"categories":[{"id":"a","name":"A","levels":[]},{"id":"b","name":"B","levels":[]}]}
        (self.root/"levels/level_registry.json").write_bytes(encode(self.registry))
        self.calls=[]
        self.reject=set()
        def validator(mode,payload):
            self.calls.append((mode,payload))
            if mode=="bulk":
                return {"registry_errors":[],"items":[{"index":i["index"],"errors":["bad candidate"] if i["data"]["id"] in self.reject else [],"warnings":[]} for i in payload["items"]]}
            return []
        self.p=Project(self.root,validator=validator)
        self.p._profile_cache=None
        self.p.difficulty_profiles=lambda:{}
    def level(self,ident):
        return {"schema_version":1,"id":ident,"level_number":1,"name":ident,"difficulty":"easy","scene_size":{"width":1080,"height":1400},"background":"res://assets/backgrounds/room.png","targets":[{"id":"apple","name":"Apple","position":{"x":.5,"y":.5},"sprite":{"path":"res://assets/objects/apple.png","width":150,"height":150},"hitbox":{"type":"circle","radius":50},"color":"#aaaaaa"}]}
    def request(self,*ids,category=None):
        return {"levels":[self.level(i) for i in ids],"registry_version":self.p.registry_data()["version"],"category":category}
    def files(self):
        return {p.name:p.read_bytes() for p in (self.root/"levels").glob("*.json")}
    def test_previews_read_only_and_report_per_candidate_errors(self):
        self.reject={"bad"}
        before=self.files()
        report=self.p.generated_batch_report(self.request("good","bad"))
        self.assertEqual((report["valid"],report["failed"]),(1,1))
        self.assertEqual(report["rows"][1]["errors"],["bad candidate"])
        self.assertTrue(self.calls[0][1]["strict_generation"])
        self.assertEqual(self.files(),before)
    def test_save_drafts_no_registry_write(self):
        before=self.p.registry.read_bytes()
        req=self.request("one","two")
        response=self.p.save_generated_batch(req)
        self.assertEqual(len(response["levels"]),2)
        self.assertEqual(self.p.registry.read_bytes(),before)
        self.assertEqual(self.p.read("res://levels/one.json")["data"],req["levels"][0])
        self.assertEqual(self.p.read("res://levels/two.json")["data"],req["levels"][1])
        self.assertEqual(len(self.calls),1)
    def test_register_disabled_only_and_preserves_existing_entries(self):
        self.p.save_generated_batch(self.request("existing",category="a"))
        old=self.p.registry_data()["data"]
        response=self.p.save_generated_batch(self.request("one","two",category="b"))
        r=response["registry"]["data"]
        self.assertEqual(r["categories"][0],old["categories"][0])
        self.assertEqual(r["categories"][1]["levels"],[{"id":x,"path":f"res://levels/{x}.json","enabled":False} for x in ("one","two")])
        self.assertTrue(list(self.p.backups.rglob("*.bak")))
    def test_invalid_candidate_blocks_entire_batch_even_with_valid_rows(self):
        self.reject={"bad"}
        before=self.files()
        with self.assertRaises(Problem):self.p.save_generated_batch(self.request("good","bad",category="a"))
        self.assertEqual(self.files(),before)
    def test_duplicate_and_existing_ids_rejected_no_overwrite(self):
        self.p.save_generated_batch(self.request("one"))
        before=self.files()
        for ids in [("two","one"),("three","three")]:
            with self.assertRaises(Problem):self.p.save_generated_batch(self.request(*ids))
        self.assertEqual(self.files(),before)
    def test_file_path_existing_even_if_unparseable_rejected(self):
        (self.root/"levels/blocked.json").write_bytes(b"not json")
        before=self.files()
        with self.assertRaises(Problem):self.p.save_generated_batch(self.request("blocked","good"))
        self.assertEqual(self.files(),before)
    def test_dangling_symlink_cannot_redirect_new_draft(self):
        link=self.root/"levels/link.json"
        link.symlink_to(self.root/"levels/target.json")
        with self.assertRaises(Problem):self.p.save_generated_batch(self.request("link"))
        self.assertFalse((self.root/"levels/target.json").exists())
        self.assertTrue(link.is_symlink())
    def test_registry_only_and_retired_and_bin_ids_reserved(self):
        self.registry["categories"][0]["levels"].append({"id":"reserved","path":"res://levels/reserved.json","enabled":False})
        self.p.registry.write_bytes(encode(self.registry))
        self.p.retired.parent.mkdir(parents=True,exist_ok=True)
        self.p.retired.write_bytes(encode(["retired"]))
        self.p.save_generated_batch(self.request("binned",category="a"))
        snapshot=self.p.read("res://levels/binned.json")
        self.p.trash_level({"path":snapshot["path"],"version":snapshot["version"],"registry_version":self.p.registry_data()["version"],"source_category":"a"})
        before=self.files()
        for ident in ["reserved","retired","binned"]:
            with self.assertRaises(Problem):self.p.save_generated_batch(self.request(ident))
        self.assertEqual(self.files(),before)
    def test_stale_registry_and_missing_category_rejected(self):
        req=self.request("new",category="a")
        self.registry["categories"][0]["name"]="Renamed"
        self.p.registry.write_bytes(encode(self.registry))
        before=self.files()
        with self.assertRaises(Problem):self.p.save_generated_batch(req)
        with self.assertRaises(Problem):self.p.save_generated_batch(self.request("new",category="nope"))
        self.assertEqual(before,self.files())
    def test_invalid_asset_rejected_and_invalid_batch_limit(self):
        req=self.request("one","two")
        req["levels"][1]["background"]="res://project.godot"
        self.assertEqual(self.p.generated_batch_report(req)["failed"],1)
        before=self.files()
        self.p.config["generator"]={"batchLimit":1}
        with self.assertRaises(Problem):self.p.save_generated_batch(req)
        self.assertEqual(before,self.files())
    def test_exclusive_create_rolls_back_first_if_second_fails(self):
        before=self.files()
        orig=os.link
        def fail_second(src,dst):
            if Path(dst).name=="two.json":raise FileExistsError("simulated collision")
            return orig(src,dst)
        with patch("server.os.link",side_effect=fail_second):
            with self.assertRaises(FileExistsError):self.p.save_generated_batch(self.request("one","two",category="a"))
        self.assertEqual(self.files(),before)
    def test_external_file_at_exact_path_not_overwritten_or_removed(self):
        before=self.files()
        orig=os.link
        def race(src,dst):
            if Path(dst).name=="two.json":
                Path(dst).write_text("external content")
            return orig(src,dst)
        with patch("server.os.link",side_effect=race):
            with self.assertRaises(FileExistsError):self.p.save_generated_batch(self.request("one","two"))
        self.assertEqual((self.root/"levels/two.json").read_text(),"external content")
        self.assertFalse((self.root/"levels/one.json").exists())
        self.assertEqual(self.p.registry.read_bytes(),before["level_registry.json"])
    def test_registry_write_failure_rolls_back_generated_files(self):
        before=self.files()
        with patch("server.atomic_write",side_effect=OSError("simulated write failure")):
            with self.assertRaises(OSError):self.p.save_generated_batch(self.request("one","two",category="a"))
        self.assertEqual(self.files(),before)
    def test_incomplete_engine_reply_is_not_treated_as_pass(self):
        self.p.validator=lambda m,d:{"registry_errors":[],"items":[]}
        before=self.files()
        with self.assertRaises(Problem):self.p.save_generated_batch(self.request("one"))
        self.assertEqual(before,self.files())
