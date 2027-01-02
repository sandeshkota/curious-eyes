"""Step 91 integration: real disposable Git repositories, no GitHub credentials/network."""
import copy
import os
from unittest.mock import patch
import json
import shutil
import subprocess
import sys
import tempfile
import threading
import unittest
from pathlib import Path
from urllib.request import Request, urlopen
from urllib.error import HTTPError
from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from server import Project, Handler, ThreadingHTTPServer
from publishing import Dashboard, PublishError, changes, catalog_files, EMPTY, managed_path
import content_publish as cp

def git(repo, *args):
    return subprocess.check_output(["git", "-C", str(repo), *args], stderr=subprocess.DEVNULL).decode().strip()

class DashboardTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        base = Path(self.temp.name)
        self.root = base / "game"
        self.root.mkdir()
        (self.root / "project.godot").touch()
        (self.root / "levels").mkdir()
        for name,color in (("backgrounds/room.png","green"),("objects/apple.png","red")):
            p = self.root / "assets" / name
            p.parent.mkdir(parents=True, exist_ok=True)
            Image.new("RGBA",(32,32),color).save(p)
        self.level = {"schema_version":1,"id":"remote_1","name":"Remote","level_number":1,"difficulty":"beginner","scene_size":{"width":32,"height":32},"background":"res://assets/backgrounds/room.png","targets":[{"id":"a","sprite":{"path":"res://assets/objects/apple.png"}}]}
        self.registry = {"schema_version":1,"categories":[
            {"id":"bundled","name":"Starter","levels":[{"id":"local_1","path":"res://levels/local.json"}]},
            {"id":"remote","name":"Remote","distribution":"downloadable","levels":[{"id":"remote_1","path":"res://levels/remote.json"}]}
        ]}
        for name,data in (("local",{**self.level,"id":"local_1"}),("remote",self.level),("level_registry",self.registry)):
            (self.root / f"levels/{name}.json").write_bytes(cp.encode(data))
        self.proj = Project(self.root, validator=lambda kind,data: [])
        self.proj.level_warnings = lambda _: ["Example authoring warning"]
        self.origin = base / "origin.git"
        git(base, "init", "--bare", "--initial-branch=main", str(self.origin))
        self.repo = base / "content"
        git(base, "clone", str(self.origin), str(self.repo))
        git(self.repo, "config", "user.name", "Fixture")
        git(self.repo, "config", "user.email", "fixture@example.invalid")
        (self.repo / "catalog.json").write_bytes(cp.encode(EMPTY))
        (self.repo / ".nojekyll").touch()
        git(self.repo, "add", ".")
        git(self.repo, "commit", "-m", "Initial catalog")
        git(self.repo, "push", "-u", "origin", "main")
        self.initial = git(self.repo, "rev-parse", "HEAD")
        self.dash = Dashboard(self.proj, allowed_remotes={str(self.origin)})
        self.dash.connect({"path":str(self.repo),"branch":"main"})
    def review(self):
        return self.dash.build({"registry_version": self.proj.registry_data()["version"]})["review"]
    def release(self, review=None):
        review = review or self.review()
        return self.dash.publish({"confirm_token":review["token"]})
    def catalog(self):
        return cp.read(self.repo / "catalog.json")
    def save_level(self):
        (self.root / "levels/remote.json").write_bytes(cp.encode(self.level))
    def save_registry(self):
        (self.root / "levels/level_registry.json").write_bytes(cp.encode(self.registry))

    def test_review_does_not_write_checkout_or_remote(self):
        draft = self.review()
        self.assertEqual(draft["diff"]["new_packages"],1)
        self.assertEqual(draft["diff"]["worlds"][0]["status"],"New")
        self.assertEqual(draft["warnings"],["remote_1: Example authoring warning"])
        self.assertEqual(self.catalog(),EMPTY)
        self.assertEqual(git(self.repo,"status","--porcelain"),"")
        self.assertEqual(git(self.origin,"rev-parse","main"),self.initial)
        self.assertEqual(self.dash.status()["review"]["token"],draft["token"])
    def test_confirm_publish_and_unchanged_review(self):
        result = self.release()
        self.assertIn("receipt",result)
        self.assertEqual(git(self.repo,"rev-parse","HEAD"),git(self.origin,"rev-parse","main"))
        self.assertEqual(len(self.catalog()["categories"]),1)
        self.assertEqual(len(list(self.repo.rglob("*.zip"))),1)
        self.assertFalse(self.dash.pending_file.exists())
        self.assertFalse(self.review()["diff"]["changed"])
        self.assertEqual(self.dash.status()["history"][0]["commit"],result["receipt"]["commit"])
    def test_update_unpublish_rollback_keeps_archives_and_source(self):
        self.release()
        one = git(self.repo,"rev-parse","HEAD")
        first = self.catalog()
        self.level["name"]="Updated"
        self.save_level()
        updated=self.review()
        self.assertEqual(updated["diff"]["worlds"][0]["updated"],1)
        self.release(updated)
        self.assertEqual(len(list(self.repo.rglob("*.zip"))),2)
        self.registry["categories"][1]["enabled"]=False
        self.save_registry()
        remove=self.review()
        self.assertEqual(remove["diff"]["worlds"][0]["status"],"Unpublish")
        self.release(remove)
        self.assertEqual(self.catalog(),EMPTY)
        self.assertEqual(len(list(self.repo.rglob("*.zip"))),2)
        self.assertFalse((self.repo/"worlds/remote/manifest.json").exists())
        rollback=self.dash.build({},rollback=one)["review"]
        self.assertEqual(rollback["rollback"],one)
        self.release(rollback)
        self.assertEqual(self.catalog(),first)
        self.assertEqual(self.proj.registry_data()["data"],self.registry)
        self.assertEqual(cp.read(self.root/"levels/remote.json"),self.level)
        self.assertEqual(len(list(self.repo.rglob("*.zip"))),2)
    def test_stale_review_and_wrong_token(self):
        review=self.review()
        with self.assertRaises(PublishError):self.dash.publish({"confirm_token":"wrong"})
        self.level["name"]="Edited since review"
        self.save_level()
        self.assertTrue(self.dash.status()["review_stale"])
        with self.assertRaises(PublishError):self.release(review)
        self.assertEqual(self.catalog(),EMPTY)
    def test_art_change_invalidates_review(self):
        review=self.review()
        Image.new("RGB",(32,32),"blue").save(self.root/"assets/objects/apple.png")
        with self.assertRaises(PublishError):self.release(review)
        self.assertEqual(git(self.repo,"rev-parse","HEAD"),self.initial)
    def test_dirty_checkout_rejected(self):
        review=self.review()
        (self.repo/"notes.txt").write_text("Do not erase")
        with self.assertRaises(PublishError):self.release(review)
        self.assertEqual((self.repo/"notes.txt").read_text(),"Do not erase")
    def test_draft_package_corruption_rejected(self):
        review=self.review()
        _, folder=self.dash.draft()
        next(folder.rglob("*.zip")).write_bytes(b"corrupt")
        with self.assertRaises(PublishError):self.release(review)
        self.assertEqual(self.catalog(),EMPTY)
    def test_failed_build_preserves_previous_review(self):
        old=self.review()
        (self.root/"assets/objects/apple.png").unlink()
        with self.assertRaises(ValueError):self.review()
        self.assertEqual(self.dash.draft()[0]["token"],old["token"])
    def test_requires_bundled_starter(self):
        self.registry["categories"][0]["enabled"]=False
        self.save_registry()
        with self.assertRaises(PublishError):self.review()
    def test_reject_game_and_wrong_origin_and_branch(self):
        for path,branch in ((self.root,"main"),(self.repo,"not-main")):
            with self.assertRaises(PublishError):self.dash.connect({"path":str(path),"branch":branch})
        with self.assertRaises(PublishError):Dashboard(self.proj).connect({"path":str(self.repo),"branch":"main"})
    def test_remote_advanced_blocks_publish(self):
        review=self.review()
        other=self.repo.parent/"other"
        git(self.repo.parent,"clone",str(self.origin),str(other))
        git(other,"config","user.name","Other")
        git(other,"config","user.email","other@example.invalid")
        (other/"README.md").write_text("remote change")
        git(other,"add",".")
        git(other,"commit","-m","Other commit")
        git(other,"push")
        with self.assertRaises(PublishError):self.release(review)
        self.assertEqual(self.catalog(),EMPTY)
        self.assertEqual(git(self.repo,"rev-parse","HEAD"),self.initial)
    def test_push_failure_can_retry_exact_commit(self):
        review=self.review()
        actual=self.dash.git
        def fail_push(repo,*args,**kw):
            if args[0]=="push":raise PublishError("Simulated network failure")
            return actual(repo,*args,**kw)
        self.dash.git=fail_push
        outcome=self.release(review)
        pending=outcome["pending"]
        self.assertEqual(git(self.origin,"rev-parse","main"),self.initial)
        self.assertEqual(git(self.repo,"rev-parse","HEAD"),pending["commit"])
        self.assertTrue(self.dash.status()["pending"])
        with self.assertRaises(PublishError):self.review()
        with self.assertRaises(PublishError):self.dash.push_pending({"confirm_commit":"wrong"})
        self.dash.git=actual
        result=self.dash.push_pending({"confirm_commit":pending["commit"]})
        self.assertEqual(result["receipt"]["commit"],git(self.origin,"rev-parse","main"))
        self.assertFalse(self.dash.pending_file.exists())
    def test_history_requires_known_commit(self):
        with self.assertRaises(PublishError):self.dash.build({},rollback="0"*40)
    def test_symlink_and_invalid_catalog(self):
        (self.repo/"worlds").symlink_to(self.root,target_is_directory=True)
        with self.assertRaises(PublishError):managed_path(self.repo,"worlds/remote/manifest.json")
        bad=copy.deepcopy(EMPTY)
        bad["categories"]=[{"id":"../escape","name":"Bad","levels":[]}]
        with self.assertRaises(ValueError):catalog_files(bad)
    def test_real_validator_review_and_release(self):
        from run_tests import stage_project, prepare_environment, GODOT
        if not Path(GODOT).is_file():
            self.skipTest("Godot is not installed")
        root = self.repo.parent / "real-project"
        stage_project(root)
        registry = cp.read(root / "levels/level_registry.json")
        registry["categories"][-1]["distribution"] = "downloadable"
        (root / "levels/level_registry.json").write_bytes(cp.encode(registry))
        env = prepare_environment(self.repo.parent / "godot-env")
        result = subprocess.run([GODOT, "--headless", "--path", str(root), "--editor", "--import", "--quit"],
                                env=env, capture_output=True, text=True, timeout=300)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertNotIn("SCRIPT ERROR:", result.stderr)
        with patch.dict(os.environ, env):
            real = Project(root)
            dashboard = Dashboard(real, allowed_remotes={str(self.origin)})
            dashboard.connect({"path":str(self.repo),"branch":"main"})
            review = dashboard.build({"registry_version":real.registry_data()["version"]})["review"]
            self.assertGreater(review["diff"]["levels"],0)
            self.assertIn("receipt",dashboard.publish({"confirm_token":review["token"]}))
        self.assertEqual(self.catalog()["categories"][0]["id"],registry["categories"][-1]["id"])
        self.assertEqual(cp.read(root/"levels/level_registry.json"),registry)

    def test_http_review_publish_and_rollback(self):
        server=ThreadingHTTPServer(("127.0.0.1",0),Handler)
        server.project=self.proj
        thread=threading.Thread(target=server.serve_forever,daemon=True);thread.start()
        self.addCleanup(server.server_close)
        self.addCleanup(server.shutdown)
        base=f"http://127.0.0.1:{server.server_port}"
        def post(operation, payload):
            req=Request(base+"/api/publishing/"+operation,data=json.dumps(payload).encode(),headers={"Content-Type":"application/json"})
            with urlopen(req) as res:return json.load(res)
        with patch("publishing.Dashboard",return_value=self.dash):
            review=post("review",{"registry_version":self.proj.registry_data()["version"]})["review"]
            self.assertIn("receipt",post("publish",{"confirm_token":review["token"]}))
            rollback=post("rollback",{"commit":self.initial})["review"]
            self.assertIn("receipt",post("publish",{"confirm_token":rollback["token"]}))
            self.assertEqual(self.catalog(),EMPTY)
    def test_http_guard_and_static_content(self):
        # No origin access: status validates the actual fixed production origin,
        # which intentionally rejects the temporary test clone.
        server=ThreadingHTTPServer(("127.0.0.1",0),Handler)
        server.project=self.proj
        thread=threading.Thread(target=server.serve_forever,daemon=True);thread.start()
        self.addCleanup(server.server_close)
        self.addCleanup(server.shutdown)
        base=f"http://127.0.0.1:{server.server_port}"
        with urlopen(base+"/api/publishing") as res:
            self.assertTrue(json.load(res)["ok"])
        with urlopen(base+"/publishing_ui.js") as res:
            self.assertIn(b"PublishingUI",res.read())
        req=Request(base+"/api/publishing/publish",data=b'{}',headers={"Content-Type":"application/json","Origin":"https://evil.invalid"})
        with self.assertRaises(HTTPError) as error:urlopen(req)
        self.assertEqual(error.exception.code,403)

if __name__=="__main__":unittest.main()
