const {test}=require("node:test");
const assert=require("node:assert/strict");
const M=require("../level_generator.js"),Q=require("../quality.js"),G=require("../geometry.js"),D=require("../decoration_model.js");
function asset(path,w=100,h=100,alpha=255){
  const mask={data:new Uint8ClampedArray(32*32*4).fill(alpha),w:32,h:32};
  return {path,width:w,height:h,mask,hitbox:G.fromBounds("rectangle",500*w/Math.max(w,h),500*h/Math.max(w,h))};
}
const objects=Array.from({length:32},(_,i)=>asset("res://assets/objects/"+(i%2?"shelf":"floor")+"/object_"+i+".png",160+i%4*10,150+i%5*10));
const props=[asset("res://assets/decorations/leaf.png"),asset("res://assets/decorations/board.png",150,100)];
const level={schema_version:1,id:"level_test",name:"Test",level_number:1,difficulty:"easy",hint_limit:2,background:"res://assets/backgrounds/test.png",scene_size:{width:1080,height:1400},targets:[]};
const settings={seed:"stable-78",targetCount:20,decorationCount:10,concealCount:4};
test("defaults and settings reject inconsistent values",()=>{
  assert.equal(M.settings().targetCount,20);
  for(const bad of [{targetCount:0},{minSize:200,maxSize:100},{decorationCount:0},{alternatives:7},{rotation:181},{concealMin:70,minimumVisible:60},{mobileMin:NaN}])assert.throws(()=>M.settings(bad));
  assert.equal(M.settings({decorationCount:0,concealCount:0}).concealCount,0);
});
test("fixed seed gives the same scene and source data stays unchanged",()=>{
  const before=JSON.stringify(level),a=M.generate(level,objects,props,[],settings),b=M.generate(level,objects,props,[],settings);
  assert.deepEqual(a,b);assert.equal(JSON.stringify(level),before);
  assert.equal(a.data.id,level.id);assert.equal(a.data.hint_limit,2);
  const c=M.generate(level,objects,props,[],{...settings,seed:"different"});
  assert.notDeepEqual(a.data.targets.map(t=>t.position),c.data.targets.map(t=>t.position));
});
test("20 different targets, 10 decorations, four fair concealments and three distinct alternate spots each",()=>{
  const {data,concealed}=M.generate(level,objects,props,[],settings),targetIds=new Set(data.targets.map(t=>t.id));
  assert.equal(targetIds.size,20);assert.equal(new Set(data.targets.map(t=>t.sprite.path)).size,20);
  assert.equal(data.decorations.length,10);assert.equal(concealed,4);
  assert.equal(data.decorations.filter(d=>d.layer==="foreground").length,4);
  assert.equal(data.randomization.enabled,true);assert.equal(data.randomization.target_count,20);
  assert.equal(new Set([...data.targets,...data.decorations].map(x=>x.id)).size,30);
  const map=new Map([...objects,...props].map(a=>[a.path,a])),rows=M.foreground(data.decorations,map);
  let hidden=0;
  for(const t of data.targets){
    assert.equal(t.placements.length,3);
    assert.equal(new Set(M.allSlots(t).map(x=>JSON.stringify(x.position))).size,4);
    for(const [i,p] of M.allSlots(t).entries()){
      const r=Q.rect(t,data.scene_size,p);assert(!Q.outside(r,data.scene_size));
      for(const other of data.targets.filter(o=>o!==t))assert(!Q.intersects(r,Q.rect(other,data.scene_size,D.original(other))));
      const v=M.fraction(t,p,data.scene_size,rows,map);
      assert(v>=.6-1e-8);assert(M.mobileSize(t,p,data.scene_size,v,map,{})>=24-1e-8);
      if(!i&&v<1){hidden++;assert((1-v)*100>=10-1e-8&&(1-v)*100<=40+1e-8);}
    }
  }
  assert.equal(hidden,4);assert.equal(Q.analyze(data).conflict.base,0);
});
test("typed filtered zones keep full rotated object bounds in permitted regions",()=>{
  const zones=[
    {id:"shelf",name:"Shelf",kind:"target",filters:"/shelf/",x:0,y:0,width:1,height:.5},
    {id:"floor",name:"Floor",kind:"target",filters:"/floor/",x:0,y:.5,width:1,height:.5},
    {id:"props",name:"Props",kind:"decoration",filters:"leaf,board",x:0,y:0,width:1,height:1}
  ];
  const r=M.generate(level,objects,props,zones,{...settings,targetCount:8,decorationCount:3,concealCount:0,alternatives:2});
  for(const t of r.data.targets)for(const slot of M.allSlots(t)){
    const b=Q.rect(t,level.scene_size,slot);
    if(t.sprite.path.includes("/shelf/"))assert(b.bottom<=700);else assert(b.top>=700);
  }
  assert(M.matches(zones[0],objects[1].path,"target"));assert(!M.matches(zones[0],objects[0].path,"target"));
  assert(!M.matches(zones[0],objects[1].path,"decoration"));
});
test("disable zones uses entire background and zero alternatives disables replay randomization",()=>{
  const zones=[{id:"tiny",name:"Tiny",kind:"target",filters:"nonsense",x:0,y:0,width:.01,height:.01}];
  const r=M.generate(level,objects,[],zones,{...settings,targetCount:5,decorationCount:0,concealCount:0,alternatives:0,useZones:false});
  assert.equal(r.data.targets.length,5);assert(!r.data.randomization.enabled);assert(r.data.targets.every(t=>!t.placements));
});
test("impossible generation fails atomically with useful error",()=>{
  assert.throws(()=>M.generate(level,objects.slice(0,1),props,[],settings),/distinct/);
  assert.throws(()=>M.generate(level,objects,[],[],settings),/decoration image/);
  const tiny=[{id:"zone",name:"Tiny",kind:"any",filters:"",x:.1,y:.1,width:.01,height:.01}];
  assert.throws(()=>M.generate(level,objects,props,tiny,settings),/only 0 of/i);
  assert.throws(()=>M.generate(level,objects,props,[],{...settings,mobileMin:150}),/mobile minimum/);
  const transparent=asset("res://assets/decorations/transparent.png",100,100,0);
  assert.throws(()=>M.generate(level,objects,[transparent],[],{...settings,targetCount:5,decorationCount:1,concealCount:1,alternatives:0}),/concealments/);
  assert.deepEqual(level.targets,[]);
});
test("relocate keeps every other object and decoration unchanged",()=>{
  const {data}=M.generate(level,objects,props,[],{...settings,targetCount:8,decorationCount:3,concealCount:1,alternatives:2});
  const target=data.targets[0],backup=JSON.stringify(data);
  const next=M.regenerate(data,target.id,[...objects,...props],[],{...settings,seed:"relocation"});
  assert.equal(JSON.stringify(data),backup);
  assert.notDeepEqual(next.targets[0].position,target.position);
  assert.deepEqual(next.targets.slice(1),data.targets.slice(1));assert.deepEqual(next.decorations,data.decorations);
  assert.equal(next.targets[0].id,target.id);assert.equal(next.targets[0].name,target.name);
  assert.deepEqual(next.targets[0].sprite,target.sprite);assert.deepEqual(next.targets[0].hitbox,target.hitbox);
  assert.equal(next.targets[0].placements.length,target.placements.length);
  const map=new Map([...objects,...props].map(a=>[a.path,a]));
  for(const slot of M.allSlots(next.targets[0]))assert(M.fraction(next.targets[0],slot,next.scene_size,M.foreground(next.decorations,map),map)>=.6);
});
test("relocation preserves legacy implicit sprite dimensions and does not enable replay",()=>{
  const {data}=M.generate(level,objects,[],[],{...settings,targetCount:3,decorationCount:0,concealCount:0,alternatives:0});
  delete data.targets[0].sprite.width;delete data.targets[0].sprite.height;
  // Keep a small implicit-size artwork in the scene.
  const next=M.regenerate(data,data.targets[0].id,objects,[],{...settings,seed:"legacy"});
  assert.deepEqual(next.targets[0].sprite,data.targets[0].sprite);
  assert.deepEqual(next.targets.slice(1),data.targets.slice(1));
  assert.equal(next.randomization.enabled,false);
});

test("blank seeds always create fresh layouts; explicit seeds remain reproducible",()=>{
  const opts={...settings,targetCount:5,decorationCount:0,concealCount:0,alternatives:0,seed:""};
  const a=M.generate(level,objects,[],[],opts),b=M.generate(level,objects,[],[],opts);
  assert.notEqual(a.seed,b.seed);
  assert.notDeepEqual(a.data.targets.map(t=>[t.sprite.path,t.position]),b.data.targets.map(t=>[t.sprite.path,t.position]));
  assert.deepEqual(M.generate(level,objects,[],[],{...opts,seed:a.seed}),a);
});
test("target images from overlapping pools are excluded from every generated decoration",()=>{
  const selected=objects.slice(0,5),pool=[...selected,...props];
  const opts={...settings,targetCount:5,decorationCount:5,concealCount:2,alternatives:0};
  const result=M.generate(level,selected,pool,[],opts);
  const paths=new Set(result.data.targets.map(t=>t.sprite.path));
  assert(result.data.decorations.every(d=>!paths.has(d.sprite.path)));
  assert.throws(()=>M.generate(level,selected,selected,[],{...opts,concealCount:0}),/all decoration images were used as targets/i);
});
