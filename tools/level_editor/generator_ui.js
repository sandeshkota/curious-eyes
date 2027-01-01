/* Level generator & reusable placement-zone editor. Runs only on the local editor. */
(function(){
  const M=LevelGenerator,T=GenerationTools, KEY="curious-eyes.editor.generator.v1", PRESETS_KEY="curious-eyes.editor.generator.presets.v2";
  let background=null,savedZones=null,draftZones=null,drawingMode=false,zoneDrag=null,inFlight=false,form=null,zoneRequest=0;
  let pool={object:new Set(),decoration:new Set()},filters={object:"",decoration:""};
  let batchMode=false,batchBackgrounds=new Set(),batchPer=1,batchResults=[],batchVersion=null,batchStopped=false,batchRegistryErrors=[],batchOpen=null;
  let customPresets=[];
  try{customPresets=T.presetList(JSON.parse(localStorage.getItem(PRESETS_KEY)));}catch{}
  function readSettings(){
    let cached={};
    try{cached=JSON.parse(localStorage.getItem(KEY))||{};}catch{}
    const raw=state.boot?.config?.generator;
    try{return M.settings({...M.defaults,...(raw&&typeof raw==="object"?raw:{}),...cached});}
    catch{return M.settings();}
  }
  function persist(c){try{localStorage.setItem(KEY,JSON.stringify({...c,seed:""}));}catch{}}
  const newSeed=M.freshSeed;
  const bg=()=>state.data?.background||null;
  function refresh(){
    if(bg()!==background){
      background=bg();savedZones=null;draftZones=null;drawingMode=false;zoneDrag=null;zoneRequest++;
      $("showZones").checked=false;
      if($("zonesDialog").open)$("zonesDialog").close();
      if($("generatorDialog").open&&!inFlight)$("generatorDialog").close();
    }
    if(state.mode!=="edit"){drawingMode=false;zoneDrag=null;}
    const disabled=!bg()||!state.boot||state.busy||state.mode!=="edit"||inFlight||!!drag||drawingMode;
    $("generateLevel").disabled=disabled;
    $("generateBatch").disabled=!state.boot||state.busy||state.mode!=="edit"||inFlight||!!drag||drawingMode;
    $("manageZones").disabled=disabled;
    $("showZones").disabled=!bg()||state.busy||state.mode!=="edit"||inFlight||drawingMode;
    $("zoneOverlayLabel").hidden=state.mode!=="edit";
    $("regenerateTarget").hidden=!selected()||state.mode!=="edit";
    $("regenerateTarget").disabled=disabled||!selected();
  }
  async function loadZones(force=false){
    const path=bg();if(!path)throw Error("Choose a background first.");
    if(!force&&savedZones?.background===path)return savedZones;
    const request=++zoneRequest,result=await api("/api/zones?background="+encodeURIComponent(path));
    if(request!==zoneRequest||bg()!==path)throw Error("Background changed. Open the tool again.");
    savedZones=result;return result;
  }
  function setMessage(id,txt,bad=false){
    const el=$(id);el.textContent=txt;el.classList.toggle("quality-warning",bad);
  }
  function disableDialog(el,value){
    for(const input of el.querySelectorAll("button,input,select"))input.disabled=value;
  }
  function zoneFields(parent,z){
    const wrap=node("div","zone-card"),head=node("div","zone-card-heading");
    head.append(node("strong","",z.name||"New zone"),button("Delete",()=>{
      draftZones=draftZones.filter(v=>v!==z);renderZones();draw();
    },"danger"));wrap.append(head);
    const fields=node("div","fields");wrap.append(fields);
    function add(label,key,type="text",opts={}){
      const l=node("label",opts.wide?"wide":"",label);let el;
      if(opts.options){el=node("select");for(const [value,text] of opts.options){const o=node("option","",text);o.value=value;el.append(o);}}
      else{el=node("input");el.type=type;if(opts.maxLength)el.maxLength=opts.maxLength;if(type==="number"){el.min=0;el.max=100;el.step=.1;}}
      el.value=type==="number"?Number((z[key]*100).toFixed(4)):z[key]??"";
      el.oninput=()=>{z[key]=type==="number"?(el.value===""?null:Number(el.value)/100):el.value;if(key==="name")head.firstChild.textContent=z.name||"New zone";draw();};
      l.append(el);fields.append(l);
    }
    add("Zone name","name","text",{wide:true,maxLength:100});
    add("Allowed elements","kind","text",{wide:true,options:[["any","Targets & decorations"],["target","Targets only"],["decoration","Decorations only"]]});
    add("Asset path contains (comma-separated; optional)","filters","text",{wide:true,maxLength:300});
    for(const [label,key] of [["Left (%)","x"],["Top (%)","y"],["Width (%)","width"],["Height (%)","height"]])add(label,key,"number");
    parent.append(wrap);
  }
  function renderZones(){
    const root=$("zoneList");root.replaceChildren();
    $("zoneBackground").textContent=bg()?.replace(/^res:\/\//,"")||"";
    if(!draftZones?.length)root.append(node("p","help","No zones yet. Generation can use the entire scene until you create zones."));
    for(const z of draftZones||[])zoneFields(root,z);
    $("drawZone").disabled=(draftZones?.length||0)>=64;
  }
  function openZoneModal(){
    renderZones();setMessage("zoneStatus","");if(!$("zonesDialog").open)$("zonesDialog").showModal();
  }
  async function openZones(){
    if(!bg()||state.busy||state.mode!=="edit"||drawingMode||inFlight)return;
    inFlight=true;refresh();
    try{const result=await loadZones(true);draftZones=G.clone(result.zones);$("showZones").checked=true;openZoneModal();draw();}
    catch(e){status(e.message,"error");}
    finally{inFlight=false;refresh();}
  }
  function zoneDirty(){return !!draftZones&&JSON.stringify(draftZones)!==JSON.stringify(savedZones?.zones??[]);}
  function confirmCloseZones(){if(!inFlight&&(!zoneDirty()||confirm("Discard unsaved placement zone edits?")))closeZones();}
  function closeZones(){
    draftZones=null;drawingMode=false;zoneDrag=null;
    if($("zonesDialog").open)$("zonesDialog").close();
    refresh();draw();
  }
  $("manageZones").onclick=openZones;
  $("zonesClose").onclick=confirmCloseZones;
  $("zonesDialog").addEventListener("cancel",e=>{e.preventDefault();confirmCloseZones();});
  $("zonesReload").onclick=async()=>{
    if(inFlight)return;
    if(!confirm("Discard uncommitted zone edits and reload saved zones?"))return;
    try{draftZones=G.clone((await loadZones(true)).zones);renderZones();draw();setMessage("zoneStatus","Reloaded saved zones.");}
    catch(e){setMessage("zoneStatus",e.message,true);}
  };
  $("zonesSave").onclick=async()=>{
    if(inFlight||!savedZones)return;
    const dialog=$("zonesDialog");inFlight=true;disableDialog(dialog,true);
    try{
      const result=await api("/api/zones",{background:bg(),zones:draftZones,version:savedZones.version});
      savedZones=result;closeZones();status("Saved "+result.zones.length+" reusable placement zones.","good");
    }catch(e){setMessage("zoneStatus",e.message,true);}
    finally{inFlight=false;disableDialog(dialog,false);refresh();}
  };
  $("drawZone").onclick=()=>{
    if(inFlight||draftZones.length>=64)return;
    drawingMode=true;zoneDrag=null;state.placing=null;state.duplicating=null;state.polygon=null;state.hitEdit=false;
    $("zonesDialog").close();$("showZones").checked=true;refresh();draw();status("Drag a rectangle around a suitable placement area. Escape cancels.");
  };
  $("showZones").onchange=async()=>{
    if($("showZones").checked){try{await loadZones();}catch(e){$("showZones").checked=false;status(e.message,"error");}}
    draw();
  };
  function drawing(){return drawingMode;}
  function pointerDown(e,p){
    if(!drawingMode)return false;
    if(!inside(p)){status("Start the zone inside the scene.","error");return true;}
    e.preventDefault();zoneDrag={id:e.pointerId,start:p,end:p};canvas.setPointerCapture(e.pointerId);draw();return true;
  }
  function pointerMove(e,p){
    if(!zoneDrag)return false;
    if(zoneDrag.id===e.pointerId){const s=state.data.scene_size;zoneDrag.end={x:G.clamp(p.x,0,s.width),y:G.clamp(p.y,0,s.height)};draw();}
    return true;
  }
  function resumeZones(message,bad=false){
    drawingMode=false;zoneDrag=null;refresh();openZoneModal();setMessage("zoneStatus",message,bad);draw();
  }
  function pointerEnd(e,cancel){
    if(!zoneDrag||zoneDrag.id!==e.pointerId)return false;
    const z=zoneDrag;zoneDrag=null;
    if(cancel){resumeZones("Zone drawing cancelled.");return true;}
    const s=state.data.scene_size;
    const x=Math.min(z.start.x,z.end.x)/s.width,y=Math.min(z.start.y,z.end.y)/s.height;
    const width=Math.abs(z.start.x-z.end.x)/s.width,height=Math.abs(z.start.y-z.end.y)/s.height;
    if(width<.005||height<.005){resumeZones("Zone is too small. Draw a larger rectangle.",true);return true;}
    const id=Quality.uniqueId(draftZones,"zone");
    draftZones.push({id,name:"Zone "+(draftZones.length+1),kind:"any",filters:"",x,y,width,height});
    resumeZones("Zone added to draft. Name it and save zones.");return true;
  }
  function cancelDrawing(){if(!drawingMode)return false;resumeZones("Zone drawing cancelled.");return true;}
  function paint(cx,s,scale){
    if(!$("showZones").checked&&!drawingMode)return;
    const zones=draftZones??savedZones?.zones??[];
    cx.save();cx.lineWidth=1.5/scale;cx.font="bold "+12/scale+"px sans-serif";cx.textBaseline="top";
    for(const z of zones){
      if(![z.x,z.y,z.width,z.height].every(Number.isFinite)||z.width<=0||z.height<=0)continue;
      const x=z.x*s.width,y=z.y*s.height,w=z.width*s.width,h=z.height*s.height,clr=z.kind==="decoration"?"#ad7a38":z.kind==="target"?"#366e95":"#376b48";
      cx.fillStyle=clr+"35";cx.strokeStyle=clr;cx.setLineDash([5/scale,3/scale]);cx.fillRect(x,y,w,h);cx.strokeRect(x,y,w,h);cx.setLineDash([]);
      cx.fillStyle="#fff";const label=z.name||"Zone",tw=Math.min(w,cx.measureText(label).width+8/scale);cx.fillRect(x,y,tw,16/scale);cx.fillStyle=clr;cx.fillText(label,x+3/scale,y+2/scale,Math.max(1,tw-5/scale));
    }
    if(zoneDrag){
      const a=zoneDrag.start,b=zoneDrag.end,x=Math.min(a.x,b.x),y=Math.min(a.y,b.y),w=Math.abs(b.x-a.x),h=Math.abs(b.y-a.y);
      cx.fillStyle="#4f9c6550";cx.strokeStyle="#2f7045";cx.fillRect(x,y,w,h);cx.strokeRect(x,y,w,h);
    }
    cx.restore();
  }
  const descriptions={
    targetCount:"Distinct target images",decorationCount:"Decorations",concealCount:"Partially hidden targets",minSize:"Target size min (px)",maxSize:"Target size max (px)",
    decorationMin:"Decoration size min (px)",decorationMax:"Decoration size max (px)",rotation:"Maximum rotation (±°)",spacing:"Target gap (px)",minimumVisible:"Minimum visible (%)",
    concealMin:"Concealment min (%)",concealMax:"Concealment max (%)",mobileMin:"Min. estimated phone size (px)",alternatives:"Alternate spots per target",
    edgeMargin:"Scene edge margin (px)",decorationSpacing:"Decoration gap (px)",minCenterDistance:"Min. target center distance (px)"
  };
  function formGroup(root,title,keys,open){
    const details=node("details","generator-section");details.open=open;
    details.append(node("summary","",title));
    const grid=node("div","generator-grid");details.append(grid);root.append(details);
    for(const key of keys){
      const l=node("label","",descriptions[key]),input=node("input");input.type="number";input.min=M.limits[key][0];input.max=M.limits[key][1];input.step=1;form[key]=input;l.append(input);grid.append(l);
    }
    return grid;
  }
  function control(grid,key,label,options){
    const l=node("label","",label),select=node("select");
    for(const [value,label] of options)select.append(new Option(label,value));
    form[key]=select;l.append(select);grid.append(l);
  }
  function checkControl(grid,key,label){
    const l=node("label","check"),check=node("input");check.type="checkbox";form[key]=check;l.append(check,document.createTextNode(label));grid.append(l);
  }
  function fill(c){
    for(const key of [...Object.keys(descriptions),"distribution","similarity"])form[key].value=c[key];
    form.useZones.checked=c.useZones;form.relativeSize.checked=c.relativeSize;
  }
  function renderForm(c){
    const root=$("generatorSettings");root.replaceChildren();form={};
    const preset=node("label","","Generation preset"),select=node("select");preset.append(select);root.append(preset);form.preset=select;
    const actions=node("div","buttons"),name=node("input");name.type="text";name.maxLength=60;name.placeholder="Name a custom preset";name.setAttribute("aria-label","Custom preset name");
    const save=button("Save preset",()=>{
      try{
        const value=name.value.trim();
        if(customPresets.some(p=>p.name.toLowerCase()===value.toLowerCase())&&!confirm("Replace the saved preset "+value+"?"))return;
        const updated=T.savePreset(customPresets,value,collect(false));localStorage.setItem(PRESETS_KEY,JSON.stringify(updated));customPresets=updated;
        refreshPresets("user:"+value);setMessage("generatorStatus","Saved preset: "+value);
      }catch(e){setMessage("generatorStatus",e.message,true);}
    });
    const remove=button("Delete preset",()=>{
      const current=select.value.startsWith("user:")?select.value.slice(5):null;
      if(!current||!confirm("Delete preset "+current+"?"))return;
      try{const updated=T.deletePreset(customPresets,current);localStorage.setItem(PRESETS_KEY,JSON.stringify(updated));customPresets=updated;refreshPresets("custom");setMessage("generatorStatus","Preset deleted.");}
      catch(e){setMessage("generatorStatus",e.message,true);}
    },"danger");
    actions.append(name,save,remove);root.append(actions);
    const shared=T.presetList(state.boot.config.generator_presets);
    function refreshPresets(value="custom"){
      select.replaceChildren(...[["custom","Custom / last used"],["relaxed","Relaxed exploration"],["explorer","Standard adventure"],["expert","Expert challenge"]].map(([key,label])=>new Option(label,key)));
      for(const p of shared)select.append(new Option(p.name+" (project)","project:"+p.name));
      for(const p of customPresets)select.append(new Option(p.name,"user:"+p.name));
      select.value=value;remove.disabled=!value.startsWith("user:");
    }
    refreshPresets();
    select.onchange=()=>{
      const value=select.value,entry=value.startsWith("user:")?customPresets.find(v=>v.name===value.slice(5)):value.startsWith("project:")?shared.find(v=>v.name===value.slice(8)):null;
      const chosen=entry?.settings||M.presets[value]||c;
      fill(M.settings(chosen));name.value=entry?.name||"";remove.disabled=!value.startsWith("user:");
    };
    const basic=formGroup(root,"Objects and difficulty",["targetCount","decorationCount","concealCount"],true);
    control(basic,"similarity","Visual similarity",[["balanced","Balanced / random"],["varied","Prefer distinct palettes"],["similar","Prefer similar palettes"]]);
    const placement=formGroup(root,"Placement and size",["minSize","maxSize","decorationMin","decorationMax","rotation","spacing","edgeMargin","decorationSpacing","minCenterDistance"],false);
    control(placement,"distribution","Distribution",[["spread","Spread across the scene"],["random","Random valid positions"]]);
    checkControl(placement,"relativeSize","Scale pixel settings to background (1080 px reference)");
    checkControl(placement,"useZones","Use saved placement zones");
    formGroup(root,"Concealment and replay",["minimumVisible","concealMin","concealMax","mobileMin","alternatives"],false);
    const seed=node("label","","Seed (repeatable layout)"),seedRow=node("div","seed-row"),input=node("input");input.type="text";input.maxLength=100;input.value="";input.placeholder="Blank = fresh random layout";form.seed=input;seedRow.append(input,button("New seed",()=>input.value=newSeed()));seed.append(seedRow);root.append(seed);
    root.append(node("p","help","Size is the longest sprite edge. Similarity compares sampled color, aspect and opacity, not object meaning. Phone-size and visibility are estimates."));
    fill(c);
  }
  function collect(seedRequired=true){
    const c={};for(const k of Object.keys(descriptions))c[k]=form[k].value===""?NaN:Number(form[k].value);
    for(const k of ["similarity","distribution"])c[k]=form[k].value;
    c.seed=form.seed.value.trim()||(seedRequired?newSeed():"");c.useZones=form.useZones.checked;c.relativeSize=form.relativeSize.checked;return M.settings(c);
  }
  function renderPools(){
    const root=$("generatorPools");root.replaceChildren();
    for(const [kind,title] of [["object","Target pool"],["decoration","Decoration pool"]]){
      const section=node("section","generator-pool"),h=node("div","zone-card-heading"),count=node("span","muted");
      h.append(node("h3","",title),count);section.append(h);
      const search=node("input");search.type="search";search.placeholder="Filter by name or folder";search.setAttribute("aria-label","Filter "+title);search.value=filters[kind];
      const buttons=node("div","buttons"),list=node("div","generator-asset-list");
      const matches=()=>state.boot.assets[kind].filter(p=>p.toLowerCase().includes(filters[kind].toLowerCase()));
      function showRows(){
        list.replaceChildren();count.textContent=pool[kind].size+" selected";
        for(const p of matches()){
          const label=node("label","generator-asset-row"),check=node("input");check.type="checkbox";check.checked=pool[kind].has(p);
          const img=node("img");img.src=assetURL(p);img.alt="";img.loading="lazy";
          check.onchange=()=>{if(check.checked)pool[kind].add(p);else pool[kind].delete(p);count.textContent=pool[kind].size+" selected";};
          label.title=p;label.append(check,img,node("span","",p.replace(/^res:\/\/assets\//,"")));list.append(label);
        }
        if(!matches().length)list.append(node("p","help","No matching assets."));
      }
      search.oninput=()=>{filters[kind]=search.value;showRows();};
      buttons.append(button("Select matching",()=>{matches().forEach(p=>pool[kind].add(p));showRows();}),button("Clear",()=>{pool[kind].clear();showRows();}));
      section.append(search,buttons,list);if(kind==="decoration")section.append(node("p","help","Decoration images may repeat, but any image chosen as a target is excluded from decorations. Targets are distinct."));
      root.append(section);showRows();
    }
  }
  function renderBatchSetup(){
    const root=$("batchSetup");root.replaceChildren();root.hidden=!batchMode;
    if(!batchMode)return;
    root.append(node("h3","","Backgrounds"));
    const search=node("input");search.type="search";search.placeholder="Filter backgrounds by name/folder";search.setAttribute("aria-label","Filter backgrounds");
    const list=node("div","generator-asset-list batch-bg-list"),actions=node("div","buttons"),count=node("strong","muted");
    const matches=()=>state.boot.assets.background.filter(p=>p.toLowerCase().includes(search.value.toLowerCase()));
    function render(){
      list.replaceChildren();count.textContent=batchBackgrounds.size+" selected · "+(batchBackgrounds.size*batchPer)+"/"+T.batchLimit(state.boot.config)+" levels";
      for(const p of matches()){
        const l=node("label","generator-asset-row"),cb=node("input"),img=node("img");cb.type="checkbox";cb.checked=batchBackgrounds.has(p);img.src=assetURL(p);img.loading="lazy";img.alt="";
        cb.onchange=()=>{if(cb.checked)batchBackgrounds.add(p);else batchBackgrounds.delete(p);count.textContent=batchBackgrounds.size+" selected · "+batchBackgrounds.size*batchPer+"/"+T.batchLimit(state.boot.config)+" levels";};
        l.append(cb,img,node("span","",p.replace(/^res:\/\/assets\//,"")));list.append(l);
      }
      if(!matches().length)list.append(node("p","help","No matching backgrounds."));
    }
    search.oninput=render;actions.append(button("Select matching",()=>{matches().forEach(p=>batchBackgrounds.add(p));render();}),button("Clear",()=>{batchBackgrounds.clear();render();}),count);
    const per=node("label","","Variants per background"),num=node("input");num.type="number";num.min=1;num.max=10;num.step=1;num.value=batchPer;num.oninput=()=>{batchPer=Number(num.value);count.textContent=batchBackgrounds.size+" selected · "+batchBackgrounds.size*batchPer+"/"+T.batchLimit(state.boot.config)+" levels";};per.append(num);
    root.append(search,actions,list,per,node("p","help","Each background uses its own source dimensions and saved placement zones. Generated drafts do not replace the current editor scene."));
    render();
  }
  async function openGenerator(bulk=false){
    if((!bulk&&!bg())||!state.boot||state.busy||state.mode!=="edit"||drawingMode||inFlight)return;
    inFlight=true;batchMode=bulk;refresh();
    try{
      const data=bulk?null:await loadZones(true);
      batchBackgrounds=new Set(bg()?[bg()]:[]);batchPer=1;batchResults=[];batchOpen=null;batchRegistryErrors=[];batchVersion=state.boot.registry.version;
      $("generatorTitle").textContent=bulk?"Bulk generate levels":"Generate level";
      $("generatorIntro").textContent=bulk?"Create candidate levels, review their artwork and validation, then save only approved levels.":"Select asset pools and generation rules. The current scene is replaced only after validation; Undo restores it.";
      $("generatorRun").textContent=bulk?"Generate previews":"Generate & validate";$("batchReview").hidden=true;$("batchReview").replaceChildren();delete $("batchReview").dataset.destination;
      $("generatorStop").hidden=true;
      pool={object:new Set(assetSelection),decoration:new Set(decorationSelection)};filters={object:"",decoration:""};
      renderBatchSetup();renderForm(readSettings());renderPools();setMessage("generatorStatus","");
      $("generatorZoneSummary").textContent=bulk?"Each selected background loads its own saved zones.":data.zones.length?data.zones.length+" saved zones for this background. Unmatched files are not placed when zones are enabled.":"No saved zones: the entire scene is available. Use Placement zones to define reusable regions.";
      $("generatorDialog").showModal();
    }catch(e){status(e.message,"error");}
    finally{inFlight=false;refresh();}
  }
  function closeGenerator(){
    if(inFlight)return;
    if(batchResults.length&&!confirm("Discard these unsaved generation previews?"))return;
    batchResults=[];$("generatorDialog").close();
  }
  $("generateLevel").onclick=()=>openGenerator(false);$("generateBatch").onclick=()=>openGenerator(true);
  $("generatorClose").onclick=closeGenerator;$("generatorCancel").onclick=closeGenerator;
  $("generatorDialog").addEventListener("cancel",e=>{e.preventDefault();closeGenerator();});
  $("generatorStop").onclick=()=>{batchStopped=true;$("generatorStop").disabled=true;setMessage("generatorStatus","Stopping after the current level…");};
  async function assets(paths,makeHitboxes=false){
    const result=[];
    // Decode sequentially to avoid simultaneous large image allocations.
    for(const p of [...new Set(paths)]){
      const im=await requireImage(p),m=decorationMask({sprite:{path:p}});
      if(!m?.data)throw Error("Cannot read image transparency: "+p);
      const a={path:p,width:im.naturalWidth,height:im.naturalHeight,mask:{data:m.data,w:m.w,h:m.h}};
      if(makeHitboxes){
        const d=G.fit(1000,1000,a.width,a.height);
        a.hitbox=Quality.suggestHitbox(m.data,m.w,m.h,d).hitbox;
      }
      result.push(a);
    }
    return result;
  }
  const nextPaint=()=>new Promise(resolve=>setTimeout(resolve,20));
  function previewCanvas(data,edge,highlight=false){
    const canvas=node("canvas","batch-canvas");canvas.setAttribute("aria-label","Preview of "+data.name);
    const s=data.scene_size,scale=edge/Math.max(s.width,s.height);
    canvas.width=Math.max(1,Math.round(s.width*scale));canvas.height=Math.max(1,Math.round(s.height*scale));
    const cx=canvas.getContext("2d");cx.scale(canvas.width/s.width,canvas.height/s.height);cx.fillStyle="#e2e7df";cx.fillRect(0,0,s.width,s.height);
    const bg=image(data.background);if(ready(bg))cx.drawImage(bg,0,0,s.width,s.height);
    function drawItem(d){
      const im=image(d.sprite?.path);if(!ready(im))return;
      const dim=G.fit(d.sprite.width??im.naturalWidth,d.sprite.height??im.naturalHeight,im.naturalWidth,im.naturalHeight),p=G.center(d,s);
      cx.save();cx.translate(p.x,p.y);cx.rotate((d.rotation_degrees??0)*Math.PI/180);cx.globalAlpha=d.opacity??1;cx.drawImage(im,-dim.width/2,-dim.height/2,dim.width,dim.height);cx.restore();
    }
    D.ordered(data,"background").forEach(drawItem);data.targets.forEach(drawItem);D.ordered(data,"foreground").forEach(drawItem);
    if(highlight){
      cx.lineWidth=2/scale;cx.strokeStyle="#ffffff";cx.setLineDash([4/scale,3/scale]);
      for(const t of data.targets){const r=Quality.rect(t,s,D.original(t));cx.strokeRect(r.left,r.top,r.width,r.height);}
      cx.setLineDash([]);
    }
    return canvas;
  }
  const D=DecorationModel;
  function renderBatchReview(){
    const root=$("batchReview");root.hidden=!batchResults.length;root.replaceChildren();
    if(!batchResults.length)return;
    const good=batchResults.filter(r=>r.data&&!r.errors.length),count=node("strong","muted");
    root.append(node("h3","","Review generated levels"));
    if(batchRegistryErrors.length)root.append(node("p","quality-warning","Existing registry warnings: "+batchRegistryErrors.join("; ")+". You can save drafts; fix the registry before registering."));
    const actions=node("div","buttons"),approve=button("Approve all passing",()=>{good.forEach(r=>r.approved=true);renderBatchReview();}),clear=button("Clear approval",()=>{good.forEach(r=>r.approved=false);renderBatchReview();});
    actions.append(approve,clear,count);root.append(actions);
    const detail=node("div","batch-preview-detail");root.append(detail);
    function showDetail(row){
      batchOpen=row;detail.replaceChildren();
      if(!row?.data)return;
      const outline=node("label","check"),cb=node("input");cb.type="checkbox";outline.append(cb,document.createTextNode("Show target outlines"));
      const preview=node("div","batch-large-preview");preview.append(previewCanvas(row.data,640));
      cb.onchange=()=>preview.replaceChildren(previewCanvas(row.data,640,cb.checked));
      detail.append(node("h3","",row.data.name+" · "+row.data.id),outline,preview,node("p","help","Original arrangement · "+row.data.targets.length+" targets · "+row.data.decorations.length+" decorations · Seed: "+row.seed));
      for(const issue of [...(row.report?.issues||[]).map(i=>i.message),...row.warnings,...row.errors].slice(0,30))detail.append(node("p","help",issue));
    }
    if(batchOpen?.data)showDetail(batchOpen);
    const cards=node("div","batch-cards");root.append(cards);
    const saveRow=node("div","batch-save"),destination=node("select"),save=button("Save approved levels",()=>saveBatch(destination.value),"primary");
    destination.setAttribute("aria-label","Save approved levels to");
    destination.append(new Option("Unregistered drafts",""));
    for(const c of state.boot.registry.data.categories)destination.append(new Option(c.name+" · disabled levels",c.id));
    destination.value=root.dataset.destination||"";destination.onchange=()=>root.dataset.destination=destination.value;
    saveRow.append(destination,save);root.append(saveRow,node("p","help","No level is enabled automatically. Review on device before enabling registered levels."));
    function updateCount(){const n=good.filter(r=>r.approved).length;count.textContent=n+" approved · "+good.length+" passed · "+(batchResults.length-good.length)+" failed";save.disabled=!n||inFlight;}
    for(const row of batchResults){
      const card=node("article","batch-card"),head=node("div","zone-card-heading"),label=node("label","check");
      const cb=node("input");cb.type="checkbox";cb.checked=!!row.approved;cb.disabled=!row.data||!!row.errors.length;cb.onchange=()=>{row.approved=cb.checked;updateCount();};
      label.append(cb,document.createTextNode(row.plan.name));head.append(label,node("span",row.errors.length?"quality-warning":"quality-ok",row.errors.length?"FAIL":"PASS"));card.append(head);
      if(row.data){
        const b=button("",()=>{showDetail(row);detail.scrollIntoView({block:"nearest"});},"batch-preview-button");b.setAttribute("aria-label","Enlarge "+row.plan.name);b.title="Click to enlarge and inspect";b.append(previewCanvas(row.data,200));card.append(b);
        const st=row.report.stats;
        card.append(node("p","help",row.plan.id+" · "+st.targets+" targets · "+st.minimumVisible+"% min. visible · "+(st.minimumPhonePx??"—")+" px"));
        if(row.report.warnings||row.warnings.length)card.append(node("p","help quality-warning",(row.report.warnings+row.warnings.length)+" review warning(s)"));
      }
      for(const e of row.errors.slice(0,4))card.append(node("p","quality-warning help",e));
      cards.append(card);
    }
    updateCount();
  }
  function checkBody(body){
    if(new TextEncoder().encode(JSON.stringify(body)).length>4*1024*1024-1024)throw Error("Batch is too large to submit safely. Approve or generate fewer levels at a time.");
    return body;
  }
  async function saveBatch(category){
    if(inFlight||state.busy)return;
    const approved=batchResults.filter(r=>r.approved&&r.data&&!r.errors.length);
    if(!approved.length)return;
    if(!confirm("Save "+approved.length+" approved level(s) "+(category?"as disabled in the chosen category":"as unregistered drafts")+"? Existing levels and unsaved editor work stay unchanged."))return;
    inFlight=true;const dialog=$("generatorDialog");disableDialog(dialog,true);
    await busy(async()=>{
      try{
        setMessage("generatorStatus","Revalidating and saving approved levels…");
        const response=await api("/api/save-generated-batch",checkBody({levels:approved.map(r=>r.data),registry_version:batchVersion,category:category||null}));
        state.boot.levels.push(...response.levels.map(({id,path,name})=>({id,path,name})));state.boot.registry=response.registry;syncCategory();
        batchResults=[];dialog.close();status(response.message,"good");
      }catch(e){setMessage("generatorStatus",e.message,true);}
      finally{inFlight=false;disableDialog(dialog,false);if(dialog.open)renderBatchReview();}
    });
  }
  async function runBatch(c,obj,props,plan){
    batchResults=[];batchOpen=null;batchRegistryErrors=[];batchStopped=false;$("batchReview").hidden=true;
    const cache=new Map();
    for(const [i,item] of plan.drafts.entries()){
      if(batchStopped)break;
      setMessage("generatorStatus","Generating "+(i+1)+"/"+plan.drafts.length+" · "+item.name+"…");await nextPaint();
      const row={plan:item,seed:item.seed,data:null,report:null,errors:[],warnings:[],approved:false};batchResults.push(row);
      try{
        if(!cache.has(item.background)){
          const im=await requireImage(item.background),zones= c.useZones?(await api("/api/zones?background="+encodeURIComponent(item.background))).zones:[];
          cache.set(item.background,{asset:{path:item.background,width:im.naturalWidth,height:im.naturalHeight},zones});
        }
        const entry=cache.get(item.background),difficulty=state.boot.config.default_difficulty||"explorer";
        const draft=T.createDraft(item,entry.asset,state.boot.config,difficulty);
        const generated=M.generate(draft,obj,props,entry.zones,{...c,seed:item.seed},state.boot.config.quality);
        row.report=T.audit(generated.data,[...obj,...props,entry.asset],state.boot.config.quality,c);row.data=generated.data;
        if(row.report.errors)row.errors.push(...row.report.issues.filter(e=>e.severity==="error").map(e=>e.message));
      }catch(e){row.errors.push(e.message);}
    }
    $("generatorStop").hidden=true;
    const valid=batchResults.filter(v=>v.data&&!v.errors.length);
    if(valid.length){
      setMessage("generatorStatus","Checking "+valid.length+" candidate(s) in Godot…");
      try{
        const response=await api("/api/validate-generated-batch",checkBody({levels:valid.map(v=>v.data),registry_version:batchVersion}));
        batchRegistryErrors=response.registry_errors||[];
        for(const row of response.rows){valid[row.index].errors.push(...row.errors);valid[row.index].warnings.push(...row.warnings);}
      }catch(e){for(const row of valid)row.errors.push("Godot validation: "+e.message);}
    }
    setMessage("generatorStatus",(batchStopped?"Stopped. ":"")+"Review "+batchResults.length+" candidate(s). Nothing has been saved. Batch seed: "+plan.seed);
  }
  async function openAudit(){
    if(state.busy||!state.data||state.mode!=="edit")return;
    const root=reportDialog("Detailed level quality"),data=G.clone(state.data);
    root.append(node("p","help","Loading scene artwork and checking selectable areas…"));
    await busy(async()=>{
      const assetsRead=[];
      const paths=[...new Set([...(data.targets||[]),...(data.decorations||[])].map(t=>t.sprite?.path).filter(Boolean))];
      for(const path of paths){try{assetsRead.push(...await assets([path]));}catch{}}
      if(data.background){try{const im=await requireImage(data.background);assetsRead.push({path:data.background,width:im.naturalWidth,height:im.naturalHeight});}catch{}}
      const config={...(state.boot.config.quality||{})};
      if(prefs.visibilityWarningPercent!==null)config.min_visible_fraction=prefs.visibilityWarningPercent/100;
      const r=T.audit(data,assetsRead,config);
      let validation,engineOk=true;
      try{await api("/api/validate",{data});validation="Godot structural validation passed.";}catch(e){validation=e.message;engineOk=false;}
      root.replaceChildren();qualitySummary(root,[["Targets",r.stats.targets],["Decorations",r.stats.decorations],["Checked slots",r.stats.slots],["Errors",r.errors],["Warnings",r.warnings],["Godot",engineOk?"PASS":"FAIL"],["Min. visible",r.stats.minimumVisible+"%"],["Min. phone px",r.stats.minimumPhonePx??"—"]]);
      root.append(node("p",engineOk?"help":"help quality-warning",validation),node("p","help","Estimates use actual decoded alpha masks and conservative rotated bounds. Alternative slot overlaps are warnings; the replay solver still prevents simultaneous conflicts."));
      for(const issue of r.issues.slice(0,250)){
        const line=node("div","audit-issue "+(issue.severity==="error"?"quality-warning":""));
        line.append(node("span","",issue.severity.toUpperCase()+": "+issue.message));
        if(issue.id&&allItems().some(t=>t.id===issue.id))line.append(button("Inspect",()=>{$("qualityDialog").close();selectTarget(issue.id);$("showOverlap").checked=true;draw();}));
        root.append(line);
      }
      if(r.issues.length>250)root.append(node("p","help","More issues in the copyable report."));
      if(!r.issues.length&&engineOk)root.append(node("p","quality-ok","No quality flags found."));
      setQualityText([data.name,validation,...r.issues.map(v=>v.severity.toUpperCase()+": "+v.message)]);
    });
  }
  $("generatorRun").onclick=async()=>{
    if(inFlight||state.busy)return;
    let c,plan;
    try{
      c=collect();
      if(batchMode)plan=T.planBatch([...batchBackgrounds],batchPer,state.boot,state.data?.id,c.seed);
      if(pool.object.size<c.targetCount)throw Error("Select at least "+c.targetCount+" distinct targets.");
      if(c.decorationCount&&!pool.decoration.size)throw Error("Select a decoration pool or set decoration count to zero.");
      if(pool.object.size>200||pool.decoration.size>200)throw Error("Select at most 200 images per pool to keep generation responsive.");
    }catch(e){setMessage("generatorStatus",e.message,true);return;}
    if(batchMode&&batchResults.length&&!confirm("Replace the unsaved generation previews?"))return;
    if(!batchMode&&allItems().length&&!confirm("Replace the current level's targets, decorations and replay spots? You can undo this before saving."))return;
    const dialog=$("generatorDialog");inFlight=true;disableDialog(dialog,true);
    if(batchMode){batchStopped=false;$("generatorStop").hidden=false;$("generatorStop").disabled=false;}
    await busy(async()=>{
      try{
        setMessage("generatorStatus","Loading images and building alpha masks…");
        const obj=await assets([...pool.object].sort(),true),props=await assets(c.decorationCount?[...pool.decoration].sort():[]);
        if(batchMode){
          batchVersion=state.boot.registry.version;
          if(batchStopped){setMessage("generatorStatus","Generation stopped before creating previews.");return;}
          await runBatch(c,obj,props,plan);persist(c);return;
        }
        setMessage("generatorStatus","Finding safe placements and checking visibility…");await nextPaint();
        const generated=M.generate(state.data,obj,props,savedZones?.zones||[],c,state.boot.config.quality);
        const bgImage=await requireImage(state.data.background);
        const checked=T.audit(generated.data,[...obj,...props,{path:state.data.background,width:bgImage.naturalWidth,height:bgImage.naturalHeight}],state.boot.config.quality,c);
        if(checked.errors)throw Error(checked.issues.filter(v=>v.severity==="error").map(v=>v.message).join("\n"));
        setMessage("generatorStatus","Validating with Godot…");await api("/api/validate",{data:generated.data});
        const before=snapshot("Generate level");
        state.data=generated.data;state.selected=null;state.hitEdit=false;state.point=-1;state.placing=null;state.duplicating=null;state.polygon=null;
        lockedDecorations.clear();record(before);persist({...c,seed:generated.seed});
        dialog.close();status("Generated "+generated.data.targets.length+" targets, "+generated.data.decorations.length+" decorations and "+generated.concealed+" partially concealed originals. Seed: "+generated.seed+". Review, then save.","good");
      }catch(e){setMessage("generatorStatus",e.message+"\nNo scene changes were applied.",true);}
      finally{inFlight=false;disableDialog(dialog,false);$("generatorStop").hidden=true;if(batchMode&&dialog.open){renderBatchReview();if(batchResults.length)$("batchReview").scrollIntoView({block:"start"});}}
    });
  };
  $("regenerateTarget").onclick=()=>{
    const t=selected();if(!t||state.busy||inFlight||state.mode!=="edit")return;
    busy(async()=>{
      const c=readSettings();c.seed=newSeed();const z=await loadZones(true);
      status("Finding a new safe position for "+t.name+"…");
      const paths=allItems().map(x=>x.sprite?.path).filter(Boolean),items=await assets(paths);
      await nextPaint();
      const next=M.regenerate(state.data,t.id,items,z.zones,c,state.boot.config.quality);
      await api("/api/validate",{data:next});
      const before=snapshot("Relocate "+t.name);state.data=next;state.selected=t.id;state.placing=null;state.duplicating=null;state.point=-1;state.polygon=null;state.hitEdit=false;record(before);
      status("Relocated "+t.name+". Other objects and decorations are unchanged.","good");
    });
  };
  globalThis.GeneratorUI={refresh,paint,drawing,pointerDown,pointerMove,pointerEnd,cancelDrawing,zoneDirty,openAudit,batchDirty:()=>batchMode&&batchResults.length>0};
  refresh();
})();
