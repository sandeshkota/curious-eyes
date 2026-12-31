const test=require("node:test"),assert=require("node:assert/strict"),Q=require("../quality.js"),G=require("../geometry.js");
const size={width:1000,height:1000};
const target=(id,x,y,w=100,h=100)=>({id,name:id,position:{x,y},sprite:{width:w,height:h},hitbox:{type:"rectangle",width:w,height:h}});
test("duplicate keeps sprite and hitbox, new unique id and location, resets source-specific alternatives",()=>{
  const a=target("apple",.3,.4);a.placements=[{position:{x:.8,y:.8}}];
  const original=JSON.stringify(a),copy=Q.duplicateAt(a,[a,target("apple_2",.4,.4)],size,{x:500,y:600});
  assert.equal(copy.id,"apple_3");assert.deepEqual(copy.position,{x:.5,y:.6});assert.deepEqual(copy.hitbox,a.hitbox);
  assert.equal(copy.placements,undefined);copy.hitbox.width=30;assert.equal(JSON.stringify(a),original);
});
test("conservative bounds honor declared sprite, transformed slots and angle",()=>{
  const t=target("spoon",.5,.5,40,100);t.hitbox={type:"rectangle",width:30,height:80};
  const r=Q.rect(t,size,{position:{x:.25,y:.75},scale:2,rotation_degrees:90});
  assert.ok(Math.abs(r.width-200)<1e-7);assert.ok(Math.abs(r.height-80)<1e-7);
  assert.ok(Math.abs(r.left-150)<1e-7);assert.ok(Math.abs(r.top-710)<1e-7);
});
test("touching rectangles are not overlaps, bounds extending outside are flagged",()=>{
  const a=Q.rect(target("a",.2,.2),size),b=Q.rect(target("b",.3,.2),size),c=Q.rect(target("c",.29,.2),size);
  assert.equal(Q.intersects(a,b),false);assert.equal(Q.intersects(a,c),true);
  assert.equal(Q.outside(Q.rect(target("edge",.02,.5),size),size),true);
});
test("alternative slots of same target never count as collisions; other targets do",()=>{
  const a=target("a",.5,.5),b=target("b",.7,.7);
  a.placements=[{position:{x:.51,y:.51}},{position:{x:.7,y:.7}}];
  const data={targets:[a,b],scene_size:size,randomization:{enabled:true,target_count:1}};
  const r=Q.analyze(data,{},()=>null,true);
  assert.equal(r.alternates,2);assert.equal(r.pool,2);assert.equal(r.requested,1);
  assert.equal(r.conflict.base,0);assert.equal(r.conflict.total,1);assert.equal(r.withoutAlternates,1);
  assert.equal(r.conflict.items[0].a.id,"a");
  assert.equal(Q.analyze(data,{},()=>null,false).conflict.total,0);
});
test("size heuristic uses both displayed sprite and hitbox, with configurable viewport",()=>{
  const t=target("a",.5,.5,150,150);
  assert.equal(Q.difficulty(t,size,{}).level,"balanced");
  t.hitbox={type:"circle",radius:10};
  assert.equal(Q.difficulty(t,size,{}).level,"small");
  const big=target("b",.5,.5,400,400);
  assert.equal(Q.difficulty(big,size,{}).level,"large");
  assert.equal(Q.difficulty(big,size,{small_target_px:15,large_target_px:200}).level,"balanced");
});
test("config limits invalid values and bounds trial counts",()=>{
  const c=Q.config({reference_width:-2,small_target_px:0,stress_trials:999,stress_max_trials:999});
  assert.equal(c.reference_width,360);assert.equal(c.small_target_px,24);assert.equal(c.stress_trials,200);assert.equal(c.stress_max_trials,200);
});
function mask(w,h,visible){
  const data=new Uint8ClampedArray(w*h*4);
  for(let j=0;j<h;j++)for(let i=0;i<w;i++)if(visible(i,j))data[(j*w+i)*4+3]=255;
  return data;
}
test("solid rectangle suggested hitbox covers visible pixel corners",()=>{
  const w=24,h=24,rgba=mask(w,h,(i,j)=>i>=3&&i<21&&j>=8&&j<16);
  const result=Q.suggestHitbox(rgba,w,h,{width:120,height:120});
  assert.equal(result.hitbox.type,"rectangle");
  assert.ok(G.contains(result.hitbox,{x:45,y:20}));assert.ok(G.contains(result.hitbox,{x:-45,y:-20}));
  assert.ok(result.coverage>=90);
});
test("circular silhouette selects a tight circle or ellipse",()=>{
  const rgba=mask(48,48,(i,j)=>Math.hypot(i+.5-24,j+.5-24)<=14);
  const r=Q.suggestHitbox(rgba,48,48,{width:96,height:96});
  assert.ok(["circle","ellipse","polygon"].includes(r.hitbox.type));
  assert.ok(G.contains(r.hitbox,{x:27,y:0}));
});
test("transparent sprite is not assigned a fabricated hitbox",()=>{
  assert.throws(()=>Q.suggestHitbox(mask(5,5,()=>false),5,5,{width:10,height:10}),/no visible pixels/);
});
test("enabled replay spots are rated at their own scale",()=>{
  const t=target("a",.4,.4,100,100);t.placements=[{position:{x:.7,y:.7},scale:.5}];
  const d={scene_size:size,targets:[t],randomization:{enabled:true}};
  const q=Q.analyze(d);
  assert.equal(q.difficultyRows.length,2);
  assert.equal(q.difficultyRows[0].level,"balanced");
  assert.equal(q.difficultyRows[1].level,"small");
  d.randomization.enabled=false;
  assert.equal(Q.analyze(d).difficultyRows.length,1);
});
