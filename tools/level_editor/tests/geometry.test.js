const test=require("node:test"), assert=require("node:assert/strict"), G=require("../geometry.js");
test("normalized coordinates and camera inverse",()=>{
  const s={width:1080,height:1400}, p={x:540,y:700}, v={scale:.72,x:53,y:21};
  assert.deepEqual(G.position(p,s),{x:.5,y:.5});
  assert.deepEqual(G.center({position:{x:.5,y:.5}},s),p);
  assert.deepEqual(G.inverse(G.transform(p,v),v),p);
  assert.deepEqual(G.position({x:-1,y:1500},s),{x:0,y:1});
});
test("sprite fits proportionally",()=>assert.deepEqual(G.fit(120,120,200,100),{width:120,height:60}));
test("shape edges and misses",()=>{
  for(const h of [{type:"circle",radius:10},{type:"ellipse",radius_x:10,radius_y:4},{type:"rectangle",width:20,height:8},G.fromBounds("polygon",10,4)]){
    assert.equal(G.contains(h,{x:10,y:0}),true);
    assert.equal(G.contains(h,{x:11,y:0}),false);
  }
});
test("concave polygon",()=>{
  const h={type:"polygon",points:[{x:-10,y:-10},{x:10,y:-10},{x:10,y:0},{x:0,y:0},{x:0,y:10},{x:-10,y:10}]};
  assert(G.contains(h,{x:-4,y:4}));assert(!G.contains(h,{x:4,y:4}));
});
test("nearest exact target, already-found target excluded",()=>{
  const t=(id,x)=>({id,position:{x,y:.5},hitbox:{type:"circle",radius:30}});
  const targets=[t("a",.4),t("b",.5)],s={width:100,height:100};
  assert.equal(G.hit(targets,s,{x:49,y:50}).id,"b");
  assert.equal(G.hit(targets,s,{x:49,y:50},new Set(["b"])).id,"a");
  assert.equal(G.hit(targets,s,{x:0,y:0}),null);
});
test("scale hitbox without mutating original",()=>{
  const h=G.fromBounds("polygon",10,20), scaled=G.scaleHitbox(h,2);
  assert.deepEqual(scaled.points[0],{x:-20,y:-40});assert.deepEqual(h.points[0],{x:-10,y:-20});
});
test("alpha fit ignores transparent border and retains visible pixels",()=>{
  const rgba=new Uint8ClampedArray(10*10*4);
  for(let y=3;y<7;y++)for(let x=4;x<6;x++)rgba[(y*10+x)*4+3]=255;
  const d={width:100,height:100};
  assert.deepEqual(G.alphaHitbox("rectangle",rgba,10,10,d),{type:"rectangle",width:20,height:40});
  const p=G.alphaHitbox("polygon",rgba,10,10,d);
  assert(G.contains(p,{x:0,y:0}));assert(!G.contains(p,{x:15,y:0}));
  assert.throws(()=>G.alphaHitbox("circle",new Uint8Array(400),10,10,d),/opaque/);
});
