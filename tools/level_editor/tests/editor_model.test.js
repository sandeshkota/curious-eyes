const test=require("node:test"), assert=require("node:assert/strict"), M=require("../editor_model.js"), G=require("../geometry.js");
test("category browser preserves registry order, disabled and empty groups, unregistered",()=>{
  const registry={categories:[
    {id:"nature",name:"Nature",enabled:false,levels:[{id:"two",path:"two",enabled:false},{id:"one",path:"one"},{id:"missing",path:"missing"}]},
    {id:"empty",name:"Empty",levels:[]}
  ]};
  const levels=[{id:"one",path:"one",name:"Garden"},{id:"draft",path:"draft",name:"Draft"},{id:"two",path:"two",name:"Forest"}];
  const groups=M.levelGroups(registry,levels);
  assert.deepEqual(groups.map(g=>g.id),["nature","empty","__unregistered__"]);
  assert.equal(groups[0].enabled,false);
  assert.deepEqual(groups[0].items.map(i=>i.id),["two","one","missing"]);
  assert.equal(groups[0].items[0].enabled,false);assert.equal(groups[0].items[1].name,"Garden");
  assert.equal(groups[0].items[2].missing,true);assert.equal(groups[1].items.length,0);
  assert.deepEqual(groups[2].items,[levels[1]]);
});
test("registered file with mismatched ID is flagged",()=>{
  const groups=M.levelGroups({categories:[{id:"c",name:"C",levels:[{id:"a",path:"file"}]}]},[{id:"b",path:"file",name:"B"}]);
  assert.equal(groups[0].items[0].missing,true);assert.equal(groups[1].items.length,0);
});
test("asset tree groups root files and nested folders",()=>{
  const list=["res://assets/objects/garden/trees/pine.png","res://assets/objects/apple.png","res://assets/objects/garden/book.png","res://assets/objects/room/book.png"];
  const tree=M.assetTree(list,["assets/objects"]);
  assert.equal(tree.count,4);
  assert.deepEqual(tree.files,[list[1]]);
  assert.deepEqual(tree.children.map(t=>t.name),["garden","room"]);
  assert.equal(tree.children[0].count,2);
  assert.deepEqual(tree.children[0].files,[list[2]]);
  assert.deepEqual(tree.children[0].children[0].files,[list[0]]);
});
test("multiple or overlapping configured asset directories remain distinct",()=>{
  const tree=M.assetTree(["res://assets/objects/garden/apple.png","res://assets/objects/room/key.png","res://assets/more/garden/apple.png"],["assets/objects","assets/more","assets/objects/garden"]);
  assert.equal(tree.count,3);
  assert.equal(tree.children.length,3);
  const nested=tree.children.find(t=>t.name==="assets/objects/garden");
  assert.equal(nested.files.length,1);
  assert.equal(nested.children.length,0);
});
test("duplicate paths and search-filtered folders",()=>{
  const p="res://assets/objects/garden/apple.png";
  const tree=M.assetTree([p,p],["assets/objects"]);
  assert.equal(tree.count,1);
  assert.equal(tree.children.length,1);
});
test("portrait and landscape use proportional frames centered in editor",()=>{
  for(const [mode,ratio] of [["portrait",9/16],["landscape",16/9]]){
    const frame=M.viewportFrame(780,650,mode);
    assert.ok(Math.abs(frame.width/frame.height-ratio)<1e-10);
    assert.equal(frame.x+frame.width/2,390);assert.equal(frame.y+frame.height/2,325);
    assert.ok(frame.width<=780&&frame.height<=650);
  }
  assert.deepEqual(M.viewportFrame(800,600,"scene"),{x:0,y:0,width:800,height:600});
  assert.equal(M.orientation("invalid"),"scene");
});
test("fit preserves native scene coordinates, visible scene and pointer transform",()=>{
  const scene={width:1920,height:800}, copy=G.clone(scene), target={x:1000,y:500};
  for(const mode of ["scene","portrait","landscape"]){
    const f=M.viewportFrame(500,700,mode), v=M.fitView(f,scene);
    assert.ok(v.scale>0);
    assert.ok(M.insideFrame(G.transform({x:0,y:0},v),f));
    assert.ok(M.insideFrame(G.transform({x:scene.width,y:scene.height},v),f));
    const point=G.inverse(G.transform(target,v),v);
    assert.ok(Math.abs(point.x-target.x)<1e-8&&Math.abs(point.y-target.y)<1e-8);
    assert.equal(M.insideFrame({x:f.x-1,y:f.y},f),false);
  }
  assert.deepEqual(scene,copy);
});
test("randomized preview uses inverse scale and rotation, skips found objects",()=>{
  const target={id:"a",position:{x:.5,y:.5},hitbox:{type:"rectangle",width:20,height:4},_placement_scale:2,_placement_rotation:90};
  const size={width:100,height:100};
  assert.equal(M.previewHit([target],size,{x:50,y:67},new Set(),G),target);
  assert.equal(M.previewHit([target],size,{x:67,y:50},new Set(),G),null);
  assert.equal(M.previewHit([target],size,{x:50,y:67},new Set(["a"]),G),null);
});

test("skeleton layer modes hide only the intended visual layers; preview ignores editor view",()=>{
  assert.deepEqual(M.layerVisibility("targets"),{background:false,targets:true,decorations:false});
  assert.deepEqual(M.layerVisibility("decorations"),{background:false,targets:false,decorations:true});
  assert.deepEqual(M.layerVisibility("skeleton"),{background:false,targets:true,decorations:true});
  assert.deepEqual(M.layerVisibility("scene",false,false),{background:true,targets:true,decorations:false});
  assert.deepEqual(M.layerVisibility("targets",true,false),{background:true,targets:true,decorations:true});
});
