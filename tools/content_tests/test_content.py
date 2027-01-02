import copy,json,sys,tempfile,unittest,zipfile,io,shutil
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import content_publish as cp
import asset_pipeline as ap
from PIL import Image

class ContentTests(unittest.TestCase):
    def setUp(self):
        self.temp=tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root=Path(self.temp.name)/"game"
        self.root.mkdir()
        (self.root/"levels").mkdir()
        (self.root/"assets/backgrounds").mkdir(parents=True)
        (self.root/"assets/objects").mkdir(parents=True)
        for name,color in (("backgrounds/a.png","green"),("backgrounds/b.png","blue"),("objects/shared.png","red"),("objects/exclusive.png","yellow")):
            Image.new("RGB",(32,32),color).save(self.root/"assets"/name)
        self.level={"schema_version":1,"id":"remote_1","name":"Remote","level_number":1,"difficulty":"beginner","scene_size":{"width":32,"height":32},"background":"res://assets/backgrounds/b.png","targets":[{"id":"a","sprite":{"path":"res://assets/objects/shared.png"}}],"decorations":[{"id":"dec","sprite":{"path":"res://assets/objects/exclusive.png"}}]}
        bundled=copy.deepcopy(self.level)
        bundled.update(id="local_1",background="res://assets/backgrounds/a.png",decorations=[])
        self.registry={"schema_version":1,"categories":[{"id":"local","name":"Local","levels":[{"id":"local_1","path":"res://levels/local.json"}]},{"id":"remote","name":"Remote","distribution":"downloadable","levels":[{"id":"remote_1","path":"res://levels/remote.json"}]}]}
        for name,data in (("local",bundled),("remote",self.level),("level_registry",self.registry)):
            (self.root/f"levels/{name}.json").write_bytes(cp.encode(data))
        self.output=Path(self.temp.name)/"content"
    def publish(self):
        return cp.publish(self.root,self.output,validator=lambda _:None)
    def test_deterministic_data_only_archive(self):
        a=cp.package(self.root,self.level,"remote_1")
        b=cp.package(self.root,self.level,"remote_1")
        self.assertEqual(a,b)
        with zipfile.ZipFile(io.BytesIO(a)) as z:
            self.assertIsNone(z.testzip())
            self.assertTrue(all(x.compress_type==zipfile.ZIP_STORED for x in z.infolist()))
            self.assertEqual(len(z.namelist()),4)
            d=json.loads(z.read("level.json"))
            self.assertIn(d["background"],z.namelist())
            self.assertIn(d["decorations"][0]["sprite"]["path"],z.namelist())
    def test_catalog_matches_package(self):
        result=self.publish()
        self.assertEqual(result["levels"],1)
        catalog=cp.read(self.output/"catalog.json")
        world=catalog["categories"][0]
        self.assertEqual(world["id"],"remote")
        level=world["levels"][0]
        file=self.output/f"worlds/remote/levels/remote_1_{level['sha256']}.zip"
        self.assertEqual(cp.digest(file.read_bytes()),level["sha256"])
        self.assertEqual(file.stat().st_size, level["bytes"])
        self.assertTrue(level["thumbnail"])
        self.assertEqual(self.publish()["reused"],1)
    def test_revision_changes_preserve_old_archive(self):
        self.publish()
        old=list(self.output.rglob("*.zip"))
        self.level["name"]="Updated"
        (self.root/"levels/remote.json").write_bytes(cp.encode(self.level))
        self.publish()
        self.assertEqual(len(list(self.output.rglob("*.zip"))),2)
        self.assertTrue(old[0].exists())
    def test_invalid_paths_and_size(self):
        self.level["background"]="res://assets/../levels/local.json"
        with self.assertRaises(ValueError): cp.package(self.root,self.level,"remote_1")
        self.level["background"]="res://assets/backgrounds/b.png"
        with self.assertRaises(ValueError): cp.package(self.root,self.level,"remote_1",30)
    def test_empty_bootstrap_catalog(self):
        self.registry["categories"][1]["distribution"] = "bundled"
        (self.root/"levels/level_registry.json").write_bytes(cp.encode(self.registry))
        self.assertEqual(self.publish()["levels"],0)
        self.assertTrue((self.output/".nojekyll").exists())
        self.assertEqual(cp.read(self.output/"catalog.json")["categories"],[])
    def test_no_content_repo_in_game(self):
        with self.assertRaises(ValueError): cp.publish(self.root,self.root,validator=lambda _:None)
    def test_android_prune_keeps_shared(self):
        stage=Path(self.temp.name)/"stage"
        shutil.copytree(self.root,stage)
        removed=cp.strip_downloadable(stage)
        self.assertEqual(removed,2)
        self.assertTrue((stage/"assets/objects/shared.png").exists())
        self.assertFalse((stage/"assets/backgrounds/b.png").exists())
        self.assertFalse((stage/"levels/remote.json").exists())
        self.assertTrue((self.root/"levels/remote.json").exists())
        self.assertEqual(len(cp.read(stage/"levels/level_registry.json")["categories"]),1)
    def test_starter_required(self):
        self.registry["categories"][0]["distribution"]="downloadable"
        (self.root/"levels/level_registry.json").write_bytes(cp.encode(self.registry))
        with self.assertRaises(ValueError): cp.strip_downloadable(self.root)
        self.assertTrue((self.root/"levels/remote.json").exists())
    def test_failed_package_leaves_old_catalog(self):
        self.publish()
        old=(self.output/"catalog.json").read_bytes()
        (self.root/"levels/remote.json").unlink()
        with self.assertRaises(ValueError): self.publish()
        self.assertEqual(old,(self.output/"catalog.json").read_bytes())
if __name__=="__main__": unittest.main()
