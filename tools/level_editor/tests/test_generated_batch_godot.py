"""Exercise Node generation, HTTP preview/approval and the actual Godot validator.
The whole operation uses a fresh frozen-fixture project and private player data.
"""
import json
import os
import shutil
import struct
import subprocess
import sys
import tempfile
import threading
import unittest
from pathlib import Path
from urllib.request import Request, urlopen
from urllib.error import HTTPError
from unittest.mock import patch

TOOLS = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(TOOLS))
sys.path.insert(0, str(TOOLS/"level_editor"))
from run_tests import stage_project, prepare_environment, GODOT
from server import Project, Handler, ThreadingHTTPServer, encode

def png_size(path):
    header = path.read_bytes()[:24]
    if header[:8] != b"\x89PNG\r\n\x1a\n":
        raise ValueError("Expected a fixture PNG")
    return struct.unpack(">II",header[16:24])

@unittest.skipUnless(Path(GODOT).is_file() and shutil.which("node"),"Godot and Node required")
class RealGeneratedBatchTests(unittest.TestCase):
    def test_generate_two_backgrounds_validate_preview_save_and_keep_disabled(self):
        with tempfile.TemporaryDirectory(prefix="ce82-integration-") as d:
            temp=Path(d)
            root=temp/"project"
            stage_project(root)
            # Create another background using dedicated practice fixture art.
            # The real tutorial folder and production library are untouched.
            portrait=root/"assets/tutorial/practice_kitchen.png"
            if not portrait.is_file():
                portrait=root/"assets/backgrounds/garden_001.png"
            shutil.copy2(portrait,root/"assets/backgrounds/ce82_room.png")
            env=prepare_environment(temp)
            imported=subprocess.run([GODOT,"--headless","--path",str(root),"--editor","--import","--quit"],
                                    env=env,capture_output=True,text=True,timeout=300)
            self.assertEqual(imported.returncode,0,imported.stderr)
            self.assertNotIn("SCRIPT ERROR:",imported.stderr)
            with patch.dict(os.environ,env):
                project=Project(root)
                boot=project.bootstrap()
                backgrounds=[]
                for path in boot["assets"]["background"]:
                    if path.endswith(("garden_001.png","ce82_room.png")):
                        w,h=png_size(root/path[6:]);backgrounds.append({"path":path,"width":w,"height":h})
                self.assertEqual(len(backgrounds),2)
                objects=[]
                for path in boot["assets"]["object"]:
                    if path.endswith(".png"):
                        w,h=png_size(root/path[6:]);objects.append({"path":path,"width":w,"height":h})
                self.assertGreaterEqual(len(objects),4)
                # No foreground occlusion in this fixture: use the real image
                # dimensions and rectangular conservative bounds for generation.
                # Godot still loads the actual image resources when validating.
                script=r"""
const fs=require("fs"),M=require("./level_generator.js"),T=require("./generation_tools.js"),G=require("./geometry.js");
const {boot,backgrounds,objects}=JSON.parse(fs.readFileSync(0,"utf8"));
const pool=objects.map(a=>({...a,hitbox:G.fromBounds("rectangle",500*a.width/Math.max(a.width,a.height),500*a.height/Math.max(a.width,a.height))}));
const plan=T.planBatch(backgrounds.map(a=>a.path),1,boot,null,"integration-82");
const levels=plan.drafts.map(p=>{
 const asset=backgrounds.find(a=>a.path===p.background);
 const draft=T.createDraft(p,asset,boot.config,"explorer");
 return M.generate(draft,pool,pool,[],{targetCount:3,decorationCount:1,concealCount:0,minSize:100,maxSize:150,mobileMin:0,alternatives:1,seed:p.seed},{}).data;
});
console.log(JSON.stringify(levels));
"""
                result=subprocess.run(["node","-e",script],cwd=root/"tools/level_editor",
                    input=json.dumps({"boot":boot,"backgrounds":backgrounds,"objects":objects}),
                    capture_output=True,text=True,timeout=60)
                self.assertEqual(result.returncode,0,result.stderr)
                candidates=json.loads(result.stdout)
                self.assertEqual(len(candidates),2)
                self.assertNotEqual(candidates[0]["background"],candidates[1]["background"])
                before={p.name:p.read_bytes() for p in project.levels.glob("*.json")}
                srv=ThreadingHTTPServer(("127.0.0.1",0),Handler);srv.project=project
                threading.Thread(target=srv.serve_forever,daemon=True).start()
                url=f"http://127.0.0.1:{srv.server_port}"
                def post(path,body):
                    with urlopen(Request(url+path,data=encode(body),headers={"Content-Type":"application/json"}),timeout=180) as response:
                        return json.load(response)
                try:
                    with urlopen(url+"/generation_tools.js") as resp:
                        self.assertIn(b"planBatch",resp.read())
                    request={"levels":candidates,"registry_version":boot["registry"]["version"]}
                    report=post("/api/validate-generated-batch",request)
                    self.assertEqual(report["valid"],2,report)
                    self.assertEqual(before,{p.name:p.read_bytes() for p in project.levels.glob("*.json")})
                    # Static overlaps and art duplication are deliberately rejected
                    # by the stricter generated-candidate path in Godot.
                    invalid=json.loads(json.dumps(candidates[0]))
                    invalid["targets"][1]["position"]=invalid["targets"][0]["position"]
                    invalid["targets"][1]["sprite"]=invalid["targets"][0]["sprite"]
                    invalid["randomization"]={"enabled":False,"target_count":3}
                    bad=post("/api/validate-generated-batch",{**request,"levels":[invalid]})
                    self.assertEqual(bad["failed"],1)
                    self.assertTrue(any("overlap" in e.lower() for e in bad["rows"][0]["errors"]),bad)
                    self.assertTrue(any("duplicate generated target" in e.lower() for e in bad["rows"][0]["errors"]),bad)
                    with self.assertRaises(HTTPError):
                        post("/api/save-generated-batch",{**request,"levels":[invalid,candidates[1]]})
                    self.assertEqual(before,{p.name:p.read_bytes() for p in project.levels.glob("*.json")})
                    # Actual replay solver can materialize a generated arrangement.
                    preview=post("/api/preview",{"data":candidates[0]})
                    self.assertEqual(len(preview["data"]["targets"]),3)
                    # Save a selected subset first, then a second as disabled.
                    first=post("/api/save-generated-batch",{**request,"levels":[candidates[0]],"category":None})
                    self.assertEqual(len(first["levels"]),1)
                    self.assertFalse((project.levels/(candidates[1]["id"]+".json")).exists())
                    self.assertEqual(first["registry"]["version"],boot["registry"]["version"])
                    second=post("/api/save-generated-batch",{**request,"levels":[candidates[1]],"category":"everyday_world"})
                    self.assertFalse(second["registry"]["data"]["categories"][0]["levels"][-1]["enabled"])
                    for name,raw in before.items():
                        if name!="level_registry.json":self.assertEqual((project.levels/name).read_bytes(),raw)
                    for data in candidates:self.assertEqual(project.read("res://levels/"+data["id"]+".json")["data"],data)
                finally:
                    srv.shutdown();srv.server_close()
