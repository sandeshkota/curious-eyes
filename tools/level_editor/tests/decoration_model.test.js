const test=require("node:test"),assert=require("node:assert/strict");
const D=require("../decoration_model.js"),G=require("../geometry.js"),F=require("../editor_features.js");
const scene={width:100,height:100};
const d={id:"p",position:{x:.5,y:.5},sprite:{width:60,height:40},layer:"foreground",opacity:1};
const rgba=new Uint8ClampedArray([0,0,0,255,0,0,0,0,0,0,0,255,0,0,0,0]);
const mask={data:rgba,w:2,h:2,width:60,height:40};
test("foreground order, ties preserve author order; no background blocking",()=>{
 const props=[{...d,id:"one",draw_order:2},{...d,id:"two",draw_order:1},{...d,id:"behind",layer:"background"},{...d,id:"three",draw_order:2}];
 assert.deepEqual(D.ordered({decorations:props},"foreground").map(x=>x.id),["two","one","three"]);
 assert.deepEqual(D.ordered({decorations:props},"background").map(x=>x.id),["behind"]);
});
test("opaque and transparent pixels, rotated transforms, stacked opacity",()=>{
 assert.equal(D.blocked([{d,mask}],scene,{x:35,y:50},G,F),true);
 assert.equal(D.blocked([{d,mask}],scene,{x:65,y:50},G,F),false);
 const rotated={...d,rotation_degrees:90};
 assert.equal(D.blocked([{d:rotated,mask}],scene,{x:50,y:35},G,F),true);
 assert.equal(D.blocked([{d:rotated,mask}],scene,{x:50,y:65},G,F),false);
 const faint={...d,opacity:.4};
 assert.equal(D.blocked([{d:faint,mask}],scene,{x:35,y:50},G,F),false);
 assert.equal(D.blocked([{d:faint,mask},{d:faint,mask}],scene,{x:35,y:50},G,F),true);
});
test("visibility only samples hitbox, accounts for alternate placement and full coverage",()=>{
 const t={id:"t",position:{x:.5,y:.5},hitbox:{type:"rectangle",width:60,height:40}};
 assert.ok(Math.abs(D.visibility(t,D.original(t),scene,[{d,mask}],G,F)-.5)<.01);
 assert.equal(D.visibility(t,{position:{x:.9,y:.1}},scene,[{d,mask}],G,F),1);
 const opaque={...mask,data:null};
 assert.equal(D.visibility(t,D.original(t),scene,[{d,mask:opaque}],G,F),0);
 assert.equal(D.visibility(t,D.original(t),scene,[],G,F),1);
 assert.equal(D.visibility(t,D.original(t),scene,[{d,mask}],G,F,mask),0);
});
test("sidebar sizes normalized independently, collapse flags strict",()=>{
 assert.deepEqual(D.sidebars(),{libraryWidth:260,inspectorWidth:315,libraryCollapsed:false,inspectorCollapsed:false});
 assert.deepEqual(D.sidebars({libraryWidth:-5,inspectorWidth:2000,libraryCollapsed:true,inspectorCollapsed:"true"}),{libraryWidth:180,inspectorWidth:650,libraryCollapsed:true,inspectorCollapsed:false});
 assert.equal(D.sidebars({libraryWidth:NaN}).libraryWidth,260);
});
test("decoration groups are collapsed by default and settings support preference changes",()=>{
 const p=F.preferences({open:{"inspector:decorations":true,decoration:true}});
 assert.equal(F.defaultOpen(p,"inspector:decorations"),true);
 assert.equal(F.defaultOpen(p,"asset:decoration:folder"),true);
 assert.equal(F.defaultOpen(F.preferences(),"inspector:decoration"),false);
 assert.equal(F.preferences({visibilityWarningPercent:45}).visibilityWarningPercent,45);
 assert.equal(F.preferences({visibilityWarningPercent:101}).visibilityWarningPercent,null);
});
