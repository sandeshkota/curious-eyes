const {test}=require("node:test"),assert=require("node:assert/strict");
const M=require("../level_generator.js"),T=require("../generation_tools.js"),Q=require("../quality.js"),G=require("../geometry.js"),D=require("../decoration_model.js");
const s={width:1080,height:1400};
const bg={path:"res://assets/backgrounds/room.png",width:s.width,height:s.height};
function asset(path,rgb=[120,80,50],w=100,h=100,alpha=255){
  const data=new Uint8ClampedArray(24*24*4);
  for(let i=0;i<data.length;i+=4){data.set([...rgb,alpha],i);}
  return {path,width:w,height:h,mask:{data,w:24,h:24},hitbox:G.fromBounds("rectangle",500*w/Math.max(w,h),500*h/Math.max(w,h))};
}
const objects=Array.from({length:32},(_,i)=>asset("res://assets/objects/object_"+i+".png",i<16?[220,i*4,30]:[30,40,150+i],100+i%3*10,100));
const props=Array.from({length:5},(_,i)=>asset("res://assets/decorations/prop_"+i+".png",[20,i*40,130]));
const level={schema_version:1,id:"level_100",name:"Room",level_number:100,difficulty:"explorer",background:bg.path,scene_size:s,targets:[]};
const boot={assets:{background:[bg.path,"res://assets/backgrounds/bedroom.png"]},levels:[{id:"level_001",path:"res://levels/level_001.json"}],bin:[{id:"level_002",path:"res://levels/level_002.json"}],retired_ids:["level_003"],registry:{data:{categories:[{id:"a",levels:[{id:"level_004",path:"res://levels/level_004.json"}]}]}},config:{}};
test("all built-in presets are valid and progress from relaxed to expert",()=>{
  const r=M.settings(M.presets.relaxed),m=M.settings(M.presets.explorer),h=M.settings(M.presets.expert);
  assert(r.minSize>m.minSize&&m.minSize>h.minSize);
  assert(r.decorationCount<m.decorationCount&&m.decorationCount<h.decorationCount);
  assert(r.concealCount<m.concealCount&&m.concealCount<h.concealCount);
  assert(r.minimumVisible>m.minimumVisible&&m.minimumVisible>h.minimumVisible);
  assert.equal(r.similarity,"varied");assert.equal(h.similarity,"similar");
  for(const x of [{edgeMargin:-1},{decorationSpacing:201},{minCenterDistance:601},{similarity:"bad"},{distribution:"bad"}])assert.throws(()=>M.settings(x));
});
test("named preset save, replace, validate, and delete; seed isn't persisted",()=>{
  const a=T.savePreset([],"Kitchen", {...M.presets.relaxed,seed:"abc"});
  assert.equal(a[0].settings.seed,"");assert.equal(a[0].settings.targetCount,20);
  const b=T.savePreset(a,"kitchen",{targetCount:9,decorationCount:0,concealCount:0});
  assert.equal(b.length,1);assert.equal(b[0].settings.targetCount,9);assert.equal(a[0].settings.targetCount,20);
  assert.deepEqual(T.deletePreset(b,"kitchen"),[]);
  assert.throws(()=>T.savePreset([],"  ",{}));
  assert.deepEqual(T.presetList([{name:"bad",settings:{spacing:-1}}]),[]);
});
test("batch plan deterministic, different derived seeds, no live/Bin/retired/registry/current IDs",()=>{
  const p=T.planBatch([bg.path,boot.assets.background[1],bg.path],2,boot,"level_005","root");
  assert.equal(p.drafts.length,4);assert.deepEqual(p,T.planBatch([...boot.assets.background].reverse(),2,boot,"level_005","root"));
  assert.deepEqual(p.drafts.map(v=>v.id),["level_006","level_007","level_008","level_009"]);
  assert.equal(new Set(p.drafts.map(v=>v.seed)).size,4);
  assert.notEqual(T.planBatch([bg.path],1,boot,"","").seed,T.planBatch([bg.path],1,boot,"","").seed);
  for(const x of [[[],1],[[bg.path],0],[[bg.path],11],[["unknown"],1]])assert.throws(()=>T.planBatch(x[0],x[1],boot,"","seed"));
  assert.throws(()=>T.planBatch([bg.path],2,{...boot,config:{generator:{batchLimit:1}}},"","seed"),/Batch limit/);
});
test("draft metadata follows each image's own dimensions, doesn't alter defaults or published game",()=>{
  const p=T.planBatch([bg.path],1,boot,"","seed").drafts[0];
  const d=T.createDraft(p,{width:1920,height:800},{default_hint_limit:4},"explorer");
  assert.deepEqual(d.scene_size,{width:1920,height:800});assert.equal(d.hint_limit,4);assert.equal(d.background,bg.path);assert.deepEqual(d.targets,[]);
});
test("relative rules scale with 1080px short edge; phone threshold stays unchanged",()=>{
  const raw={relativeSize:true,minSize:100,edgeMargin:20,minCenterDistance:100,mobileMin:24};
  const c=M.effectiveSettings(raw,{width:2160,height:2800});
  assert.equal(c.minSize,200);assert.equal(c.edgeMargin,40);assert.equal(c.minCenterDistance,200);assert.equal(c.mobileMin,24);
  assert.equal(M.effectiveSettings({...raw,relativeSize:false},{width:2160,height:2800}).minSize,100);
});
test("visual palette preference is deterministic and varied ordering chooses a contrasting color",()=>{
  const red=asset("red",[255,0,0]),red2=asset("red2",[240,10,0]),blue=asset("blue",[0,0,255]);
  assert(M.appearanceDistance(M.appearance(red),M.appearance(red2))<.15);
  assert(M.appearanceDistance(M.appearance(red),M.appearance(blue))>1);
  for(let i=0;i<20;i++){
    const list=[red,red2,blue],v=M.orderPool(list,M.rng("color"+i),"varied"),k=M.orderPool(list,M.rng("color"+i),"similar");
    assert.deepEqual(v,M.orderPool(list,M.rng("color"+i),"varied"));
    if(v[0]!==blue){assert.equal(v[1],blue);assert.notEqual(k[1],blue);}
  }
});
test("generated 20 targets respect margin, center distance, props, and quality gate including alternates",()=>{
  const settings={...M.presets.explorer,seed:"step82-fair",minCenterDistance:120,edgeMargin:25,decorationSpacing:5,distribution:"random"};
  const out=M.generate(level,objects,props,[],settings),r=T.audit(out.data,[bg,...objects,...props],{},settings);
  assert.equal(r.errors,0,JSON.stringify(r.issues));assert.equal(out.data.targets.length,20);assert.equal(r.stats.concealed,4);
  for(const t of out.data.targets)for(const p of M.allSlots(t)){
    const rect=Q.rect(t,s,p);assert(rect.left>=25&&rect.right<=s.width-25&&rect.top>=25&&rect.bottom<=s.height-25);
    for(const other of out.data.targets.filter(o=>o!==t)){
      const a=G.center({position:p.position},s),b=G.center(other,s);
      assert(Math.hypot(a.x-b.x,a.y-b.y)>=120);
    }
  }
  assert.deepEqual(level.targets,[]);
});
test("huge margins or impossible density fail without touching the original",()=>{
  const tiny={...level,scene_size:{width:100,height:100}};
  assert.throws(()=>M.generate(tiny,objects,props,[],{edgeMargin:80,seed:"impossible"}),/Only 0/);
  assert.deepEqual(tiny.targets,[]);
});
test("audit detects missing background/sprite, duplicates, overlaps, outside decoration, fully hidden and tiny",()=>{
  const a=objects[0],b=objects[1],mask=props[0],target=(id,x,y,size,path=a.path)=>({id,name:id,position:{x,y},sprite:{path,width:size,height:size},hitbox:{type:"rectangle",width:size,height:size}});
  const data={...level,background:"missing",targets:[target("a",.5,.5,100),target("b",.5,.5,80),target("small",.2,.2,10,b.path),target("missing",.8,.8,100,"missing sprite")],
    decorations:[{id:"cover",position:{x:.5,y:.5},sprite:{path:mask.path,width:220,height:220},layer:"foreground"},{id:"duplicate",position:{x:0,y:0},sprite:{path:a.path,width:100,height:100},layer:"background"}]};
  const r=T.audit(data,[bg,...objects,...props],{});
  for(const code of ["missing_background","missing_asset","duplicate_target_art","target_decoration_duplicate","overlap","outside_scene","fully_hidden","small"])assert(r.issues.some(x=>x.code===code),code);
  assert(r.errors>0);assert(r.warnings>0);
  assert.equal(data.targets.length,4);
});
test("inactive alternate spots aren't reported as current scene errors",()=>{
  const t={id:"a",name:"A",position:{x:.5,y:.5},sprite:{path:objects[0].path,width:140,height:140},hitbox:{type:"rectangle",width:140,height:140},placements:[{position:{x:0,y:0},scale:1}]};
  const data={...level,targets:[t],randomization:{enabled:false}};
  assert.equal(T.audit(data,[bg,...objects]).errors,0);
  data.randomization.enabled=true;
  assert(T.audit(data,[bg,...objects]).issues.some(x=>x.code==="outside_scene"));
});
test("transparent artwork is flagged even without foreground decorations",()=>{
  const a=asset("transparent",[0,0,0],100,100,0),t={id:"a",name:"A",position:{x:.5,y:.5},sprite:{path:a.path,width:160,height:160},hitbox:a.hitbox};
  const r=T.audit({...level,targets:[t]},[bg,a]);
  assert(r.issues.some(x=>x.code==="invisible_asset"));
});
test("all presets can generate a valid 20-object test scene",()=>{
  for(const [key,preset] of Object.entries(M.presets)){
    const result=M.generate(level,objects,props,[],{...preset,seed:"preset-"+key});
    const report=T.audit(result.data,[bg,...objects,...props],{},preset);
    assert.equal(report.errors,0,key+": "+JSON.stringify(report.issues));
  }
});
