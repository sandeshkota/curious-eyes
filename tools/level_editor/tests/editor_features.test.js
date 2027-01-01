const test=require("node:test"),assert=require("node:assert/strict");
const F=require("../editor_features.js"),Q=require("../quality.js"),M=require("../editor_model.js"),G=require("../geometry.js");
const scene={width:1000,height:800};
const target=(id,x=.5,y=.5,w=70,h=120)=>({id,position:{x,y},sprite:{width:w,height:h},hitbox:{type:"rectangle",width:w,height:h}});
const rng=(seed=1)=>()=>((seed=(Math.imul(seed,1664525)+1013904223)>>>0)/4294967296);
test("all default sections are collapsed",()=>{
 const p=F.preferences();assert.ok(Object.values(p.open).every(v=>v===false));
 for(const key of ["level:category:abc","asset:object:root","asset:background:search:abc","placement:a:1","level:bin","inspector:target"])assert.equal(F.defaultOpen(p,key),false);
});
test("saved panel ordering is sanitized, new sections appended",()=>{
 const p=F.preferences({order:{inspector:["inspector:sprite","unknown","inspector:sprite"]},open:{"inspector:sprite":true,category:true,object:true,background:"true"},categorySort:"desc"});
 assert.equal(p.order.inspector[0],"inspector:sprite");assert.equal(p.order.inspector.length,F.panels.inspector.length);assert.equal(new Set(p.order.inspector).size,p.order.inspector.length);
 assert.equal(F.defaultOpen(p,"inspector:sprite"),true);assert.equal(F.defaultOpen(p,"level:category:x"),true);assert.equal(F.defaultOpen(p,"asset:object:folder"),true);assert.equal(F.defaultOpen(p,"asset:background:folder"),false);
 assert.deepEqual(F.preferences(JSON.parse(JSON.stringify(p))),p);
 assert.equal(["A","Z"].sort((a,b)=>F.compare(a,b,p.categorySort))[0],"Z");
});
test("original angle rotates hitbox, quality bounds and preview; explicit alternate angle wins",()=>{
 const t=target("spoon",.5,.5,30,100);t.rotation_degrees=90;
 const c={x:500,y:400},p={x:540,y:400};
 const local=F.localPoint(p,c,90);assert.ok(Math.abs(local.x)<1e-8);assert.ok(Math.abs(local.y+40)<1e-8);
 assert.equal(M.previewHit([t],scene,p,new Set(),G),t);
 assert.equal(M.previewHit([{...t,_placement_rotation:0}],scene,p,new Set(),G),null);
 const r=Q.rect(t,scene);assert.ok(Math.abs(r.width-100)<1e-8);assert.ok(Math.abs(r.height-30)<1e-8);
 assert.equal(Q.entries({targets:[t],scene_size:scene})[0].rect.width,r.width);
 assert.equal(F.wrapAngle(195),-165);
});
test("random batch stays inside scene and avoids existing and new objects, preserves input",()=>{
 const existing=[{...target("old"),rotation_degrees:90}],additions=Array.from({length:20},(_,i)=>target("new"+i,.5,.5,40+i,50+i));
 const original=JSON.stringify([existing,additions]);
 const result=F.randomPlacement(existing,additions,scene,Q,rng(32));
 assert.equal(result.length,20);assert.deepEqual(result.map(a=>a.id),additions.map(a=>a.id));
 const boxes=[...existing,...result].map(t=>Q.rect(t,scene));
 for(let i=0;i<boxes.length;i++){assert.equal(Q.outside(boxes[i],scene),false);for(let j=0;j<i;j++)assert.equal(Q.intersects(boxes[i],boxes[j]),false);}
 assert.equal(JSON.stringify([existing,additions]),original);
 assert.notDeepEqual(result,F.randomPlacement(existing,additions,scene,Q,rng(99)));
});
test("no room returns null without partial changes; implicit dimensions accounted for",()=>{
 const blocked=target("block",.5,.5,1000,800),newObject=target("one");
 assert.equal(F.randomPlacement([blocked],[newObject],scene,Q,rng(1)),null);
 assert.equal(F.randomPlacement([],[target("big",.5,.5,1001,20)],scene,Q,rng(1)),null);
 const implicit={id:"old",position:{x:.5,y:.5},sprite:{path:"old"},hitbox:{type:"circle",radius:2}};
 assert.equal(F.randomPlacement([implicit],[newObject],scene,Q,rng(2),t=>t.id==="old"?scene:null),null);
});
