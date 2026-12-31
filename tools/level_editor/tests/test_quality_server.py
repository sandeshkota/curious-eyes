import json
import sys
import tempfile
import unittest
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from server import Project, Problem, encode

class QualityServerTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        (self.root / "project.godot").touch()
        (self.root / "levels").mkdir()
        for folder in ("assets/backgrounds", "assets/objects"):
            (self.root / folder).mkdir(parents=True)
            (self.root / folder / "test.png").write_bytes(b"fixture")
        self.data = {"schema_version":1,"id":"one","name":"One","difficulty":"beginner","level_number":1,
                     "scene_size":{"width":100,"height":100},"background":"res://assets/backgrounds/test.png",
                     "targets":[{"id":"x","name":"X","position":{"x":.5,"y":.5},"color":"#aaaaaa","hitbox":{"type":"circle","radius":5}}],
                     "randomization":{"enabled":True}}
        self.registry = {"schema_version":1,"categories":[{"id":"a","name":"A","levels":[{"id":"one","path":"res://levels/one.json","enabled":True}]}]}
        self.write("level_registry.json",self.registry)
        self.write("one.json",self.data)
        self.calls = []
        def validator(mode, payload):
            self.calls.append((mode,payload))
            if mode=="stress":
                return {"trials":payload["trials"],"valid":payload["trials"]}
            if mode=="bulk":
                return {"registry_errors":[],"items":[{"index":item["index"],"errors":[] if item["expected_id"] in ("",item["data"]["id"]) else ["wrong ID"],"warnings":[]} for item in payload["items"]]}
            return []
        self.project=Project(self.root,validator=validator)
    def write(self,path,data):
        (self.root/"levels"/path).write_bytes(encode(data))
    def test_stress_uses_candidate_without_writes(self):
        before=(self.root/"levels/one.json").read_bytes()
        result=self.project.stress({"data":self.data,"trials":12,"seed":73})
        self.assertEqual(result["valid"],12)
        self.assertEqual(self.calls[0][0],"stress")
        self.assertEqual((self.root/"levels/one.json").read_bytes(),before)
    def test_stress_limits_and_asset_containment(self):
        for trials in [0,201,True,1.5]:
            with self.assertRaises(Problem): self.project.stress({"data":self.data,"trials":trials,"seed":1})
        for seed in [-1,True,1.2,2147483648]:
            with self.assertRaises(Problem): self.project.stress({"data":self.data,"trials":1,"seed":seed})
        self.data["background"]="res://project.godot"
        with self.assertRaises(Problem): self.project.stress({"data":self.data,"trials":1,"seed":1})
        self.assertEqual(self.calls,[])
    def test_bulk_missing_disabled_draft_and_parse_failures(self):
        self.registry["categories"][0]["levels"].append({"id":"missing","path":"res://levels/missing.json","enabled":False})
        self.write("level_registry.json",self.registry)
        draft={**self.data,"id":"draft","name":"Draft"}
        self.write("draft.json",draft)
        (self.root/"levels/broken.json").write_text("{")
        before={f.name:f.read_bytes() for f in (self.root/"levels").glob("*.json")}
        r=self.project.bulk_validate({"include_drafts":True})
        self.assertEqual(len(r["rows"]),4);self.assertEqual(r["failed"],2);self.assertEqual(r["warned"],2)
        self.assertEqual(next(x for x in r["rows"] if x["id"]=="missing")["status"],"Disabled")
        self.assertEqual({f.name:f.read_bytes() for f in (self.root/"levels").glob("*.json")},before)
        self.assertEqual(len(self.project.bulk_validate({"include_drafts":False})["rows"]),2)
    def test_bulk_reject_incomplete_solver_reply(self):
        self.project.validator=lambda m,d:{"registry_errors":[],"items":[]}
        with self.assertRaises(Problem): self.project.bulk_validate({})
    def test_expected_registry_id_checked(self):
        self.registry["categories"][0]["levels"][0]["id"]="not_one"
        self.write("level_registry.json",self.registry)
        r=self.project.bulk_validate({})
        self.assertEqual(r["failed"],1)
        self.assertEqual(r["rows"][0]["errors"],["wrong ID"])
