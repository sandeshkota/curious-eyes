"use strict";
const $=id=>document.getElementById(id), canvas=$("canvas"), ctx=canvas.getContext("2d");
const state={boot:null,data:null,path:null,version:null,saved:null,category:"",selected:null,point:-1,tab:"background",mode:"edit",hitEdit:false,polygon:null,found:new Set(),undo:[],redo:[],busy:false,orientation:"scene",previewData:null,previewLayout:{},placing:null,duplicating:null,qualityAlternates:false};
const view={scale:1,x:0,y:0}, images=new Map();
let drag=null, pendingDraw=false, space=false, fitPending=false;
const groupOpen=new Map(), assetSelection=new Set(), decorationSelection=new Set(), lockedDecorations=new Set(), maskCache=new Map();
const activeSelection=()=>state.tab==="decoration"?decorationSelection:assetSelection;
const PREF_KEY="curious-eyes.editor.panels.v1";
let prefs=EditorFeatures.preferences(), draftPrefs=null;
try{prefs=EditorFeatures.preferences(JSON.parse(localStorage.getItem(PREF_KEY)));}catch{}
function applyPanelOrder(){
  for(const [side,keys] of Object.entries(prefs.order))
    for(const d of document.querySelectorAll("."+side+" details[data-group]")){
      const index=keys.indexOf(d.dataset.group);
      if(index>=0)d.style.order=index;
    }
  for(const d of document.querySelectorAll("details[data-group]"))
    if(["levelBrowser","assetBrowser","qualityPanel","targetsGroup","decorationsGroup"].includes(d.id)&&!d.dataset.initialized){
      d.open=EditorFeatures.defaultOpen(prefs,d.dataset.group);d.dataset.initialized="true";
    }
}
function resetOpenStates(){
  groupOpen.clear();
  for(const d of document.querySelectorAll("details[data-group]"))d.open=EditorFeatures.defaultOpen(prefs,d.dataset.group);
}

let moveContext=null, binContext=null, qualityText="";
const assetURL=p=>"/api/asset?path="+encodeURIComponent(p);
const textName=p=>p.split("/").at(-1).replace(/\.[^.]+$/,"").replace(/_/g," ");
const displayData=()=>state.mode==="preview"&&state.previewData?state.previewData:state.data;
const selected=()=>state.data?.targets.find(t=>t.id===state.selected);
const decorations=()=>state.data?.decorations||[];
const selectedDecoration=()=>decorations().find(d=>d.id===state.selected);
const selectedItem=()=>selected()||selectedDecoration();
const allItems=()=>[...(state.data?.targets||[]),...decorations()];
const isDecoration=t=>!!t&&!t.hitbox;
const itemName=t=>t.name||textName(t.sprite?.path||t.id);

const serialized=()=>JSON.stringify(state.data);
const dirty=()=>state.data&&serialized()!==state.saved;
function status(msg,type=""){ $("status").textContent=msg; $("status").className="status "+type; }
async function api(path,body){
  const options=body===undefined?{}:{method:"POST",headers:{"Content-Type":"application/json"},body:JSON.stringify(body)};
  const res=await fetch(path,options), data=await res.json();
  if(!res.ok)throw Error([data.message,...(data.errors||[])].join("\n"));
  return data;
}
async function busy(action){
  if(state.busy)return;
  state.busy=true;refreshButtons();
  try{await action();}catch(e){status(e.message,"error");}
  finally{state.busy=false;renderAll();}
}
function registeredCategory(path=state.path){
  if(!path)return null;
  return state.boot?.registry.data.categories.find(c=>c.levels.some(l=>l.path===path))||null;
}
function syncCategory(){
  const registered=registeredCategory();
  if(registered)state.category=registered.id;
  else if(!state.boot.registry.data.categories.some(c=>c.id===state.category))state.category=state.boot.registry.data.categories[0]?.id||"";
}
function confirmLeave(){return !dirty()||confirm("Discard unsaved changes to this level?");}
function snapshot(label="Edit level"){return {data:G.clone(state.data),selected:state.selected,label};}
function record(before){
  if(JSON.stringify(before.data)!==serialized()){
    if(before.label==="Edit level"){
      const prior=before.data.targets,now=state.data.targets;
      const a=prior.find(t=>t.id===before.selected),b=now.find(t=>t.id===state.selected);
      if(now.length>prior.length)before.label="Add "+(b?.name||"target");
      else if(now.length<prior.length)before.label="Delete "+(a?.name||"target");
      else if(JSON.stringify(prior)!==JSON.stringify(now))before.label="Edit "+(b?.name||a?.name||"targets");
      else before.label="Edit level settings";
    }
    state.undo.push(before);if(state.undo.length>100)state.undo.shift();state.redo=[];
  }
}
function modify(fn,label="Edit level"){if(!state.data||state.mode!=="edit"||state.busy)return;const before=snapshot(label);fn();record(before);renderAll();}
function history(from,to){
  if(!state[from].length||state.mode!=="edit"||state.busy)return;
  const s=state[from].pop();state[to].push(snapshot(s.label));state.data=s.data;state.selected=s.selected;state.placing=null;state.duplicating=null;state.hitEdit=false;state.point=-1;state.polygon=null;renderAll();status((from==="undo"?"Undid: ":"Redid: ")+s.label,"good");
}
function reset(data,path=null,version=null){
  state.data=data;state.path=path;state.version=version;state.saved=path?serialized():null;
  state.selected=null;state.placing=null;state.duplicating=null;state.previewData=null;state.previewLayout={};state.point=-1;state.undo=[];state.redo=[];state.found.clear();state.mode="edit";state.hitEdit=false;state.polygon=null;
  state.category=registeredCategory(path)?.id||state.boot.registry.data.categories[0]?.id||"";
  assetSelection.clear();decorationSelection.clear();lockedDecorations.clear();
  renderAll();requestFit();
}
function nextId(){
  const used=new Set([...state.boot.levels.map(l=>l.id),...(state.boot.bin||[]).map(l=>l.id),...(state.boot.retired_ids||[]),...state.boot.registry.data.categories.flatMap(c=>c.levels.map(l=>l.id)),state.data?.id]);
  let n=1;while(used.has("level_"+String(n).padStart(3,"0")))n++;
  return "level_"+String(n).padStart(3,"0");
}
function newLevel(){
  const id=nextId(), c=state.boot.config;
  const data={schema_version:1,id,level_number:Number(id.split("_").at(-1)),name:"New level",difficulty:c.default_difficulty||"explorer",scene_size:G.clone(c.default_scene_size),background:null,targets:[]};
  if(c.default_hint_limit!==null&&c.default_hint_limit!==undefined)data.hint_limit=c.default_hint_limit;
  reset(data);status("Choose a background and add targets.");
}
function duplicateLevel(){
  const data=G.clone(state.data), id=nextId();
  data.id=id;data.name+=" (copy)";data.level_number=Number(id.split("_").at(-1));
  reset(data);status("Duplicated as a new, unregistered level.");
}
function image(path){
  if(!path)return null;
  if(!images.has(path)){
    const img=new Image();img.onload=()=>{draw();if(state.data&&!drag&&$("qualityPanel").open)renderQuality();};img.onerror=()=>{status("Could not load image: "+path,"error");draw();};img.src=assetURL(path);images.set(path,img);
  }
  return images.get(path);
}
function ready(img){return img&&img.complete&&img.naturalWidth>0;}
async function requireImage(path){
  const img=image(path);
  if(!ready(img))await img.decode();
  return img;
}
function spriteSize(t){
  if(!t.sprite)return null;
  const img=image(t.sprite.path);
  const w=t.sprite.width??img?.naturalWidth??1,h=t.sprite.height??img?.naturalHeight??1;
  return ready(img)?G.fit(w,h,img.naturalWidth,img.naturalHeight):{width:w||120,height:h||120};
}
function makeObject(path,img,p,targets){
  const max=state.boot.config.default_sprite_size,d=G.fit(max,max,img.naturalWidth,img.naturalHeight);
  const s=state.data.scene_size,base=path.split("/").at(-1).replace(/\.[^.]+$/,"");
  const t={id:Quality.uniqueId(targets,base),name:textName(path).replace(/\b\w/g,c=>c.toUpperCase()).replace(/ \d+$/,""),position:G.position(p||{x:s.width/2,y:s.height/2},s),color:"#78A38B",sprite:{path,width:G.round(d.width),height:G.round(d.height)},hitbox:G.fromBounds("rectangle",d.width/2,d.height/2)};
  try{t.hitbox=autoHitbox(t,"rectangle");}catch{}
  return t;
}
function rotateSelected(angle){
  const t=selectedItem();if(!t||lockedDecorations.has(t.id)||!Number.isFinite(angle)||state.busy||state.mode!=="edit"||drag)return;
  modify(()=>{const v=EditorFeatures.wrapAngle(angle);if(v===0)delete t.rotation_degrees;else t.rotation_degrees=v;},"Rotate "+itemName(t));
}
function placeRandomly(){
  if(state.tab==="decoration")return placeRandomDecorations();
  if(!state.data?.background||!assetSelection.size||state.mode!=="edit"||state.busy||drag)return;
  busy(async()=>{
    const data=state.data, paths=[...assetSelection], pending=[];
    if(data.randomization?.enabled&&data.targets.length+paths.length>100)throw Error("Randomized target pools support at most 100 objects.");
    status("Finding clear hiding spots…");
    // Decode existing sprites too, for legacy objects with implicit dimensions.
    await Promise.all([...new Set([...paths,...data.targets.map(t=>t.sprite?.path).filter(Boolean)])].map(requireImage));
    for(const path of paths)pending.push(makeObject(path,image(path),null,[...allItems(),...pending]));
    const placed=EditorFeatures.randomPlacement(data.targets,pending,data.scene_size,Quality,Math.random,spriteSize);
    if(!placed)throw Error("Not enough clear space for all selected objects. Try fewer objects or smaller sprites. No objects were added.");
    const before=snapshot("Place "+placed.length+" random object"+(placed.length===1?"":"s"));
    data.targets.push(...placed);state.selected=placed.at(-1).id;state.point=-1;state.hitEdit=false;state.polygon=null;state.placing=null;state.duplicating=null;
    assetSelection.clear();record(before);status("Placed "+placed.length+" non-overlapping object"+(placed.length===1?"":"s")+". Undo removes the whole batch.","good");
  });
}
function beginDuplicate(){
  const t=selected();if(!t||state.busy||state.mode!=="edit")return;
  state.duplicating=state.duplicating===t.id?null:t.id;
  state.placing=null;state.polygon=null;state.hitEdit=false;state.point=-1;
  renderAll();status(state.duplicating?"Click a position for the duplicate. Escape cancels.":"Duplicate cancelled.");
}
function duplicateHere(t,p){
  const data=state.data,copy=Quality.duplicateAt(t,allItems(),data.scene_size,p);
  const box=Quality.rect(copy,data.scene_size,{},spriteSize(t));
  if(Quality.outside(box,data.scene_size)){
    status("Choose a position with the entire object inside the scene.","error");return;
  }
  const collision=data.targets.some(other=>Quality.intersects(box,Quality.rect(other,data.scene_size,{},spriteSize(other))));
  if(collision){status("This spot overlaps another object's original position. Choose another spot.","error");return;}
  modify(()=>{data.targets.push(copy);state.selected=copy.id;state.duplicating=null;state.point=-1;},"Duplicate "+t.name);
  status("Duplicated "+t.name+". Alternative spots start empty. Change the name or sprite if this should be a different object.","good");
}
async function addObject(path,p){
  if(!state.data||state.mode!=="edit"||state.busy)return;
  const data=state.data;
  try{
    const img=await requireImage(path);
    if(data!==state.data||state.busy||state.mode!=="edit")return;
    const t=makeObject(path,img,p,allItems());
    modify(()=>{state.data.targets.push(t);state.selected=t.id;state.point=-1;state.duplicating=null;state.placing=null;});
  }catch(e){status("Could not add object: "+e.message,"error");}
}
function makeDecoration(path,img,p,items,layer=$("newDecorationLayer").value){
  const max=state.boot.config.default_sprite_size*1.5,d=G.fit(max,max,img.naturalWidth,img.naturalHeight);
  const s=state.data.scene_size,base=path.split("/").at(-1).replace(/\.[^.]+$/,"");
  const order=Math.max(-1,...items.filter(v=>isDecoration(v)&&v.layer===layer).map(v=>v.draw_order??0))+1;
  return {id:Quality.uniqueId(items,"decor_"+base),position:G.position(p||{x:s.width/2,y:s.height/2},s),sprite:{path,width:G.round(d.width),height:G.round(d.height)},layer,opacity:1,draw_order:order};
}
async function addDecoration(path,p){
  if(!state.data||state.mode!=="edit"||state.busy)return;
  if(decorations().length>=DecorationModel.MAX_DECORATIONS){status("Maximum 80 decorations per level.","error");return;}
  const data=state.data;
  try{
    const img=await requireImage(path);
    if(data!==state.data||state.busy||state.mode!=="edit")return;
    const d=makeDecoration(path,img,p,allItems());
    modify(()=>{(data.decorations??=[]).push(d);state.selected=d.id;state.point=-1;state.hitEdit=false;state.polygon=null;state.placing=null;state.duplicating=null;},"Add decoration "+itemName(d));
    openDecorationList();
  }catch(e){status("Could not add decoration: "+e.message,"error");}
}
function openDecorationList(){
  $("decorationsGroup").open=true;
  for(const el of $("decorationInspector").querySelectorAll("details"))el.open=true;
}
function placeRandomDecorations(){
  if(!state.data?.background||!decorationSelection.size||state.busy||state.mode!=="edit"||drag)return;
  busy(async()=>{
    const data=state.data,paths=[...decorationSelection],pending=[];
    if(decorations().length+paths.length>DecorationModel.MAX_DECORATIONS)throw Error("Maximum 80 decorations per level.");
    await Promise.all([...new Set([...paths,...decorations().map(d=>d.sprite.path)])].map(requireImage));
    for(const path of paths)pending.push(makeDecoration(path,image(path),null,[...allItems(),...pending]));
    const placed=EditorFeatures.randomPlacement(decorations().map(d=>DecorationModel.asPlacement({...d,sprite:{...d.sprite,...spriteSize(d)}})),pending.map(DecorationModel.asPlacement),data.scene_size,Quality,Math.random,spriteSize);
    if(!placed)throw Error("Not enough space for the selected decorations; none added.");
    const before=snapshot("Place "+placed.length+" random decorations");
    for(const d of placed)delete d.hitbox;
    (data.decorations??=[]).push(...placed);state.selected=placed.at(-1).id;state.hitEdit=false;state.polygon=null;state.placing=null;state.duplicating=null;state.point=-1;
    decorationSelection.clear();$("decorationsGroup").open=true;groupOpen.set("inspector:decoration",true);record(before);status("Placed "+placed.length+" decorations. They may overlap targets; review visibility in Quality & statistics.","good");
  });
}
function decorationMask(d){
  const img=image(d.sprite.path),size=spriteSize(d);
  if(!ready(img)||!size)return null;
  if(!maskCache.has(img)){
    const dims=G.fit(DecorationModel.MASK_EDGE,DecorationModel.MASK_EDGE,img.naturalWidth,img.naturalHeight),c=document.createElement("canvas");
    c.width=Math.max(1,Math.round(dims.width));c.height=Math.max(1,Math.round(dims.height));
    const cx=c.getContext("2d",{willReadFrequently:true});cx.drawImage(img,0,0,c.width,c.height);
    maskCache.set(img,{data:cx.getImageData(0,0,c.width,c.height).data,w:c.width,h:c.height});
  }
  return {...maskCache.get(img),...size};
}
function foregroundRows(data){
  const rows=[];
  for(const d of DecorationModel.ordered(data,"foreground")){
    if((d.opacity??1)<=0)continue;
    const mask=decorationMask(d);if(!mask)return null;
    rows.push({d,mask});
  }
  return rows;
}
function targetsVisible(){return EditorModel.layerVisibility($("layerView").value,state.mode==="preview",$("showDecorations").checked).targets;}
function decorationsVisible(){return EditorModel.layerVisibility($("layerView").value,state.mode==="preview",$("showDecorations").checked).decorations;}
function drawDecorations(data,layer,preview){
  if(!decorationsVisible())return;
  for(const d of DecorationModel.ordered(data,layer)){
    const im=image(d.sprite.path),dim=spriteSize(d);if(!ready(im)||!dim)continue;
    const c=G.center(d,data.scene_size);ctx.save();ctx.translate(c.x,c.y);ctx.rotate((d.rotation_degrees??0)*Math.PI/180);ctx.globalAlpha=d.opacity??1;
    ctx.drawImage(im,-dim.width/2,-dim.height/2,dim.width,dim.height);ctx.restore();
  }
}
function renderDecorations(){
  const root=$("decorationsList");root.replaceChildren();if(!state.data)return;
  $("decorationCount").textContent=decorations().length+" / "+DecorationModel.MAX_DECORATIONS;
  for(const layer of ["foreground","background"]){
    const list=DecorationModel.ordered(state.data,layer);root.append(node("h4","decoration-heading",layer==="foreground"?"Foreground":"Background"));
    if(!list.length)root.append(node("p","help","None"));
    for(const d of list){
      const b=button("",()=>{selectTarget(d.id);openDecorationList();},"target-row"+(state.selected===d.id?" active":""));
      const i=node("img");i.src=assetURL(d.sprite.path);i.alt="";b.append(i,node("span","",itemName(d)),node("small","",lockedDecorations.has(d.id)?"Locked":"Decoration"));b.disabled=state.mode==="preview"||state.busy;root.append(b);
    }
  }
}
function reorderDecoration(d,direction){
  modify(()=>{const list=DecorationModel.ordered(state.data,d.layer??"foreground"),i=list.indexOf(d),j=i+direction;if(j<0||j>=list.length)return;[list[i],list[j]]=[list[j],list[i]];list.forEach((v,index)=>v.draw_order=index);},"Reorder decoration");
}
function deleteDecoration(){
  const d=selectedDecoration();if(!d||lockedDecorations.has(d.id))return;
  modify(()=>{state.data.decorations=decorations().filter(v=>v!==d);state.selected=null;},"Delete decoration "+itemName(d));
}
function renderDecorationInspector(){
  const root=$("decorationInspector");clearGroup(root);const d=selectedDecoration();if(!d||state.mode==="preview")return;
  const body=group(root,"inspector:decoration","Selected decoration"),grid=node("div","fields");body.append(grid,node("p","help",itemName(d)+" · Not a selectable game object"));
  const locked=lockedDecorations.has(d.id);
  const set=(key,v)=>modify(()=>d[key]=v,"Edit decoration "+itemName(d));
  field(grid,"Layer",d.layer??"foreground",v=>modify(()=>{d.layer=v;d.draw_order=Math.max(-1,...decorations().filter(x=>x!==d&&x.layer===v).map(x=>x.draw_order??0))+1;},"Change decoration layer"),{options:["foreground","background"],wide:true,disabled:locked});
  const c=G.center(d,state.data.scene_size);
  for(const axis of ["x","y"])field(grid,axis.toUpperCase()+" (scene px)",G.round(c[axis]),v=>modify(()=>{const p=G.center(d,state.data.scene_size);p[axis]=v;d.position=G.position(p,state.data.scene_size);},"Move decoration"),{type:"number",min:0,max:state.data.scene_size[axis==="x"?"width":"height"],step:"any",disabled:locked});
  for(const dim of ["width","height"])field(grid,"Sprite "+dim,d.sprite[dim]??spriteSize(d)[dim],v=>modify(()=>{const old=spriteSize(d),f=v/(d.sprite[dim]??old[dim]);d.sprite.width=G.round((d.sprite.width??old.width)*f);d.sprite.height=G.round((d.sprite.height??old.height)*f);},"Resize decoration"),{type:"number",min:.01,step:"any",disabled:locked});
  field(grid,"Rotation (°)",d.rotation_degrees??0,rotateSelected,{type:"number",min:-180,max:180,step:"any",disabled:locked});
  field(grid,"Opacity (%)",Math.round((d.opacity??1)*100),v=>set("opacity",v/100),{type:"number",min:0,max:100,step:"any",disabled:locked});
  const buttons=node("div","buttons"),lock=button(locked?"Unlock":"Lock",()=>{if(locked)lockedDecorations.delete(d.id);else lockedDecorations.add(d.id);renderAll();});
  const forward=button("Bring forward",()=>reorderDecoration(d,1)),back=button("Send backward",()=>reorderDecoration(d,-1)),dup=button("Duplicate",()=>{
    if(decorations().length>=DecorationModel.MAX_DECORATIONS){status("Maximum 80 decorations per level.","error");return;}
    const copy=G.clone(d),center=G.center(d,state.data.scene_size);copy.id=Quality.uniqueId(allItems(),d.id);copy.position=G.position({x:center.x+20,y:center.y+20},state.data.scene_size);
    modify(()=>{decorations().push(copy);state.selected=copy.id;},"Duplicate decoration "+itemName(d));
  }),del=button("Delete",deleteDecoration,"danger");
  for(const b of [forward,back,dup,del])b.disabled=locked||state.busy;
  buttons.append(lock,forward,back,dup,del);body.append(buttons);
  body.append(node("p","help","Lock protects this decoration during this editor session. Uncheck Decorations above the canvas to work on covered targets."));
}
$("qualityPanel").addEventListener("toggle",()=>{if($("qualityPanel").open&&state.data)renderQuality();});
function renderVisibility(root){
  if(!$("qualityPanel").open||!decorations().some(d=>(d.layer??"foreground")==="foreground"))return;
  root.append(node("h3","","Target visibility"));
  const rows=foregroundRows(state.data);
  if(rows===null){root.append(node("p","help","Loading decoration images…"));return;}
  const raw=state.boot.config.quality?.min_visible_fraction,minimum=prefs.visibilityWarningPercent!==null?prefs.visibilityWarningPercent/100:Number.isFinite(raw)&&raw>=0&&raw<=1?raw:.3;
  root.append(node("p","help","Estimated visible selectable artwork / hitbox area • warning below "+Math.round(minimum*100)+"% (not a visibility guarantee)."));
  for(const t of state.data.targets){
    const slots=[DecorationModel.original(t),...(t.placements||[])];
    slots.forEach((slot,i)=>{
      const targetMask=t.sprite?decorationMask(t):null;
      const v=DecorationModel.visibility(t,slot,state.data.scene_size,rows,G,EditorFeatures,targetMask);
      const b=button(t.name+(i?" · spot "+(i+1):"")+" · "+Math.round(v*100)+"% visible",()=>selectTarget(t.id),v<minimum?"quality-warning quality-issue":"quality-issue");
      b.disabled=state.mode==="preview"||state.busy;root.append(b);
    });
  }
}
async function setBackground(path){
  if(!state.data||state.mode!=="edit"||state.busy)return;
  const data=state.data;
  try{
    const img=await requireImage(path);
    if(data!==state.data||state.busy||state.mode!=="edit")return;
    const sameRatio=Math.abs(data.scene_size.width/data.scene_size.height-img.naturalWidth/img.naturalHeight)<=.001;
    if(!sameRatio&&allItems().length&&!confirm("Use the new background dimensions? Target centers remain normalized; sprite and hitbox sizes stay in native pixels."))return;
    modify(()=>{data.background=path;if(!sameRatio||!allItems().length)data.scene_size={width:img.naturalWidth,height:img.naturalHeight};});
    requestFit();
  }catch(e){status(e.message,"error");}
}
function alphaData(t){
  const img=image(t.sprite?.path);if(!ready(img))throw Error("Sprite image is not loaded");
  const dims=G.fit(512,512,img.naturalWidth,img.naturalHeight), c=document.createElement("canvas");
  c.width=Math.max(1,Math.round(dims.width));c.height=Math.max(1,Math.round(dims.height));
  const cctx=c.getContext("2d",{willReadFrequently:true});cctx.drawImage(img,0,0,c.width,c.height);
  return [cctx.getImageData(0,0,c.width,c.height).data,c.width,c.height,spriteSize(t)];
}
function autoHitbox(t,type){return G.alphaHitbox(type,...alphaData(t));}
function suggest(t){return Quality.suggestHitbox(...alphaData(t));}
function button(label,fn,cls=""){const b=document.createElement("button");b.textContent=label;b.className=cls;b.onclick=fn;return b;}
function node(tag,cls="",txt=""){const e=document.createElement(tag);if(cls)e.className=cls;if(txt)e.textContent=txt;return e;}
// Keep disclosure state across every inspector/canvas redraw.
function group(parent,key,title,defaultOpen=true,count=null){
  const d=node("details","panel-group");d.dataset.group=key;
  d.open=groupOpen.get(key)??(EditorFeatures.defaultOpen(prefs,key)||(key.startsWith("asset:")&&key.includes(":search:")));
  const summary=node("summary","",title);
  if(count!==null)summary.append(node("span","group-count",String(count)));
  d.append(summary);
  const body=node("div","group-content");d.append(body);parent.append(d);
  d.addEventListener("toggle",()=>{if(d.isConnected)groupOpen.set(key,d.open);});
  return body;
}
function rememberGroups(parent){
  for(const d of parent.querySelectorAll("details[data-group]"))groupOpen.set(d.dataset.group,d.open);
}
function clearGroup(parent){rememberGroups(parent);parent.replaceChildren();}
function field(parent,label,value,change,opts={}){
  const wrap=node("label",opts.wide?"wide":"",label);
  let input;
  if(opts.options){input=node("select");for(const item of opts.options){const o=node("option","",typeof item==="string"?item:item.label);o.value=typeof item==="string"?item:item.value;input.append(o);}}
  else{input=node("input");input.type=opts.type||"text";if(opts.step)input.step=opts.step;if(opts.min!==undefined)input.min=opts.min;if(opts.max!==undefined)input.max=opts.max;}
  input.value=value??"";input.disabled=!!opts.disabled||state.mode==="preview"||state.busy;
  input.onchange=()=>{
    let v=input.value;
    if(opts.type==="number"){if(v===""&&opts.optional)v=null;else {v=Number(v);if(!Number.isFinite(v)||(opts.min!==undefined&&v<opts.min)||(opts.max!==undefined&&v>opts.max)||(opts.step==="1"&&!Number.isInteger(v))||input.value===""){status("Invalid "+label,"error");renderAll();return;}}}
    change(v);
  };
  wrap.append(input);parent.append(wrap);return input;
}
function renderMetadata(){
  const root=$("metadata");clearGroup(root);if(!state.data)return;
  const data=state.data, details=group(root,"inspector:level","Level details"), grid=node("div","fields");details.append(grid);
  const set=(key,value)=>modify(()=>data[key]=value);
  field(grid,"Level ID",data.id,v=>set("id",v.trim()),{wide:true,disabled:!!state.path});
  field(grid,"Name",data.name,v=>set("name",v),{wide:true});
  field(grid,"Level number",data.level_number,v=>set("level_number",v),{type:"number",min:1,step:"1"});
  const profiles=state.boot.difficulty_profiles||{}, canonical=Object.keys(profiles).length?Object.keys(profiles):["relaxed","explorer","expert"];
  field(grid,"Original difficulty defaults",data.difficulty,v=>set("difficulty",v),{options:[...new Set([...canonical,...state.boot.config.difficulties,data.difficulty])].map(v=>({value:v,label:profiles[v]?.label||({relaxed:"Relaxed",explorer:"Explorer",expert:"Expert"})[v]||v+" (classic)"}))});
  const profile=profiles[String(data.difficulty).toLowerCase()];
  details.append(node("p","help",profile?"Recommended: "+profile.recommended_min+"–"+profile.recommended_max+" objects · Default hints: "+profile.hints+" · Adaptive target: "+profile.touch_target+" px":"Original mode uses these defaults; explicit player difficulty settings override the hint and touch rules."));
  const current=registeredCategory();
  if(current){
    const entry=current.levels.find(l=>l.path===state.path);
    details.append(node("p","category-value","Category: "+current.name+(current.enabled===false?" (disabled)":"")+(entry.enabled===false?" · Level disabled":"")));
    const toggle=button(entry.enabled===false?"Enable level":"Disable level",()=>setLevelEnabled(current.id,entry),"full-width");
    toggle.disabled=state.busy||dirty()||state.mode!=="edit";
    details.append(toggle);
  }else{
    field(grid,"Category (for registration)",state.category,v=>state.category=v,{wide:true,options:state.boot.registry.data.categories.map(c=>({value:c.id,label:c.name+(c.enabled===false?" (disabled)":"")}))});
    details.append(node("p","help","Not registered yet."));
  }
  if(state.path){
    const remove=button("Move to Bin",()=>openTrashDialog(),"danger bin-action");
    remove.disabled=state.busy||dirty()||state.mode!=="edit";
    remove.title=dirty()?"Save changes first":"Remove this saved level from the game and keep a recoverable copy";
    details.append(remove);
  }
  const replay=group(root,"inspector:replay","Replay randomization",false);
  field(replay,"Randomize each new game",data.randomization?.enabled?"on":"off",v=>modify(()=>{data.randomization={...data.randomization,enabled:v==="on"};}),{wide:true,options:[{value:"off",label:"Off — original arrangement"},{value:"on",label:"On — authored hiding spots"}]});
  if(data.randomization?.enabled){
    field(replay,"Objects per game (blank = all)",data.randomization.target_count,v=>modify(()=>{if(v===null)delete data.randomization.target_count;else data.randomization.target_count=v;}),{type:"number",min:1,max:Math.max(1,data.targets.length),step:"1",optional:true,wide:true});
    replay.append(node("p","help",data.targets.length+" objects in pool · "+data.targets.reduce((n,t)=>n+1+(t.placements?.length||0),0)+" candidate spots. Select objects to add alternatives. Preview uses the real game layout solver."));
  }
  const scene=group(root,"inspector:scene","Scene & background"), sceneGrid=node("div","fields");scene.append(sceneGrid);
  field(sceneGrid,"Scene width",data.scene_size.width,v=>modify(()=>data.scene_size.width=v),{type:"number",min:1,step:"any"});
  field(sceneGrid,"Scene height",data.scene_size.height,v=>modify(()=>data.scene_size.height=v),{type:"number",min:1,step:"any"});
  scene.append(node("p","help",data.background?"Background: "+textName(data.background):"No background selected."));
  if(data.background){const b=button("Remove background",()=>modify(()=>data.background=null));b.disabled=state.mode==="preview"||state.busy;scene.append(b);}
  const hints=group(root,"inspector:hints","Hints",false);
  field(hints,"Hint limit (blank = profile default)",data.hint_limit,v=>modify(()=>{if(v===null)delete data.hint_limit;else data.hint_limit=v;}),{wide:true,type:"number",min:0,max:20,step:"1",optional:true});
  const touch=group(root,"inspector:touch","Adaptive touch overrides",false);
  for(const [key,label,min,max] of [["touch_target","Minimum target size (screen px)",24,96],["touch_padding","Maximum padding (screen px)",0,48]]){
    field(touch,label,data[key],v=>modify(()=>{if(v===null)delete data[key];else data[key]=v;}),{wide:true,type:"number",min,max,step:"any",optional:true});
  }
  touch.append(node("p","help","Leave blank to inherit the selected profile. The player's adaptive touch switch still takes priority. Preview uses exact hitboxes."));
}
function renderTargets(){
  const root=$("objects");root.replaceChildren();
  if(!state.data)return;
  const targets=displayData().targets;
  $("count").textContent=state.mode==="preview"?state.found.size+"/"+targets.length+" found":targets.length+" / "+(state.boot.difficulty_profiles?.[String(state.data.difficulty).toLowerCase()]?.recommended_min!=null?state.boot.difficulty_profiles[String(state.data.difficulty).toLowerCase()].recommended_min+"–"+state.boot.difficulty_profiles[String(state.data.difficulty).toLowerCase()].recommended_max:state.boot.config.expected_target_count);
  if(!targets.length)root.append(node("p","help","  No targets yet"));
  for(const t of targets){
    const b=button("",()=>{selectTarget(t.id);},"target-row"+(state.selected===t.id?" active":""));
    if(t.sprite){const i=node("img");i.src=assetURL(t.sprite.path);i.alt="";b.append(i);}
    b.append(node("span","",t.name),node("small","",state.found.has(t.id)?"Found":t.hitbox.type));b.disabled=state.mode==="preview";root.append(b);
  }
}
function selectTarget(id){state.placing=null;state.duplicating=null;state.hitEdit=false;state.selected=id;state.point=-1;state.polygon=null;renderAll();}
function renderInspector(){
  const root=$("targetInspector");clearGroup(root);const t=selected();if(!t||state.mode==="preview")return;
  const targetGroup=group(root,"inspector:target","Selected target"), grid=node("div","fields");targetGroup.append(grid);
  field(grid,"Target ID",t.id,v=>{
    v=v.trim();if(!v||allItems().some(o=>o!==t&&o.id===v)){status("Target ID must be nonempty and unique.","error");renderAll();return;}
    modify(()=>{t.id=v;state.selected=v;});
  },{wide:true});
  field(grid,"Name",t.name,v=>modify(()=>t.name=v),{wide:true});
  field(grid,"Rotation (°)",t.rotation_degrees??0,rotateSelected,{type:"number",min:-180,max:180,step:"any",wide:true});
  const c=G.center(t,state.data.scene_size);
  for(const axis of ["x","y"])field(grid,axis.toUpperCase()+" (scene px)",G.round(c[axis]),v=>modify(()=>{const p=G.center(t,state.data.scene_size);p[axis]=v;t.position=G.position(p,state.data.scene_size);}),{type:"number",min:0,max:state.data.scene_size[axis==="x"?"width":"height"],step:"any"});
  const spriteGroup=group(root,"inspector:sprite","Sprite"), spriteGrid=node("div","fields");spriteGroup.append(spriteGrid);
  if(t.sprite){
    for(const dim of ["width","height"])field(spriteGrid,"Sprite "+dim,t.sprite[dim]??image(t.sprite.path)?.[dim==="width"?"naturalWidth":"naturalHeight"],v=>modify(()=>{
      const old=spriteSize(t), f=v/(t.sprite[dim]??old[dim]);
      t.sprite.width=G.round((t.sprite.width??old.width)*f);t.sprite.height=G.round((t.sprite.height??old.height)*f);t.hitbox=G.scaleHitbox(t.hitbox,f);
    }),{type:"number",min:.01,step:"any"});
    spriteGroup.append(node("p","help","Sprite proportions and hitbox scale together."));
    field(spriteGrid,"Sprite asset",t.sprite.path,async path=>{
      try{
        const img=await requireImage(path);
        if(selected()!==t||state.busy||state.mode!=="edit")return;
        const old=spriteSize(t), d=G.fit(old.width,old.height,img.naturalWidth,img.naturalHeight);
        modify(()=>{t.sprite.path=path;t.sprite.width=G.round(d.width);t.sprite.height=G.round(d.height);});
        status("Sprite replaced. Review the hitbox or use Auto-fit visible pixels.");
      }catch(e){status(e.message,"error");renderAll();}
    },{wide:true,options:[...new Set([t.sprite.path,...state.boot.assets.object])].map(p=>({value:p,label:p.replace(/^res:\/\//,"")}))});
  }else field(spriteGrid,"Fallback color",t.color,v=>modify(()=>t.color=v),{wide:true});
  const tools=node("div","buttons");targetGroup.append(tools);
  tools.append(button(state.duplicating===t.id?"Cancel duplicate":"Duplicate on canvas",beginDuplicate,state.duplicating===t.id?"active":""),
    button("Forward",()=>modify(()=>{const a=state.data.targets,i=a.indexOf(t);if(i<a.length-1)[a[i],a[i+1]]=[a[i+1],a[i]];})),
    button("Backward",()=>modify(()=>{const a=state.data.targets,i=a.indexOf(t);if(i>0)[a[i],a[i-1]]=[a[i-1],a[i]];})),
    button("Delete",deleteTarget,"danger"));
  const estimate=Quality.difficulty(t,state.data.scene_size,state.boot.config.quality,spriteSize(t));
  targetGroup.append(node("p","help "+(estimate.level==="small"?"quality-warning":""),"Phone estimate: "+estimate.visualPx+" px visual · "+estimate.hitPx+" px hitbox · "+({small:"Small",balanced:"Balanced size",large:"Large / potentially obvious"})[estimate.level]+"."));
  const hitGroup=group(root,"inspector:hitbox","Hitbox");
  const h=t.hitbox,hgrid=node("div","fields");hitGroup.append(hgrid);
  field(hgrid,"Shape",h.type,v=>modify(()=>{const b=G.bounds(h);t.hitbox=G.fromBounds(v,b.x,b.y);state.point=-1;state.polygon=null;}),{wide:true,options:["circle","rectangle","ellipse","polygon"]});
  const params={circle:["radius"],rectangle:["width","height"],ellipse:["radius_x","radius_y"],polygon:[]}[h.type];
  for(const k of params)field(hgrid,k,h[k],v=>modify(()=>h[k]=v),{type:"number",min:.01,step:"any"});
  const actions=node("div","buttons");hitGroup.append(actions);
  actions.append(button(state.hitEdit?"Done editing shape":"Edit shape on canvas",()=>{state.hitEdit=!state.hitEdit;state.polygon=null;renderAll();},state.hitEdit?"active":""));
  if(t.sprite)actions.append(button("Suggest best shape",()=>{try{const result=suggest(t);modify(()=>{t.hitbox=result.hitbox;state.point=-1;state.hitEdit=false;state.polygon=null;},"Suggest hitbox for "+t.name);status("Suggested "+result.hitbox.type+" from visible pixels. Review the outline; Undo restores the previous hitbox.","good");}catch(e){status(e.message,"error");}}));
  if(t.sprite)actions.append(button("Auto-fit visible pixels",()=>{try{const hb=autoHitbox(t,h.type);modify(()=>t.hitbox=hb);status("Suggested hitbox fitted from sprite alpha. Adjust it if needed.","good");}catch(e){status(e.message,"error");}}));
  if(h.type==="polygon"){
    actions.append(button(state.polygon?"Finish outline":"Draw outline",()=>{
      if(state.polygon){if(state.polygon.length<3){status("Add at least three points.","error");return;}const pts=state.polygon;modify(()=>{t.hitbox={type:"polygon",points:pts};state.polygon=null;});}
      else{state.polygon=[];state.hitEdit=true;renderAll();}
    }));
    if(state.polygon){actions.append(button("Cancel outline",()=>{state.polygon=null;renderAll();}));hitGroup.append(node("p","help","Click around the object in order, then Finish outline."));}
    else{
      const pts=node("div","point-list");hitGroup.append(pts);
      h.points.forEach((p,i)=>{
        const line=node("div","point"+(state.point===i?" selected":""));
        line.append(button(String(i+1),()=>{state.point=i;state.hitEdit=true;renderAll();}));
        for(const axis of ["x","y"]){const input=node("input");input.type="number";input.step="any";input.value=p[axis];input.setAttribute("aria-label","Point "+(i+1)+" "+axis);input.onchange=()=>{if(input.value!==""&&Number.isFinite(Number(input.value)))modify(()=>p[axis]=Number(input.value));else renderAll();};line.append(input);}
        const del=button("−",()=>modify(()=>{h.points.splice(i,1);state.point=-1;}));del.disabled=h.points.length<=3;line.append(del);pts.append(line);
      });
      hitGroup.append(node("p","help","Drag vertices in shape-edit mode. Draw a new outline to change the number of points."));
    }
  }
  const placements=group(root,"inspector:placements","Alternative hiding spots",true,(t.placements||[]).length);
  placements.append(node("p","help","The original position is always slot 1. Add spots by clicking the scene. Each slot may have its own size and angle."));
  const add=button(state.placing===t.id?"Cancel placement":"Add spot on canvas",()=>{state.placing=state.placing===t.id?null:t.id;state.duplicating=null;state.polygon=null;state.hitEdit=false;renderAll();});
  add.disabled=(t.placements||[]).length>=15||state.busy;
  placements.append(add);
  const size=state.data.scene_size;
  (t.placements||[]).forEach((p,i)=>{
    const spot=group(placements,"placement:"+t.id+":"+i,"Spot "+(i+2),false);
    const fields=node("div","fields");spot.append(fields);
    field(fields,"X (scene px)",Math.round(p.position.x*size.width),v=>modify(()=>p.position.x=v/size.width),{type:"number",min:0,max:size.width,step:"any"});
    field(fields,"Y (scene px)",Math.round(p.position.y*size.height),v=>modify(()=>p.position.y=v/size.height),{type:"number",min:0,max:size.height,step:"any"});
    field(fields,"Scale",p.scale??1,v=>modify(()=>p.scale=v),{type:"number",min:.5,max:2,step:".05"});
    field(fields,"Rotation (°)",p.rotation_degrees??0,v=>modify(()=>p.rotation_degrees=v),{type:"number",min:-180,max:180,step:"any"});
    spot.append(button("Remove spot",()=>modify(()=>t.placements.splice(i,1)),"danger"));
  });

}
function deleteTarget(){const t=selected();if(t)modify(()=>{state.data.targets=state.data.targets.filter(x=>x!==t);state.placing=null;state.duplicating=null;state.selected=null;state.point=-1;state.polygon=null;});}
function renderQuality(){
  const root=$("qualityContent");root.replaceChildren();
  if(!state.data){$("qualityCount").textContent="";return;}
  const data=state.data, q=Quality.analyze(data,state.boot.config.quality,spriteSize,true), edit=state.mode==="edit"&&!state.busy;
  renderVisibility(root);
  const activeConflicts=data.randomization?.enabled?q.conflict.total:q.conflict.base;
  const activeOutside=q.off.filter(p=>!p.slot||data.randomization?.enabled).length;
  $("qualityCount").textContent=(activeConflicts+activeOutside+q.small+q.large)+" flags";
  const metrics=node("div","quality-metrics");
  for(const [label,value] of [["Target pool",q.pool],["Per game",q.requested],["Alt. spots",q.alternates],["Without alt.",q.withoutAlternates]]){
    const item=node("div","quality-metric");item.append(node("strong","",String(value)),node("small","",label));metrics.append(item);
  }
  root.append(metrics,node("p","help",Object.entries(q.shapeCounts).map(([k,v])=>v+" "+k).join(" · ")||"No targets."));
  const flags=node("div","quality-flags");
  for(const [label,value] of [["Original overlaps",q.conflict.base],["Other slot conflicts",q.conflict.total-q.conflict.base],["Outside scene",q.off.length],["Small spots on phone",q.small],["Large spots on phone",q.large]]){
    const row=node("div","quality-flag");row.append(node("span","",label),node("strong",value?"quality-warning":"",String(value)));flags.append(row);
  }
  root.append(flags);
  const auditButton=button("Run detailed quality check",()=>globalThis.GeneratorUI?.openAudit(),"full-width");
  auditButton.disabled=state.busy||state.mode!=="edit";
  root.append(auditButton);
  const settings=Quality.config(state.boot.config.quality);
  root.append(node("p","help","Estimates at "+settings.reference_width+" × "+settings.reference_play_height+" px play area. Small < "+settings.small_target_px+" px; large > "+settings.large_target_px+" px. Base + enabled alternative spots; size is not a visibility or difficulty guarantee."));
  if(!data.background)root.append(node("p","quality-warning help","No background selected."));
  const toggles=node("div","quality-actions"), opt=node("label","check"), cb=node("input");
  cb.type="checkbox";cb.checked=state.qualityAlternates;cb.disabled=!edit;cb.onchange=()=>{state.qualityAlternates=cb.checked;draw();};
  opt.append(cb,document.createTextNode("Show alternate-slot conflicts"));toggles.append(opt);
  const show=button("Highlight conflicts",()=>{$("showOverlap").checked=true;draw();status("Overlap outlines: red = original conflict or edge, amber = possible alternative-slot conflict.");});
  show.disabled=!edit;toggles.append(show);
  const all=button("Suggest all sprite hitboxes",suggestAll);all.disabled=!edit||!data.targets.some(t=>t.sprite);toggles.append(all);
  const stress=button("Stress-test replay",showStress);stress.disabled=!edit||!data.randomization?.enabled;toggles.append(stress);
  root.append(toggles);
  if(q.off.length||q.conflict.total||q.small||q.large){
    const issues=node("div","quality-issues");
    function issue(text,id,kind,alt=false){
      const b=button(text,()=>{if(alt)state.qualityAlternates=true;selectTarget(id);$("showOverlap").checked=true;draw();},"quality-issue "+kind);b.disabled=!edit;issues.append(b);
    }
    q.off.slice(0,15).forEach(e=>issue(e.name+" · spot "+(e.slot+1)+" outside scene",e.id,"quality-warning",!!e.slot));
    q.conflict.items.slice(0,15).forEach(({a,b})=>issue(a.name+" ("+(a.slot+1)+") × "+b.name+" ("+(b.slot+1)+")",a.id,a.slot||b.slot?"":"quality-warning",!!(a.slot||b.slot)));
    q.difficultyRows.filter(r=>r.level!=="balanced").slice(0,15).forEach(r=>issue(r.name+" · spot "+(r.slot+1)+" · "+r.level+" ("+Math.min(r.visualPx,r.hitPx)+" px)",r.id,r.level==="small"?"quality-warning":"",!!r.slot));
    root.append(issues);
    if(q.conflict.total>15||q.off.length>15||q.small+q.large>15)root.append(node("p","help","Showing the first 15 issues in each group. Counts include all detected issues."));
    if(q.conflict.total>q.conflict.base)root.append(node("p","help","Alt. spot conflicts are possibilities, not invalid layouts; the solver chooses non-overlapping slots."));
  }
}
function suggestAll(){
  if(!state.data||state.busy||state.mode!=="edit"||!confirm("Replace hitboxes for all sprite targets with suggested shapes? This is one undoable edit."))return;
  busy(async()=>{
    const data=state.data,before=snapshot("Suggest all sprite hitboxes"),changes=[],skipped=[];
    for(const t of data.targets){
      if(!t.sprite)continue;
      try{await requireImage(t.sprite.path);changes.push([t,suggest(t).hitbox]);}
      catch(e){skipped.push(t.name+": "+e.message);}
    }
    // Apply once, only after all image analysis completes.
    for(const [t,h] of changes)t.hitbox=h;
    state.point=-1;state.polygon=null;state.hitEdit=false;state.placing=null;state.duplicating=null;
    record(before);
    status("Suggested "+changes.length+" hitboxes; "+skipped.length+" skipped. Undo restores all changed hitboxes."+(skipped.length?"\n"+skipped.join("\n"):""),skipped.length?"":"good");
  });
}
function reportDialog(title){
  qualityText="";$("copyQuality").textContent="Copy report";$("qualityDialogTitle").textContent=title;$("qualityDialogContent").replaceChildren();$("copyQuality").hidden=true;
  if(!$("qualityDialog").open)$("qualityDialog").showModal();
  return $("qualityDialogContent");
}
function setQualityText(lines){qualityText=lines.join("\n");$("copyQuality").hidden=!qualityText;}
function qualitySummary(parent,items){
  const grid=node("div","quality-metrics report-metrics");
  for(const [label,value] of items){const card=node("div","quality-metric");card.append(node("strong","",String(value)),node("small","",label));grid.append(card);}
  parent.append(grid);
}
function showStress(){
  if(!state.data?.randomization?.enabled||state.busy)return;
  const root=reportDialog("Replay stress test"),c=Quality.config(state.boot.config.quality);
  root.append(node("p","help","Uses the real Godot arrangement solver with sequential seeds, previous-layout avoidance and full layout validation. Unsaved edits are tested without saving progress."));
  const fields=node("div","fields");root.append(fields);
  const count=field(fields,"Trials",c.stress_trials,()=>{},{type:"number",min:1,max:c.stress_max_trials,step:"1"});
  const seed=field(fields,"Starting seed",73,()=>{},{type:"number",min:0,max:2147483647,step:"1"});
  const results=node("div","quality-results");
  const run=button("Run stress test",()=>busy(async()=>{
    const trials=Number(count.value),start=Number(seed.value);
    if(!Number.isInteger(trials)||trials<1||trials>c.stress_max_trials||!Number.isInteger(start)||start<0||start>2147483647){results.textContent="Enter valid trial and seed values.";return;}
    run.disabled=true;count.disabled=true;seed.disabled=true;results.className="quality-results";results.textContent="Testing "+trials+" arrangements with Godot…";
    try{
      const r=await api("/api/stress",{data:state.data,trials,seed:start});
      results.replaceChildren();
      qualitySummary(results,[["Valid",r.valid+"/"+r.trials],["Unique",r.unique],["Repeated in a row",r.repeats],["Max solve ms",r.max_ms]]);
      results.append(node("p",r.failures.length?"quality-warning":"quality-ok",r.failures.length?"Some arrangements failed validation.":"Every sampled arrangement passed exact solver validation."));
      if(r.unique===1&&r.trials>1)results.append(node("p","help","Only one arrangement was sampled. Add alternative spots or increase the pool for variety."));
      results.append(node("p","help","Sampling does not prove every possible layout. Timing is measured in this Godot process, not on a phone."));
      const freq=node("div","quality-issues");
      for(const item of r.frequency)freq.append(node("div","quality-flag",item.name+": "+item.appearances+"/"+r.valid+" games · "+item.slots+" spots used"));
      results.append(freq);
      for(const f of r.failures)results.append(node("p","quality-warning","Seed "+f.seed+": "+f.error));
      setQualityText(["Replay stress test: "+state.data.name,"Trials: "+r.trials+" | Valid: "+r.valid+" | Unique: "+r.unique+" | Consecutive repeats: "+r.repeats,"Maximum solve: "+r.max_ms+" ms",...r.frequency.map(f=>f.name+": "+f.appearances+" appearances, "+f.slots+" spots"),...r.failures.map(f=>"FAIL "+f.seed+": "+f.error)]);
    }catch(e){results.textContent=e.message;results.className="quality-results quality-warning";}
    finally{run.disabled=false;count.disabled=false;seed.disabled=false;}
  }),"primary");
  root.append(run,results);
}
function showBulk(){
  if(state.busy)return;
  const root=reportDialog("Check saved level library");
  root.append(node("p","help","Validate registered levels across all categories, including disabled levels. Optionally check unregistered draft JSON files. Unsaved edits and Bin contents are excluded."));
  const row=node("label","check"), drafts=node("input");drafts.type="checkbox";drafts.checked=true;row.append(drafts,document.createTextNode("Include unregistered drafts"));root.append(row);
  const results=node("div","quality-results");
  const run=button("Run library check",()=>busy(async()=>{
    run.disabled=true;drafts.disabled=true;results.className="quality-results";results.textContent="Validating saved content with Godot…";
    try{
      const r=await api("/api/bulk-validate",{include_drafts:drafts.checked});
      results.replaceChildren();qualitySummary(results,[["Checked",r.rows.length],["Clean",r.passed],["Warnings",r.warned],["Failed",r.failed]]);
      for(const e of r.registry_errors)results.append(node("p","quality-warning","Registry: "+e));
      if(r.registry_errors.length)results.append(node("p","quality-warning","Registry itself has errors."));
      else results.append(node("p","quality-ok","Registry validation passed."));
      for(const w of r.registry_warnings)results.append(node("p","help",w));
      const list=node("div","report-list");
      for(const groupName of [...new Set(r.rows.map(v=>v.category))]){
        const groupRows=r.rows.filter(v=>v.category===groupName);
        const group=node("details","panel-group");group.open=groupRows.some(v=>v.errors.length||v.warnings.length);
        group.append(node("summary","",groupName+" · "+groupRows.length+" levels"));
        const content=node("div","group-content");group.append(content);
        for(const item of groupRows){
          const card=node("div","report-row");
          const head=node("div","report-row-head");
          head.append(node("strong","",item.name||item.id||item.path),node("span",item.errors.length?"quality-warning":item.warnings.length?"quality-warning":"quality-ok",item.errors.length?"FAIL":item.warnings.length?"WARN":"PASS"));
          card.append(head,node("p","help",item.status+" · "+item.path));
          for(const e of item.errors)card.append(node("p","quality-warning",e));
          for(const w of item.warnings)card.append(node("p","help",w));
          if(item.openable){
            const open=button("Open level",()=>{if(state.busy)return;$("qualityDialog").close();openLevel(item.path);});
            card.append(open);
          }
          content.append(card);
        }
        list.append(group);
      }
      results.append(list);
      setQualityText(["Library validation: "+r.rows.length+" levels",r.passed+" pass | "+r.warned+" warnings | "+r.failed+" failed",...r.registry_errors.map(e=>"Registry FAIL: "+e),...r.registry_warnings,...r.rows.flatMap(v=>[v.category+" / "+(v.name||v.id||v.path)+" — "+(v.errors.length?"FAIL":v.warnings.length?"WARN":"PASS"),...v.errors,...v.warnings])]);
    }catch(e){results.textContent=e.message;results.className="quality-results quality-warning";}
    finally{run.disabled=false;drafts.disabled=false;}
  }),"primary");
  root.append(run,results);
}
$("bulkValidate").onclick=showBulk;
$("closeQuality").onclick=()=>{if(!state.busy)$("qualityDialog").close();};
$("qualityDialog").addEventListener("cancel",e=>{if(state.busy)e.preventDefault();});
$("copyQuality").onclick=async()=>{try{await navigator.clipboard.writeText(qualityText);status("Quality report copied.","good");$("copyQuality").textContent="Copied";}catch(e){status("Could not copy report: "+e.message,"error");}};
function assetCard(path,kind){
  const b=button("",()=>kind==="background"?setBackground(path):kind==="decoration"?addDecoration(path):addObject(path),"asset");
  b.title=path;b.disabled=state.mode==="preview"||state.busy;
  const img=node("img");img.src=assetURL(path);img.alt="";img.loading="lazy";img.draggable=false;
  b.append(img,node("span","",textName(path)));
  if(kind!=="background"){
    const selection=kind==="decoration"?decorationSelection:assetSelection;
    b.draggable=!b.disabled;b.ondragstart=e=>{e.dataTransfer.setData("application/x-curious-eyes-"+kind,path);e.dataTransfer.effectAllowed="copy";};
    const card=node("div","object-asset"+(selection.has(path)?" picked":""));
    const label=node("label","asset-select"),tick=node("input");tick.type="checkbox";tick.checked=selection.has(path);tick.disabled=b.disabled;
    tick.setAttribute("aria-label","Select "+textName(path)+" for random placement");
    tick.onchange=()=>{if(tick.checked)selection.add(path);else selection.delete(path);card.classList.toggle("picked",tick.checked);refreshRandomTools();};
    label.append(tick,node("span","","Select"));card.append(b,label);return card;
  }
  return b;
}
function matchingObjects(){const query=$("search").value.trim().toLowerCase();return (state.boot?.assets[state.tab]||[]).filter(p=>p.toLowerCase().includes(query));}
function refreshRandomTools(){
  $("randomTools").hidden=state.tab==="background";$("decorationLayerControl").hidden=state.tab!=="decoration";
  $("assetSelectionCount").textContent=activeSelection().size+" selected";
  $("placeRandomly").disabled=!activeSelection().size||!state.data?.background||state.busy||state.mode!=="edit";
  $("placeRandomly").title=!state.data?.background?"Choose a background first":"Place selected objects at random clear positions";
  $("selectVisible").disabled=state.busy||state.mode!=="edit"||!matchingObjects().length;
  $("clearAssetSelection").disabled=state.busy||state.mode!=="edit"||!activeSelection().size;
}
$("selectVisible").onclick=()=>{matchingObjects().forEach(p=>activeSelection().add(p));renderAssets();};
$("clearAssetSelection").onclick=()=>{activeSelection().clear();renderAssets();};
$("placeRandomly").onclick=placeRandomly;
function renderAssets(){
  if(!state.boot)return;
  const root=$("assets");clearGroup(root);
  const query=$("search").value.trim().toLowerCase(), kind=state.tab;
  const tree=EditorModel.assetTree(state.boot.assets[kind].filter(p=>p.toLowerCase().includes(query)),state.boot.config[kind+"_directories"]);
  for(const p of assetSelection)if(!state.boot.assets.object.includes(p))assetSelection.delete(p);
  for(const p of decorationSelection)if(!state.boot.assets.decoration.includes(p))decorationSelection.delete(p);
  refreshRandomTools();
  const folders=items=>items.slice().sort((a,b)=>EditorFeatures.compare(a.name,b.name,prefs.folderSort));
  const filesSorted=paths=>paths.slice().sort((a,b)=>EditorFeatures.compare(textName(a),textName(b),prefs.folderSort));
  const prefix="asset:"+kind+":"+(query?"search:"+query+":":"");
  function files(parent,paths){
    const grid=node("div","asset-grid");for(const p of filesSorted(paths))grid.append(assetCard(p,kind));parent.append(grid);
  }
  function branch(parent,item,depth){
    const body=group(parent,prefix+item.key,item.name,!!query||depth===0,item.count);
    if(item.files.length)files(body,item.files);
    for(const child of folders(item.children))branch(body,child,depth+1);
  }
  if(tree.files.length)files(group(root,prefix+"root-files","Root files",true,tree.files.length),tree.files);
  for(const child of folders(tree.children))branch(root,child,0);
  if(!tree.count)root.append(node("p","help","No matching assets."));
  $("backgroundTab").classList.toggle("active",kind==="background");$("objectTab").classList.toggle("active",kind==="object");$("decorationTab").classList.toggle("active",kind==="decoration");
}
function levelGroupKey(category){return category?"level:category:"+category.id:"level:unregistered";}
function expandLevelGroup(category){
  const key=levelGroupKey(category);
  for(const d of $("levelTree").querySelectorAll("details[data-group]"))if(d.dataset.group===key)d.open=true;
  groupOpen.set(key,true);
}
function renderLevelList(){
  if(!state.boot)return;
  const root=$("levelTree");clearGroup(root);
  const publish=button("Content publishing…",()=>globalThis.PublishingUI?.open());
  publish.disabled=state.busy||state.mode!=="edit";root.append(publish);
  for(const category of EditorModel.levelGroups(state.boot.registry.data,state.boot.levels).sort((a,b)=>Number(!!a.unregistered)-Number(!!b.unregistered)||EditorFeatures.compare(a.name,b.name,prefs.categorySort))){
    const body=group(root,levelGroupKey(category.unregistered?null:category),category.name+(category.enabled?"":" (disabled)"),true,category.items.length);
    if(!category.unregistered){
      const original=state.boot.registry.data.categories.find(c=>c.id===category.id);
      const actions=node("div","category-actions");
      const edit=button("Edit world",()=>openCategory(original));
      const remove=button("Delete category",()=>deleteCategory(original),"danger");
      edit.disabled=remove.disabled=state.busy||state.mode!=="edit";
      actions.append(edit,remove);body.append(actions);
      const alias=original.share_id||state.boot.world_aliases?.[original.id];
      if(alias)body.append(node("p","help","World ID: "+alias.slice(0,3)+"-"+alias.slice(3)+(original.share_id?"":" (not yet saved)")));
      if(original.distribution==="downloadable")body.append(node("p","help","Downloadable world · excluded from staged Android builds"));
      if(original.unlock_code_hash)body.append(node("p","help","Code-locked world · excluded from Daily"));
      else if(original.daily_challenge_enabled===false)body.append(node("p","help","Daily challenges excluded for this world"));
    }
    if(!category.items.length)body.append(node("p","empty-group","No levels"));
    for(const entry of category.items){
      const b=button("",()=>openLevel(entry.path),"level-row"+(entry.path===state.path?" active":""));
      b.disabled=state.busy||!!entry.missing;
      b.title=entry.path;b.setAttribute("aria-current",entry.path===state.path?"true":"false");
      b.append(node("span","level-title",entry.name||entry.id),node("small","level-subtitle",entry.id+(entry.missing?" · Missing / ID mismatch":entry.enabled===false?" · Disabled":"")));
      const row=node("div","level-management-row");row.append(b);
      if(!category.unregistered){
        const original=state.boot.registry.data.categories.find(c=>c.id===category.id);
        const registered=original.levels.find(l=>l.path===entry.path);
        if(registered){
          const toggle=button(registered.enabled===false?"Enable":"Disable",()=>setLevelEnabled(original.id,registered),"level-enable");
          toggle.disabled=state.busy||state.mode!=="edit"||!!entry.missing||(entry.path===state.path&&dirty());
          row.append(toggle);
          const daily=button(registered.daily_challenge_enabled===false?"Daily: Off":"Daily: On",()=>setLevelDaily(original.id,registered),"level-enable");
          daily.title="Include or exclude this level from daily challenges. World and normal level eligibility still apply.";
          daily.disabled=state.busy||state.mode!=="edit"||!!entry.missing;
          daily.setAttribute("aria-pressed",String(registered.daily_challenge_enabled!==false));
          row.append(daily);
        }
      }
      body.append(row);
    }
  }
  const bin=state.boot.bin||[], binBody=group(root,"level:bin","Bin (editor only)",false,bin.length);
  if(!bin.length)binBody.append(node("p","empty-group","Bin is empty"));
  for(const entry of bin){
    const row=node("div","bin-row");
    row.append(node("strong","level-title",entry.name||entry.id),node("small","level-subtitle",entry.id+" · Formerly "+entry.category_name));
    if(entry.conflict)row.append(node("p","help","Active file or registry conflict; resolve before restoring or deleting."));
    const restore=button("Restore",()=>openBinDialog("restore",entry),"bin-action");
    const remove=button("Delete permanently",()=>openBinDialog("delete",entry),"danger bin-action");
    restore.disabled=remove.disabled=state.busy||entry.conflict;
    row.append(restore,remove);binBody.append(row);
  }
}
function openLevel(path){
  if(state.busy||!path||!confirmLeave())return;
  busy(async()=>{
    const result=await api("/api/level?path="+encodeURIComponent(path));
    reset(result.data,result.path,result.version);status("Opened "+result.path,"good");
  });
}
function refreshButtons(){
  globalThis.GeneratorUI?.refresh();
  const has=!!state.data,preview=state.mode==="preview", b=state.busy;
  $("settingsTab").disabled=b||preview;$("publishingTab").disabled=b||preview;
  for(const id of ["newLevel","refresh","bulkValidate","newCategory","assignWorldIds"])$(id).disabled=b||!state.boot;
  for(const id of ["duplicateLevel","validate","save"])$(id).disabled=!has||preview||b;
  const registered=registeredCategory();
  $("register").textContent=registered?"Move level":"Register";
  $("register").disabled=!state.path||dirty()||preview||b||(registered?state.boot.registry.data.categories.length<2:!state.boot?.registry.data.categories.length);
  $("register").title=dirty()?"Save changes first":registered?"Move the saved level to another category":"Register the saved level";
  $("orientation").disabled=b||!has;
  $("undo").disabled=!state.undo.length||preview||b;$("redo").disabled=!state.redo.length||preview||b;
  for(const action of ["undo","redo"]){const button=$(action),items=state[action];button.textContent=(action==="undo"?"Undo":"Redo")+(items.length?" ("+items.length+")":"");button.title=items.length?(action==="undo"?"Undo: ":"Redo: ")+items.at(-1).label:action==="undo"?"Undo (Cmd/Ctrl+Z)":"Redo";} 
  $("overlapLabel").hidden=preview;$("showOverlap").disabled=!has||b;$("closeQuality").disabled=b;
  $("previewMode").disabled=!has||b;$("editMode").disabled=!has||b;
  $("previewMode").classList.toggle("active",preview);$("editMode").classList.toggle("active",!preview);
  $("resetPreview").hidden=!preview;$("shufflePreview").hidden=!preview||!state.data?.randomization?.enabled;$("shufflePreview").disabled=b;$("hitboxesLabel").hidden=preview;
  $("decorationsLabel").hidden=preview||$("layerView").value!=="scene";
  $("layerViewLabel").hidden=preview; $("layerView").disabled=b||!has;
  const rotate=selectedItem();$("rotationTools").hidden=!rotate||preview;
  for(const id of ["rotateLeft","rotateRight","rotationAngle","resetRotation"])$(id).disabled=b||preview||!rotate||lockedDecorations.has(rotate.id);
  $("rotationAngle").value=rotate?.rotation_degrees??0;refreshRandomTools();
  $("sceneName").textContent=state.data?.name||"Untitled level";$("dirty").textContent=dirty()?"Unsaved":state.path?"Saved":"";
}
function renderAll(){refreshButtons();renderLevelList();renderMetadata();renderTargets();renderDecorations();renderInspector();renderDecorationInspector();renderQuality();renderAssets();applyPanelOrder();draw();}
function requestFit(){fitPending=true;draw();}
function viewportSize(){return {w:canvas.clientWidth,h:canvas.clientHeight};}
function fitScene(){
  if(!state.data)return;
  const {w,h}=viewportSize();
  Object.assign(view,EditorModel.fitView(EditorModel.viewportFrame(w,h,state.orientation),state.data.scene_size));
}
function zoomAt(f,p){const native=G.inverse(p,view);view.scale=G.clamp(view.scale*f,.01,12);view.x=p.x-native.x*view.scale;view.y=p.y-native.y*view.scale;draw();}
function shape(h){
  ctx.beginPath();
  if(h.type==="circle")ctx.arc(0,0,h.radius,0,Math.PI*2);
  else if(h.type==="ellipse")ctx.ellipse(0,0,h.radius_x,h.radius_y,0,0,Math.PI*2);
  else if(h.type==="rectangle")ctx.rect(-h.width/2,-h.height/2,h.width,h.height);
  else if(h.points.length){ctx.moveTo(h.points[0].x,h.points[0].y);for(const p of h.points.slice(1))ctx.lineTo(p.x,p.y);ctx.closePath();}
}
function handles(t){
  if(state.hitEdit){
    const h=t.hitbox;
    if(h.type==="polygon")return h.points.map((p,i)=>({x:p.x,y:p.y,index:i}));
    const b=G.bounds(h);return h.type==="circle"?[{x:b.x,y:0}]:[{x:b.x,y:b.y}];
  }
  const d=spriteSize(t),b=d?{x:d.width/2,y:d.height/2}:G.bounds(t.hitbox);
  return [{x:b.x,y:b.y}];
}
function draw(){
  if(pendingDraw)return;pendingDraw=true;
  requestAnimationFrame(()=>{
    pendingDraw=false;const {w,h}=viewportSize();if(!w||!h)return;
    const dpr=Math.min(2,devicePixelRatio||1);
    if(canvas.width!==Math.round(w*dpr)||canvas.height!==Math.round(h*dpr)){canvas.width=Math.round(w*dpr);canvas.height=Math.round(h*dpr);}
    ctx.setTransform(dpr,0,0,dpr,0,0);ctx.clearRect(0,0,w,h);
    if(!state.data)return;
    if(fitPending){fitScene();fitPending=false;}
    const data=displayData(),s=data.scene_size,preview=state.mode==="preview";
    $("zoom").textContent=Math.round(view.scale*100)+"%";
    const frame=EditorModel.viewportFrame(w,h,state.orientation);
    // Device view is an editor-only clipping frame with a contained scene.
    if(state.orientation!=="scene"){
      ctx.fillStyle="#bac8c0";ctx.fillRect(0,0,w,h);
      ctx.fillStyle="#f8faf7";ctx.fillRect(frame.x,frame.y,frame.width,frame.height);
      ctx.strokeStyle="#62766d";ctx.lineWidth=2;ctx.strokeRect(frame.x-1,frame.y-1,frame.width+2,frame.height+2);
    }
    ctx.save();ctx.beginPath();ctx.rect(frame.x,frame.y,frame.width,frame.height);ctx.clip();
    ctx.translate(view.x,view.y);ctx.scale(view.scale,view.scale);
    ctx.fillStyle="#f5f2e7";ctx.fillRect(0,0,s.width,s.height);
    ctx.save();ctx.beginPath();ctx.rect(0,0,s.width,s.height);ctx.clip();
    const bg=image(data.background);if(ready(bg)&&EditorModel.layerVisibility($("layerView").value,preview,$("showDecorations").checked).background)ctx.drawImage(bg,0,0,s.width,s.height);
    drawDecorations(data,"background",preview);
    for(const t of data.targets){
      if(!targetsVisible()||(preview&&state.found.has(t.id)))continue;
      const c=G.center(t,s);ctx.save();ctx.translate(c.x,c.y);
      ctx.rotate((preview?(t._placement_rotation??t.rotation_degrees??0):(t.rotation_degrees??0))*Math.PI/180);
      if(preview)ctx.scale(t._placement_scale||1,t._placement_scale||1);
      const img=image(t.sprite?.path),d=spriteSize(t);
      if(ready(img)&&d)ctx.drawImage(img,-d.width/2,-d.height/2,d.width,d.height);
      else{shape(t.hitbox);ctx.fillStyle=t.color||"#8ab29b";ctx.fill();}
      if(!preview&&($("showHitboxes").checked||t.id===state.selected)){
        shape(t.hitbox);ctx.lineWidth=(t.id===state.selected?2:1)/view.scale;
        ctx.fillStyle=t.id===state.selected?"#2da66d31":"#4cae7730";ctx.strokeStyle=t.id===state.selected?"#075d39":"#608f75";ctx.fill();ctx.stroke();
      }
      ctx.restore();
    }
    drawDecorations(data,"foreground",preview);
    if(!preview&&targetsVisible()&&$("showOverlap").checked){
      const spots=Quality.entries(data,state.qualityAlternates,spriteSize), conflicts=Quality.conflicts(spots);
      const baseFlag=conflicts.baseFlagged;
      for(const entry of spots){
        const r=entry.rect,off=Quality.outside(r,s),flag=conflicts.flagged.has(entry.id+":"+entry.slot);
        if(!off&&!flag)continue;
        const urgent=off||(!entry.slot&&baseFlag.has(entry.id));
        ctx.lineWidth=2.5/view.scale;ctx.strokeStyle=urgent?"#b74736":"#b77d26";
        ctx.fillStyle=urgent?"#d964452a":"#e8ac4325";
        ctx.setLineDash(entry.slot?[6/view.scale,4/view.scale]:[]);
        ctx.fillRect(r.left,r.top,r.width,r.height);ctx.strokeRect(r.left,r.top,r.width,r.height);ctx.setLineDash([]);
      }
    }
    if(!preview)globalThis.GeneratorUI?.paint(ctx,s,view.scale);
    ctx.restore();
    const t=selected();
    if(!preview&&t&&targetsVisible()){
      (t.placements||[]).forEach((p,i)=>{
        const x=p.position.x*s.width,y=p.position.y*s.height;
        ctx.save();ctx.translate(x,y);ctx.rotate((p.rotation_degrees||0)*Math.PI/180);ctx.scale(p.scale||1,p.scale||1);
        const img=image(t.sprite?.path),d=spriteSize(t);ctx.globalAlpha=.48;
        if(ready(img)&&d)ctx.drawImage(img,-d.width/2,-d.height/2,d.width,d.height);
        else{shape(t.hitbox);ctx.fillStyle=t.color||"#8ab29b";ctx.fill();}
        ctx.restore();ctx.save();ctx.translate(x,y);ctx.scale(1/view.scale,1/view.scale);ctx.fillStyle="#245a48";ctx.beginPath();ctx.arc(0,0,12,0,Math.PI*2);ctx.fill();ctx.fillStyle="#fff";ctx.font="bold 12px sans-serif";ctx.textAlign="center";ctx.textBaseline="middle";ctx.fillText(String(i+2),0,0);ctx.restore();
      });
      const c=G.center(t,s);ctx.save();ctx.translate(c.x,c.y);ctx.rotate((t.rotation_degrees??0)*Math.PI/180);
      if(!state.hitEdit){const d=spriteSize(t),b=d?{x:d.width/2,y:d.height/2}:G.bounds(t.hitbox);ctx.strokeStyle="#225b77";ctx.lineWidth=1.5/view.scale;ctx.setLineDash([5/view.scale,3/view.scale]);ctx.strokeRect(-b.x,-b.y,b.x*2,b.y*2);ctx.setLineDash([]);}
      if(state.polygon){
        const pts=state.polygon;ctx.beginPath();pts.forEach((p,i)=>i?ctx.lineTo(p.x,p.y):ctx.moveTo(p.x,p.y));ctx.strokeStyle="#cf762b";ctx.lineWidth=2/view.scale;ctx.stroke();
        for(const p of pts){ctx.fillStyle="#cf762b";ctx.fillRect(p.x-3/view.scale,p.y-3/view.scale,6/view.scale,6/view.scale);}
      }else for(const handle of handles(t)){
        const r=5/view.scale;ctx.fillStyle=handle.index===state.point?"#fbc06c":"#fff";ctx.strokeStyle="#215b45";ctx.lineWidth=1.5/view.scale;ctx.fillRect(handle.x-r,handle.y-r,r*2,r*2);ctx.strokeRect(handle.x-r,handle.y-r,r*2,r*2);
      }
      ctx.restore();
    }
    const dec=selectedDecoration();
    if(!preview&&dec&&decorationsVisible()){
      const c=G.center(dec,s),d=spriteSize(dec);ctx.save();ctx.translate(c.x,c.y);ctx.rotate((dec.rotation_degrees??0)*Math.PI/180);
      ctx.strokeStyle="#ac6e2d";ctx.lineWidth=1.8/view.scale;ctx.setLineDash([5/view.scale,3/view.scale]);ctx.strokeRect(-d.width/2,-d.height/2,d.width,d.height);ctx.setLineDash([]);
      if(!lockedDecorations.has(dec.id)){const r=5/view.scale;ctx.fillStyle="#fff";ctx.fillRect(d.width/2-r,d.height/2-r,r*2,r*2);ctx.strokeRect(d.width/2-r,d.height/2-r,r*2,r*2);}
      ctx.restore();
    }
    ctx.restore();
    $("canvasNotice").hidden=!(state.polygon||preview||state.placing||state.duplicating||globalThis.GeneratorUI?.drawing());
    $("canvasNotice").textContent=globalThis.GeneratorUI?.drawing()?"Drag a rectangle • Escape cancels":state.duplicating?"Click a clear spot for the duplicate • Escape cancels":state.placing?"Click a safe hiding spot • Cancel in inspector":state.polygon?"Click to add outline points • Finish in inspector":preview?"Preview · "+state.found.size+" of "+data.targets.length+" found":"";
  });
}
function local(e){const rect=canvas.getBoundingClientRect();return {x:e.clientX-rect.left,y:e.clientY-rect.top};}
function withinViewport(screen){const {w,h}=viewportSize();return EditorModel.insideFrame(screen,EditorModel.viewportFrame(w,h,state.orientation));}
function inside(p){const s=state.data.scene_size;return p.x>=0&&p.y>=0&&p.x<=s.width&&p.y<=s.height;}
function decorationAt(p,layer){
  if(!decorationsVisible())return null;
  for(const d of DecorationModel.ordered(state.data,layer).reverse()){
    if(lockedDecorations.has(d.id))continue;
    const mask=decorationMask(d);
    if(mask&&DecorationModel.pixelAlpha(d,state.data.scene_size,p,mask,G,EditorFeatures)>.1)return d;
  }
  return null;
}
function visualHit(p){
  const foreground=decorationAt(p,"foreground");if(foreground)return foreground;
  const s=state.data.scene_size;
  for(const t of (targetsVisible()?state.data.targets:[]).slice().reverse()){
    const c=G.center(t,s),r=EditorFeatures.localPoint(p,c,t.rotation_degrees),d=spriteSize(t);
    if((d&&Math.abs(r.x)<=d.width/2&&Math.abs(r.y)<=d.height/2)||G.contains(t.hitbox,r))return t;
  }
  return decorationAt(p,"background");
}
canvas.addEventListener("pointerdown",e=>{
  if(!state.data||state.busy||drag)return;
  canvas.focus({preventScroll:true});
  const screen=local(e),p=G.inverse(screen,view),t=selected();
  if(e.button===1||space){e.preventDefault();canvas.setPointerCapture(e.pointerId);drag={type:"pan",screen,x:view.x,y:view.y};return;}
  if(e.button!==0||!withinViewport(screen))return;
  if(globalThis.GeneratorUI?.pointerDown(e,p,screen))return;
  if(state.mode==="preview"){
    if(!inside(p))return;
    const data=displayData(),rows=foregroundRows(data);if(rows===null){status("Wait for decoration images to load.");return;}
    const hit=DecorationModel.blocked(rows,data.scene_size,p,G,EditorFeatures)?null:EditorModel.previewHit(data.targets,data.scene_size,p,state.found,G);
    if(hit){state.found.add(hit.id);renderTargets();draw();status(state.found.size===data.targets.length?"Preview completed!":"Found "+hit.name,"good");}
    else status("Preview: no exact hit.");
    return;
  }
  if(targetsVisible()&&t&&state.duplicating===t.id){if(inside(p))duplicateHere(t,p);return;}
  if(targetsVisible()&&t&&state.placing===t.id){if(inside(p))modify(()=>{(t.placements??=[]).push({position:{x:p.x/state.data.scene_size.width,y:p.y/state.data.scene_size.height},scale:1,rotation_degrees:t.rotation_degrees??0});state.placing=null;});return;}
  if(targetsVisible()&&t&&state.polygon){if(inside(p)){const c=G.center(t,state.data.scene_size);const r=EditorFeatures.localPoint(p,c,t.rotation_degrees);state.polygon.push({x:G.round(r.x),y:G.round(r.y)});draw();}return;}
  if(t&&targetsVisible()){
    const c=G.center(t,state.data.scene_size);
    const r=EditorFeatures.localPoint(p,c,t.rotation_degrees);
    const handle=handles(t).find(h=>Math.hypot(r.x-h.x,r.y-h.y)*view.scale<=12);
    if(handle){canvas.setPointerCapture(e.pointerId);drag={type:state.hitEdit?"shape":"resize",before:snapshot(state.hitEdit?"Adjust hitbox":"Resize target"),t,c,handle,original:G.clone(t),start:p};state.point=handle.index??-1;return;}
  }
  const dec=selectedDecoration();
  if(dec&&!lockedDecorations.has(dec.id)&&decorationsVisible()){
    const c=G.center(dec,state.data.scene_size),r=EditorFeatures.localPoint(p,c,dec.rotation_degrees),d=spriteSize(dec);
    if(Math.hypot(r.x-d.width/2,r.y-d.height/2)*view.scale<=12){canvas.setPointerCapture(e.pointerId);drag={type:"resize",before:snapshot("Resize decoration"),t:dec,c,original:G.clone(dec),start:p};return;}
  }
  if(!inside(p))return;
  const target=visualHit(p);
  if(!target){selectTarget(null);return;}
  if(state.selected!==target.id){selectTarget(target.id);if(isDecoration(target))openDecorationList();}
  const c=G.center(target,state.data.scene_size);canvas.setPointerCapture(e.pointerId);drag={type:"move",before:snapshot("Move "+itemName(target)),t:target,offset:{x:p.x-c.x,y:p.y-c.y}};
});
canvas.addEventListener("pointermove",e=>{
  if(!state.data)return;
  const screen=local(e),p=G.inverse(screen,view);$("coordinates").textContent=G.round(p.x,0)+", "+G.round(p.y,0)+" px";
  if(globalThis.GeneratorUI?.pointerMove(e,p))return;
  if(!drag)return;
  if(drag.type==="pan"){view.x=drag.x+screen.x-drag.screen.x;view.y=drag.y+screen.y-drag.screen.y;draw();return;}
  const t=drag.t;
  if(drag.type==="move")t.position=G.position({x:p.x-drag.offset.x,y:p.y-drag.offset.y},state.data.scene_size);
  else{
    const r=EditorFeatures.localPoint(p,drag.c,t.rotation_degrees);
    if(drag.type==="resize"){
      const start=Math.hypot(drag.start.x-drag.c.x,drag.start.y-drag.c.y),factor=Math.max(.02,Math.hypot(r.x,r.y)/Math.max(1,start));
      if(t.hitbox)t.hitbox=G.scaleHitbox(drag.original.hitbox,factor);
      if(t.sprite){const img=image(t.sprite.path);t.sprite.width=G.round((drag.original.sprite.width??img.naturalWidth)*factor);t.sprite.height=G.round((drag.original.sprite.height??img.naturalHeight)*factor);}
    }else{
      const hb=t.hitbox;
      if(hb.type==="polygon")hb.points[drag.handle.index]={x:G.round(r.x),y:G.round(r.y)};
      else if(hb.type==="circle")hb.radius=G.round(Math.max(1,Math.hypot(r.x,r.y)));
      else t.hitbox=G.fromBounds(hb.type,Math.abs(r.x),Math.abs(r.y));
    }
  }
  draw();
});
function endDrag(cancel=false){
  if(!drag)return;
  if(drag.before){if(cancel){state.data=drag.before.data;state.selected=drag.before.selected;}else record(drag.before);}
  drag=null;renderAll();
}
canvas.addEventListener("pointerup",e=>{if(!globalThis.GeneratorUI?.pointerEnd(e,false))endDrag();});canvas.addEventListener("pointercancel",e=>{if(!globalThis.GeneratorUI?.pointerEnd(e,true))endDrag(true);});
canvas.addEventListener("lostpointercapture",e=>{if(!globalThis.GeneratorUI?.pointerEnd(e,true))endDrag();});
canvas.addEventListener("wheel",e=>{e.preventDefault();zoomAt(e.deltaY<0?1.12:1/1.12,local(e));},{passive:false});
canvas.addEventListener("dragover",e=>{if(state.mode==="edit"){e.preventDefault();e.dataTransfer.dropEffect="copy";}});
canvas.addEventListener("drop",e=>{e.preventDefault();if(globalThis.GeneratorUI?.drawing())return;const decoration=e.dataTransfer.getData("application/x-curious-eyes-decoration"),path=decoration||e.dataTransfer.getData("application/x-curious-eyes-object"),kind=decoration?"decoration":"object";if(state.boot.assets[kind].includes(path)){const p=G.inverse(local(e),view);if(inside(p)&&withinViewport(local(e)))(decoration?addDecoration:addObject)(path,p);else status("Drop inside the scene.");}});
new ResizeObserver(()=>requestFit()).observe($("stage"));
function mode(value,shuffle=false){
  if(value==="preview"&&state.data?.randomization?.enabled){
    return busy(async()=>{
      const result=await api("/api/preview",{data:state.data,previous:shuffle?state.previewLayout:{}});
      state.previewData=result.data;state.previewLayout=result.layout;state.mode="preview";state.placing=null;state.duplicating=null;state.polygon=null;state.found.clear();
      status("Randomized preview · "+result.data.targets.length+" objects. No progress or rewards saved.","good");
    });
  }
  state.mode=value;state.previewData=null;state.previewLayout={};state.placing=null;state.duplicating=null;state.polygon=null;state.found.clear();renderAll();
  status(value==="preview"?"Tap objects to test exact hitboxes. Preview does not change progress or rewards.":"Editing level.");
}
$("editMode").onclick=()=>mode("edit");$("previewMode").onclick=()=>mode("preview");
$("shufflePreview").onclick=()=>mode("preview",true);
$("resetPreview").onclick=()=>{state.found.clear();renderAll();status("Preview reset.");};
$("showDecorations").onchange=draw;$("showHitboxes").onchange=draw;$("showOverlap").onchange=draw;$("fit").onclick=requestFit;
$("orientation").onchange=()=>{
  if(drag)endDrag(true);
  state.orientation=EditorModel.orientation($("orientation").value);
  requestFit();
  status(state.orientation==="scene"?"Full editor scene view.":state.orientation==="portrait"?"Portrait viewport (9:16). Level dimensions unchanged.":"Landscape viewport (16:9). Level dimensions unchanged.");
};
$("rotateLeft").onclick=()=>rotateSelected((selectedItem()?.rotation_degrees??0)-15);
$("rotateRight").onclick=()=>rotateSelected((selectedItem()?.rotation_degrees??0)+15);
$("resetRotation").onclick=()=>rotateSelected(0);
$("rotationAngle").onchange=()=>{const v=Number($("rotationAngle").value);if($("rotationAngle").value!==""&&Number.isFinite(v)&&v>=-180&&v<=180)rotateSelected(v);else{status("Enter an angle between -180 and 180 degrees.","error");refreshButtons();}};
$("zoomIn").onclick=()=>zoomAt(1.25,{x:canvas.clientWidth/2,y:canvas.clientHeight/2});
$("zoomOut").onclick=()=>zoomAt(.8,{x:canvas.clientWidth/2,y:canvas.clientHeight/2});
$("backgroundTab").onclick=()=>{state.tab="background";renderAssets();};$("objectTab").onclick=()=>{state.tab="object";renderAssets();};$("decorationTab").onclick=()=>{state.tab="decoration";renderAssets();};
$("search").oninput=renderAssets;
$("newLevel").onclick=()=>{if(confirmLeave()){newLevel();renderLevelList();}};
$("duplicateLevel").onclick=()=>{if(!dirty()||confirm("Duplicate current changes as a new level? The current file will not be saved.")){duplicateLevel();renderLevelList();}};

$("undo").onclick=()=>history("undo","redo");$("redo").onclick=()=>history("redo","undo");
function report(result,label){status(label+(result.warnings?.length?"\n"+result.warnings.join("\n"):""),"good");}
$("validate").onclick=()=>busy(async()=>{status("Validating with Godot…");report(await api("/api/validate",{data:state.data}),"Godot validation passed.");});
$("save").onclick=()=>busy(async()=>{
  if(state.polygon)throw Error("Finish or cancel the polygon outline before saving.");
  status("Validating and saving…");const result=await api("/api/save",{data:state.data,path:state.path,version:state.version});
  state.path=result.path;state.version=result.version;state.saved=serialized();
  const existing=state.boot.levels.findIndex(l=>l.path===state.path), summary={path:state.path,id:state.data.id,name:state.data.name};
  if(existing<0)state.boot.levels.push(summary);else state.boot.levels[existing]=summary;
  expandLevelGroup(registeredCategory());renderLevelList();renderAll();report(result,"Saved "+result.path);
});
$("refresh").onclick=()=>busy(async()=>{state.boot=await api("/api/bootstrap");images.clear();maskCache.clear();syncCategory();renderLevelList();renderAll();status("Assets and registry refreshed.","good");});
$("register").onclick=()=>{
  if(state.busy||dirty()||!state.path||state.mode!=="edit")return;
  if(registeredCategory()){openMoveDialog();return;}
  const select=$("registerCategory");select.replaceChildren();
  for(const c of state.boot.registry.data.categories)select.append(new Option(c.name+(c.enabled===false?" (disabled)":"") ,c.id));
  select.value=state.category;$("registrationStatus").textContent=state.path;$("registration").showModal();
};
$("confirmRegister").onclick=()=>busy(async()=>{
  $("confirmRegister").disabled=true;
  try{
    const result=await api("/api/register",{path:state.path,version:state.version,category:$("registerCategory").value,enabled:$("registerEnabled").checked,registry_version:state.boot.registry.version});
    state.boot.registry={data:result.data,version:result.version};syncCategory();expandLevelGroup(registeredCategory());
    $("registration").close();renderMetadata();status(result.message,"good");
  }catch(e){$("registrationStatus").textContent=e.message;throw e;}
  finally{$("confirmRegister").disabled=false;}
});
function openMoveDialog(){
  const source=registeredCategory();
  if(!source||state.busy||dirty()||state.mode!=="edit")return;
  moveContext={source:source.id,path:state.path,version:state.version,registry_version:state.boot.registry.version};
  $("moveSource").textContent=state.data.name+" · Current category: "+source.name;
  const select=$("moveCategory");select.replaceChildren(new Option("Choose destination…",""));
  for(const c of state.boot.registry.data.categories.filter(c=>c.id!==source.id))
    select.append(new Option(c.name+(c.enabled===false?" (disabled)":""),c.id));
  select.value="";$("confirmMove").disabled=true;$("moveStatus").textContent="";
  $("moveDialog").showModal();
}
$("moveCategory").onchange=()=>{
  const destination=state.boot.registry.data.categories.find(c=>c.id===$("moveCategory").value);
  $("confirmMove").disabled=!destination||state.busy;
  $("moveStatus").textContent=destination?.enabled===false?"This category is disabled, so the level will not be available in the game until it is enabled.":"";
};
$("moveDialog").addEventListener("close",()=>{moveContext=null;});
$("moveDialog").addEventListener("cancel",e=>{if(state.busy)e.preventDefault();});
$("confirmMove").onclick=()=>busy(async()=>{
  if(!moveContext||!$("moveCategory").value)return;
  const destination=$("moveCategory").value;
  $("confirmMove").disabled=true;$("cancelMove").disabled=true;$("moveCategory").disabled=true;
  try{
    const result=await api("/api/move-level",{path:moveContext.path,version:moveContext.version,registry_version:moveContext.registry_version,source_category:moveContext.source,category:destination});
    state.boot.registry={data:result.data,version:result.version};
    syncCategory();expandLevelGroup(registeredCategory());
    $("moveDialog").close();
    status(result.message,"good");
  }catch(e){$("moveStatus").textContent=e.message;throw e;}
  finally{$("cancelMove").disabled=false;$("moveCategory").disabled=false;$("confirmMove").disabled=false;}
});
function showBinDialog(action,entry){
  binContext={action,entry,registry_version:state.boot.registry.version};
  $("binTitle").textContent=action==="trash"?"Move level to Bin?":action==="restore"?"Restore level":"Permanently delete level?";
  $("binLevel").textContent=entry.name+" · "+entry.id;
  $("binHelp").textContent=action==="trash"?"This removes the saved level from the category and the game. It can be restored from Bin. Artwork and saved player data are not deleted.":action==="restore"?"Restore the same level ID and file. Its original enabled status and category order are retained when restoring to the original category.":"This removes the recoverable level from the Bin. Shared assets and previous Git history or backups are not deleted.";
  $("binDestinationRow").hidden=action!=="restore";
  $("binConfirmRow").hidden=action!=="delete";
  $("binConfirmId").value="";
  $("binStatus").textContent="";
  $("confirmBin").textContent=action==="trash"?"Move to Bin":action==="restore"?"Restore level":"Delete permanently";
  $("confirmBin").className=action==="restore"?"primary":"danger";
  $("confirmBin").disabled=action==="delete";
  if(action==="restore"){
    const select=$("binDestination");
    select.replaceChildren(new Option("Unregistered","__unregistered__"));
    for(const c of state.boot.registry.data.categories)select.append(new Option(c.name+(c.enabled===false?" (disabled)":""),c.id));
    select.value=state.boot.registry.data.categories.some(c=>c.id===entry.category)?entry.category:"__unregistered__";
  }
  $("binDialog").showModal();
  $("cancelBin").focus();
}
function openTrashDialog(){
  if(state.busy||dirty()||!state.path||state.mode!=="edit")return;
  showBinDialog("trash",{name:state.data.name,id:state.data.id,path:state.path,version:state.version,source_category:registeredCategory()?.id??null});
}
function openBinDialog(action,entry){
  if(state.busy||entry.conflict)return;
  showBinDialog(action,entry);
}
$("binConfirmId").oninput=()=>{$("confirmBin").disabled=!binContext||$("binConfirmId").value!==binContext.entry.id;};
$("binDialog").addEventListener("close",()=>{binContext=null;});
$("binDialog").addEventListener("cancel",e=>{if(state.busy)e.preventDefault();});
$("confirmBin").onclick=()=>busy(async()=>{
  if(!binContext)return;
  const {action,entry,registry_version}=binContext;
  const body={version:entry.version,registry_version,id:entry.id};
  if(action==="delete"&&$("binConfirmId").value!==entry.id)return;
  if(action==="trash")Object.assign(body,{path:entry.path,source_category:entry.source_category});
  if(action==="restore")body.category=$("binDestination").value==="__unregistered__"?null:$("binDestination").value;
  if(action==="delete")body.confirm_id=$("binConfirmId").value;
  for(const id of ["confirmBin","cancelBin","binDestination","binConfirmId"])$(id).disabled=true;
  try{
    const result=await api(action==="trash"?"/api/trash-level":action==="restore"?"/api/restore-level":"/api/delete-bin-level",body);
    state.boot=await api("/api/bootstrap");
    if(action==="trash"){
      groupOpen.set("level:bin",true);
      const first=state.boot.levels[0];
      if(first){const next=await api("/api/level?path="+encodeURIComponent(first.path));reset(next.data,next.path,next.version);}
      else newLevel();
    }else{
      syncCategory();
      if(action==="restore"){
        const category=registeredCategory(result.path);
        expandLevelGroup(category);
      }
    }
    $("binDialog").close();status(result.message,"good");
  }catch(e){$("binStatus").textContent=e.message;throw e;}
  finally{
    for(const id of ["cancelBin","binDestination","binConfirmId"])$(id).disabled=false;
    $("confirmBin").disabled=action==="delete"&&$("binConfirmId").value!==entry.id;
  }
});
// Dedicated editor settings view; ordering never changes the registry.
function drawPreferences(){
  const root=$("settingsPanels");root.replaceChildren();
  for(const [side,items] of Object.entries(EditorFeatures.panels)){
    const box=node("section","settings-card");box.append(node("h3","",side==="library"?"Left sidebar":"Right inspector"));
    const order=draftPrefs.order[side], names=new Map(items);
    order.forEach((key,i)=>{
      const row=node("div","settings-row"), label=node("label","check"), check=node("input");check.type="checkbox";check.checked=draftPrefs.open[key];
      check.onchange=()=>draftPrefs.open[key]=check.checked;label.append(check,node("span","",names.get(key)));
      const up=button("↑",()=>{[order[i-1],order[i]]=[order[i],order[i-1]];drawPreferences();}), down=button("↓",()=>{[order[i+1],order[i]]=[order[i],order[i+1]];drawPreferences();});
      up.title="Move "+names.get(key)+" up";down.title="Move "+names.get(key)+" down";up.disabled=i===0;down.disabled=i===order.length-1;row.append(label,up,down);box.append(row);
    });root.append(box);
  }
  const box=node("section","settings-card");box.append(node("h3","","Nested sections"),node("p","help","Checked sections start expanded. Their parent must also be expanded."));
  for(const [key,name] of EditorFeatures.nested){
    const label=node("label","check settings-row"),check=node("input");check.type="checkbox";check.checked=draftPrefs.open[key];check.onchange=()=>draftPrefs.open[key]=check.checked;label.append(check,node("span","",name));box.append(label);
  }
  field(box,"Category display order",draftPrefs.categorySort,v=>draftPrefs.categorySort=v,{options:[{value:"registry",label:"Registry order"},{value:"asc",label:"Name A–Z"},{value:"desc",label:"Name Z–A"}]});
  field(box,"Asset folders and images",draftPrefs.folderSort,v=>draftPrefs.folderSort=v,{options:[{value:"asc",label:"Name A–Z"},{value:"desc",label:"Name Z–A"}]});
  field(box,"Visibility warning (%) — blank uses configured default",draftPrefs.visibilityWarningPercent,v=>draftPrefs.visibilityWarningPercent=v,{type:"number",min:0,max:100,step:"any",optional:true});
  box.append(button("Reset sidebar widths & show both",()=>{sidebarPrefs=DecorationModel.sidebars();saveSidebars();applySidebars();}));
  root.append(box);
}
function viewTab(settings){
  if(globalThis.PublishingUI?.busy())return;
  if(settings&&(state.busy||drag||state.mode==="preview"))return;
  $("publishingView").hidden=true;
  $("publishingTab").classList.remove("active");
  $("publishingTab").setAttribute("aria-pressed","false");
  if(settings){draftPrefs=EditorFeatures.preferences(prefs);drawPreferences();$("settingsStatus").textContent="";}
  $("editorView").hidden=settings;$("settingsView").hidden=!settings;
  document.body.classList.toggle("settings-active",settings);
  for(const [id,active] of [["editorTab",!settings],["settingsTab",settings]]){$(id).classList.toggle("active",active);$(id).setAttribute("aria-pressed",String(active));}
  if(!settings){applySidebars();requestFit();}
}
$("editorTab").onclick=()=>viewTab(false);$("settingsTab").onclick=()=>viewTab(true);
$("cancelSettings").onclick=()=>viewTab(false);
$("resetPanelPreferences").onclick=()=>{draftPrefs=EditorFeatures.preferences();drawPreferences();};
$("savePanelPreferences").onclick=()=>{
  const next=EditorFeatures.preferences(draftPrefs);
  try{localStorage.setItem(PREF_KEY,JSON.stringify(next));}catch(e){$("settingsStatus").textContent="Browser storage unavailable. Settings were not saved.";return;}
  prefs=next;resetOpenStates();viewTab(false);renderAll();status("Editor settings applied.","good");
};
let categoryContext=null;
function openCategory(category=null){
  if(!state.boot||state.busy||state.mode!=="edit")return;
  categoryContext=category;
  $("categoryDialogTitle").textContent=category?"Edit world":"Create category";
  $("confirmCategory").textContent=category?"Save world":"Create category";
  $("categoryName").value=category?.name||"";$("categoryId").value=category?.id||"";
  $("categoryId").disabled=!!category;
  const alias=category?.share_id||state.boot.world_aliases?.[category?.id]||"";
  $("categoryShareId").value=alias?alias.slice(0,3)+"-"+alias.slice(3):"";
  $("categoryShareId").placeholder=category?"Assign missing World IDs to save this ID":"Assigned on creation";
  $("categoryDistribution").value=category?.distribution||"bundled";
  $("categoryDescription").value=category?.description||"";$("categoryEnabled").checked=category?.enabled!==false; $("categoryDaily").checked=category?.daily_challenge_enabled!==false;
  $("categoryCode").value="";$("categoryCode").placeholder=category?.unlock_code_hash?"Leave blank to keep existing code":"Blank = public world";
  $("removeCategoryCode").checked=false;$("removeCategoryCodeRow").hidden=!category?.unlock_code_hash;
  $("categoryStatus").textContent="";$("categoryHelp").textContent=category?"Levels and IDs are preserved. Replacing a code requires players to redeem the new code.":"Optional codes hide the world until redeemed. Use 4–64 letters, numbers, hyphens or underscores.";
  $("categoryId").dataset.edited=category?"yes":"";$("categoryDialog").showModal();$("categoryName").focus();
}
$("newCategory").onclick=()=>openCategory();
$("assignWorldIds").onclick=()=>busy(async()=>{
  const result=await api("/api/assign-world-ids",{registry_version:state.boot.registry.version});
  state.boot=await api("/api/bootstrap");syncCategory();renderLevelList();status(result.message,"good");
});
$("categoryName").oninput=()=>{if(!categoryContext&&!$("categoryId").dataset.edited)$("categoryId").value=$("categoryName").value.toLowerCase().normalize("NFKD").replace(/[̀-ͯ]/g,"").replace(/[^a-z0-9]+/g,"_").replace(/^_+|_+$/g,"").slice(0,100);};
$("categoryId").oninput=()=>{$("categoryId").dataset.edited="yes";};
$("categoryDialog").addEventListener("cancel",e=>{if(state.busy)e.preventDefault();});
$("categoryDialog").addEventListener("close",()=>{$("categoryCode").value="";categoryContext=null;});
$("confirmCategory").onclick=()=>busy(async()=>{
  $("confirmCategory").disabled=$("cancelCategory").disabled=true;
  try{
    const id=$("categoryId").value.trim();
    const result=await api(categoryContext?"/api/update-category":"/api/create-category",{id,name:$("categoryName").value.trim(),description:$("categoryDescription").value.trim(),distribution:$("categoryDistribution").value,enabled:$("categoryEnabled").checked,daily_challenge_enabled:$("categoryDaily").checked,unlock_code:$("categoryCode").value,clear_unlock_code:$("removeCategoryCode").checked,registry_version:state.boot.registry.version});
    state.boot.registry={data:result.data,version:result.version};
    if(!registeredCategory())state.category=id;
    $("categoryDialog").close();status(result.message,"good");
  }catch(e){$("categoryStatus").textContent=e.message;throw e;}
  finally{$("confirmCategory").disabled=$("cancelCategory").disabled=false;}
});
async function setLevelEnabled(category,entry){
  if(state.busy||state.mode!=="edit"||(entry.path===state.path&&dirty()))return;
  const enabled=entry.enabled===false;
  if(!enabled&&!confirm("Disable this level in the game? Existing progress and the level file are preserved."))return;
  await busy(async()=>{
    const result=await api("/api/set-level-enabled",{category,id:entry.id,path:entry.path,enabled,registry_version:state.boot.registry.version});
    state.boot.registry={data:result.data,version:result.version};status(result.message,"good");
  });
}
async function setLevelDaily(category,entry){
  if(state.busy||state.mode!=="edit")return;
  await busy(async()=>{
    const result=await api("/api/set-level-daily",{category,id:entry.id,path:entry.path,daily_challenge_enabled:entry.daily_challenge_enabled===false,registry_version:state.boot.registry.version});
    state.boot.registry={data:result.data,version:result.version};status(result.message,"good");
  });
}
async function deleteCategory(category){
  if(state.busy||state.mode!=="edit"||!category)return;
  if(!confirm("Delete category '"+category.name+"'? Its "+category.levels.length+" level registration(s) will be removed; existing level files will remain under Unregistered. No artwork or level files will be deleted."))return;
  await busy(async()=>{
    const result=await api("/api/delete-category",{id:category.id,confirm_id:category.id,registry_version:state.boot.registry.version});
    state.boot.registry={data:result.data,version:result.version};syncCategory();status(result.message,"good");
  });
}
$("layerView").onchange=()=>{
  selectTarget(null);
  status($("layerView").selectedOptions[0].textContent+" — display only, level unchanged.");
};
// Sidebar layout preferences are separate from gameplay and disclosure settings.
const SIDEBAR_KEY="curious-eyes.editor.sidebars.v1";
let sidebarPrefs=DecorationModel.sidebars();
try{sidebarPrefs=DecorationModel.sidebars(JSON.parse(localStorage.getItem(SIDEBAR_KEY)));}catch{}
function saveSidebars(){try{localStorage.setItem(SIDEBAR_KEY,JSON.stringify(sidebarPrefs));}catch{}}
function applySidebars(){
  const main=$("editorView"),width=main.clientWidth||window.innerWidth;
  const active=Number(!sidebarPrefs.libraryCollapsed)+Number(!sidebarPrefs.inspectorCollapsed);
  const max=Math.max(180,Math.floor((width-290-7*active)/Math.max(1,active)));
  main.style.setProperty("--left-pane",Math.min(sidebarPrefs.libraryWidth,max)+"px");
  main.style.setProperty("--right-pane",Math.min(sidebarPrefs.inspectorWidth,max)+"px");
  for(const [side,id] of [["library","toggleLibrary"],["inspector","toggleInspector"]]){
    const collapsed=sidebarPrefs[side+"Collapsed"];
    main.classList.toggle(side+"-collapsed",collapsed);
    $(id).textContent=(collapsed?"Show ":"Hide ")+(side==="library"?"library":"inspector");
    $(id).setAttribute("aria-expanded",String(!collapsed));
  }
}
function toggleSidebar(side){sidebarPrefs[side+"Collapsed"]=!sidebarPrefs[side+"Collapsed"];applySidebars();saveSidebars();}
$("toggleLibrary").onclick=()=>toggleSidebar("library");
$("toggleInspector").onclick=()=>toggleSidebar("inspector");
for(const [side,id] of [["library","librarySplitter"],["inspector","inspectorSplitter"]]){
  const splitter=$(id),key=side+"Width";let resizing=null;
  const setWidth=w=>{sidebarPrefs=DecorationModel.sidebars({...sidebarPrefs,[key]:w});applySidebars();};
  splitter.addEventListener("pointerdown",e=>{
    if(e.button!==0)return;e.preventDefault();
    resizing={x:e.clientX,width:$(side==="library"?"libraryPane":"inspectorPane").getBoundingClientRect().width};
    splitter.setPointerCapture(e.pointerId);document.body.classList.add("sidebar-dragging");
  });
  splitter.addEventListener("pointermove",e=>{if(resizing)setWidth(resizing.width+(e.clientX-resizing.x)*(side==="library"?1:-1));});
  const finish=()=>{if(!resizing)return;resizing=null;document.body.classList.remove("sidebar-dragging");saveSidebars();};
  splitter.addEventListener("pointerup",finish);splitter.addEventListener("pointercancel",finish);splitter.addEventListener("lostpointercapture",finish);
  splitter.addEventListener("keydown",e=>{if(!["ArrowLeft","ArrowRight"].includes(e.key))return;e.preventDefault();e.stopPropagation();const delta=(e.key==="ArrowRight"?1:-1)*(side==="library"?1:-1)*20;setWidth(sidebarPrefs[key]+delta);saveSidebars();});
  splitter.addEventListener("dblclick",()=>{setWidth(side==="library"?260:315);saveSidebars();});
}
window.addEventListener("resize",applySidebars);applySidebars();
window.addEventListener("beforeunload",e=>{if(dirty()||globalThis.GeneratorUI?.zoneDirty()||globalThis.GeneratorUI?.batchDirty()){e.preventDefault();e.returnValue="";}});
window.addEventListener("keydown",e=>{
  if(!$("publishingView").hidden)return;
  if(e.key==="Escape"&&globalThis.GeneratorUI?.cancelDrawing()){e.preventDefault();return;}
  if($("generatorDialog").open||$("zonesDialog").open)return;
  if(["INPUT","SELECT","TEXTAREA"].includes(document.activeElement?.tagName)||$("registration").open||$("moveDialog").open||$("binDialog").open||$("qualityDialog").open||$("categoryDialog").open||$("generatorDialog").open||$("zonesDialog").open||!$("settingsView").hidden)return;
  if(e.code==="Space"&&document.activeElement?.tagName!=="BUTTON"){e.preventDefault();space=true;}
  if((e.metaKey||e.ctrlKey)&&e.key.toLowerCase()==="z"){e.preventDefault();history(e.shiftKey?"redo":"undo",e.shiftKey?"undo":"redo");}
  if((e.metaKey||e.ctrlKey)&&e.key.toLowerCase()==="y"){e.preventDefault();history("redo","undo");}
  if((e.metaKey||e.ctrlKey)&&e.key.toLowerCase()==="d"&&selected()){e.preventDefault();beginDuplicate();}
  if(e.key==="Escape"){if(drag)endDrag(true);else if(state.polygon||state.placing||state.duplicating){state.polygon=null;state.placing=null;state.duplicating=null;renderAll();status("Placement/edit cancelled.");}}
  if(["ArrowUp","ArrowDown","ArrowLeft","ArrowRight"].includes(e.key)&&!e.metaKey&&!e.ctrlKey&&!e.altKey&&document.activeElement===canvas&&selectedItem()&&!lockedDecorations.has(selectedItem().id)&&state.mode==="edit"&&!state.placing&&!state.duplicating&&!state.polygon&&!state.busy){
    e.preventDefault();const t=selectedItem(),p=G.center(t,state.data.scene_size),step=e.shiftKey?10:1;
    if(e.key==="ArrowUp")p.y-=step;if(e.key==="ArrowDown")p.y+=step;if(e.key==="ArrowLeft")p.x-=step;if(e.key==="ArrowRight")p.x+=step;
    modify(()=>t.position=G.position(p,state.data.scene_size),"Nudge "+itemName(t));
  }
  if(e.key==="Delete"||e.key==="Backspace"){if(state.mode==="edit"){e.preventDefault();const t=selected();if(state.hitEdit&&t?.hitbox.type==="polygon"&&state.point>=0){if(t.hitbox.points.length>3)modify(()=>{t.hitbox.points.splice(state.point,1);state.point=-1;});}else if(selectedDecoration())deleteDecoration();else deleteTarget();}}
});
window.addEventListener("keyup",e=>{if(e.code==="Space")space=false;});window.addEventListener("blur",()=>space=false);
busy(async()=>{
  state.boot=await api("/api/bootstrap");
  state.orientation=EditorModel.orientation(state.boot.config.default_orientation);$("orientation").value=state.orientation;
  if(state.boot.levels.length){const first=state.boot.levels[0];const result=await api("/api/level?path="+encodeURIComponent(first.path));reset(result.data,result.path,result.version);status("Opened "+result.path,"good");}else newLevel();
  renderLevelList();
});
