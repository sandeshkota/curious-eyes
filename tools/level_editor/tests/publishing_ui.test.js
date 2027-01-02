// Publishing UI state and API wiring without a browser or real network.
const test=require("node:test"),assert=require("node:assert/strict"),fs=require("node:fs"),vm=require("node:vm"),path=require("node:path");
const dir=path.resolve(__dirname,"..");
class Element{
  constructor(tag="div"){this.tag=tag;this.children=[];this.dataset={};this.attrs={};this.hidden=false;this.disabled=false;this.checked=false;this.value="";this.textContent="";this.classes=new Set();this.classList={add:v=>this.classes.add(v),remove:v=>this.classes.delete(v),toggle:(v,a)=>a?this.classes.add(v):this.classes.delete(v)};}
  setAttribute(k,v){this.attrs[k]=v;}
  append(...v){this.children.push(...v);}
  replaceChildren(...v){this.children=v;}
  querySelectorAll(tag){return this.children.flatMap(c=>[...(c.tag===tag?[c]:[]),...c.querySelectorAll(tag)]);}
}
function setup(){
  const html=fs.readFileSync(path.join(dir,"index.html"),"utf8"), ids=[...html.matchAll(/\bid="([^"]+)"/g)].map(x=>x[1]);
  assert.equal(new Set(ids).size,ids.length,"HTML IDs unique");
  const nodes=new Map(ids.map(id=>[id,new Element()]));
  const el=id=>{assert.ok(nodes.has(id),"Missing UI element "+id);return nodes.get(id);};
  el("publishingView").hidden=true;el("settingsView").hidden=true;
  const review={token:"draft-token",created:"2027-01-02T00:00:00Z",diff:{changed:true,order_changed:false,worlds:[{id:"world",name:"World",status:"New",added:1,updated:0,removed:0,bytes:512,level_changes:[{id:"l1",name:"Level",status:"New",bytes:512,new_revision:"abc"}]}],levels:1,bytes:512,new_packages:1,new_bytes:512,reused:0},warnings:["Fixture warning"]};
  const model={config:{path:"/test/content",branch:"main"},repo:{path:"/test/content",branch:"main",head:"a".repeat(40),dirty:false},worlds:[{name:"World",levels:1,committed:0,status:"Draft"}],history:[{commit:"b".repeat(40),date:"2027-01-02T00:00:00Z",message:"Initial catalog"}],review:null,pending:null};
  const calls=[];
  const context={Node:Element,document:{getElementById:el,createElement:tag=>new Element(tag),body:new Element()},state:{busy:false,mode:"edit"},drag:null,dirty:()=>false,confirm:()=>true,Date,
    api:async(route,body)=>{calls.push({route,body});if(route==="/api/publishing")return model;if(route==="/api/bootstrap")return {registry:{version:"registry-token"}};
      if(route==="/api/publishing/review")model.review=review;
      if(route==="/api/publishing/rollback")model.review={...review,rollback:body.commit};
      if(route==="/api/publishing/publish"){model.review=null;model.pending={commit:"c".repeat(40)};}
      if(route==="/api/publishing/retry")model.pending=null;
      return {ok:true,message:"Done"};
    }};
  vm.createContext(context);vm.runInContext(fs.readFileSync(path.join(dir,"publishing_ui.js"),"utf8"),context);
  const tick=()=>new Promise(r=>setImmediate(r));
  return {el,model,calls,context,tick,review};
}
test("publishing view, reviewed release confirmation, pending retry and history",async()=>{
  const {el,model,calls,context,tick}=setup();
  context.PublishingUI.open();await tick();
  assert.equal(el("publishingView").hidden,false);
  assert.equal(el("editorView").hidden,true);
  assert.equal(el("publishingBuild").disabled,false);
  assert.equal(el("publishingPublish").disabled,true);
  await el("publishingBuild").onclick();
  assert.equal(calls.find(x=>x.route.endsWith("/review")).body.registry_version,"registry-token");
  assert.equal(el("publishingReview").hidden,false);
  assert.equal(el("publishingPublish").disabled,true);
  el("publishingConfirm").checked=true;el("publishingConfirm").onchange();
  assert.equal(el("publishingPublish").disabled,false);
  el("publishingPublish").onclick();await tick();
  assert.equal(calls.find(x=>x.route.endsWith("/publish")).body.confirm_token,"draft-token");
  assert.equal(el("publishingPending").hidden,false);
  assert.equal(el("publishingBuild").disabled,true);
  el("publishingRetry").onclick();await tick();
  assert.equal(calls.find(x=>x.route.endsWith("/retry")).body.confirm_commit,"c".repeat(40));
  assert.equal(el("publishingPending").hidden,true);
  await el("publishingHistory").querySelectorAll("button")[0].onclick();
  assert.equal(model.review.rollback,"b".repeat(40));
  assert.match(el("publishingReviewTitle").textContent,/Rollback review/);
});
test("stale draft, dirty checkout, and disconnected release are blocked",async()=>{
  const {el,model,context,tick,review}=setup();
  model.review=review;model.review_stale=true;
  context.PublishingUI.open();await tick();
  assert.equal(el("publishingConfirm").disabled,true);
  assert.equal(el("publishingPublish").disabled,true);
  model.review_stale=false;model.repo.dirty=true;
  await el("publishingRefresh").onclick();
  assert.equal(el("publishingBuild").disabled,true);
  assert.equal(el("publishingConfirm").disabled,true);
  model.repo=null;
  await el("publishingRefresh").onclick();
  assert.equal(el("publishingBuild").disabled,true);
  assert.equal(el("publishingConnect").disabled,false);
});
