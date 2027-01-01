/* Level generator & reusable placement-zone editor. Runs only on the local editor. */
(function(){
  const M=LevelGenerator, KEY="curious-eyes.editor.generator.v1";
  let background=null,savedZones=null,draftZones=null,drawingMode=false,zoneDrag=null,inFlight=false,form=null,zoneRequest=0;
  let pool={object:new Set(),decoration:new Set()},filters={object:"",decoration:""};
  function readSettings(){
    let cached={};
    try{cached=JSON.parse(localStorage.getItem(KEY))||{};}catch{}
    const raw=state.boot?.config?.generator;
    try{return M.settings({...M.defaults,...(raw&&typeof raw==="object"?raw:{}),...cached});}
    catch{return M.settings();}
  }
  function persist(c){try{localStorage.setItem(KEY,JSON.stringify(c));}catch{}}
  const newSeed=()=>globalThis.crypto?.randomUUID?.()||String(Date.now())+"-"+Math.random().toString(36).slice(2,9);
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
    decorationMin:"Decoration size min (px)",decorationMax:"Decoration size max (px)",rotation:"Maximum rotation (±°)",spacing:"Target spacing (scene px)",minimumVisible:"Minimum visible (%)",
    concealMin:"Concealment min (%)",concealMax:"Concealment max (%)",mobileMin:"Minimum estimated phone size (px)",alternatives:"Alternate spots per target"
  };
  function renderForm(c){
    const root=$("generatorSettings");root.replaceChildren();form={};
    const preset=node("label","","Generation preset");const select=node("select");
    for(const [v,label] of [["custom","Custom / last used"],["relaxed","Relaxed"],["explorer","Explorer"],["expert","Expert"]]){const o=node("option","",label);o.value=v;select.append(o);}
    preset.append(select);root.append(preset);
    const grid=node("div","generator-grid");
    for(const [key,label] of Object.entries(descriptions)){
      const l=node("label","",label),input=node("input");input.type="number";input.min=M.limits[key][0];input.max=M.limits[key][1];input.step=1;input.value=c[key];form[key]=input;l.append(input);grid.append(l);
    }
    const seed=node("label","","Seed (repeatable layout)");const seedRow=node("div","seed-row"),input=node("input");input.type="text";input.maxLength=100;input.value=c.seed;input.placeholder="Blank generates a new seed";form.seed=input;seedRow.append(input,button("New seed",()=>input.value=newSeed()));seed.append(seedRow);grid.append(seed);
    const zone=node("label","check"),check=node("input");check.type="checkbox";check.checked=c.useZones;form.useZones=check;zone.append(check,document.createTextNode("Use saved placement zones"));grid.append(zone);
    root.append(grid,node("p","help","Sizes are longest sprite edges in scene pixels. The phone-size check is a geometric estimate; increase sizes for narrow artwork."));
    select.onchange=()=>{
      const presetValues={relaxed:{minSize:120,maxSize:230,rotation:10,spacing:18,minimumVisible:85,concealMin:5,concealMax:15,mobileMin:30,alternatives:1},explorer:{minSize:90,maxSize:165,rotation:30,spacing:10,minimumVisible:60,concealMin:10,concealMax:40,mobileMin:24,alternatives:3},expert:{minSize:70,maxSize:160,rotation:60,spacing:5,minimumVisible:45,concealMin:20,concealMax:50,mobileMin:18,alternatives:3}}[select.value];
      if(presetValues)for(const [k,v] of Object.entries(presetValues))form[k].value=v;
    };
  }
  function collect(){
    const c={};for(const k of Object.keys(descriptions))c[k]=form[k].value===""?NaN:Number(form[k].value);
    c.seed=form.seed.value.trim()||newSeed();c.useZones=form.useZones.checked;return M.settings(c);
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
      section.append(search,buttons,list);if(kind==="decoration")section.append(node("p","help","Decoration images can be reused. Target images are selected without replacement."));
      root.append(section);showRows();
    }
  }
  async function openGenerator(){
    if(!bg()||state.busy||drawingMode||inFlight)return;
    inFlight=true;refresh();
    try{
      const data=await loadZones(true);
      pool={object:new Set(assetSelection),decoration:new Set(decorationSelection)};filters={object:"",decoration:""};
      renderForm(readSettings());renderPools();setMessage("generatorStatus","");
      $("generatorZoneSummary").textContent=data.zones.length?data.zones.length+" saved zones for this background. Unmatched files are not placed when zones are enabled.":"No saved zones: the entire scene is available. Use Placement zones to define reusable regions.";
      $("generatorDialog").showModal();
    }catch(e){status(e.message,"error");}
    finally{inFlight=false;refresh();}
  }
  function closeGenerator(){if(!inFlight)$("generatorDialog").close();}
  $("generateLevel").onclick=openGenerator;$("generatorClose").onclick=closeGenerator;$("generatorCancel").onclick=closeGenerator;
  $("generatorDialog").addEventListener("cancel",e=>{e.preventDefault();closeGenerator();});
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
  $("generatorRun").onclick=async()=>{
    if(inFlight||state.busy)return;
    let c;
    try{
      c=collect();
      if(pool.object.size<c.targetCount)throw Error("Select at least "+c.targetCount+" distinct targets.");
      if(c.decorationCount&&!pool.decoration.size)throw Error("Select a decoration pool or set decoration count to zero.");
      if(pool.object.size>200||pool.decoration.size>200)throw Error("Select at most 200 images per pool to keep generation responsive.");
    }catch(e){setMessage("generatorStatus",e.message,true);return;}
    if(allItems().length&&!confirm("Replace the current level's targets, decorations and replay spots? You can undo this before saving."))return;
    const dialog=$("generatorDialog");inFlight=true;disableDialog(dialog,true);
    await busy(async()=>{
      try{
        setMessage("generatorStatus","Loading images and building alpha masks…");
        const obj=await assets([...pool.object].sort(),true),props=await assets(c.decorationCount?[...pool.decoration].sort():[]);
        setMessage("generatorStatus","Finding safe placements and checking visibility…");await nextPaint();
        const generated=M.generate(state.data,obj,props,savedZones?.zones||[],c,state.boot.config.quality);
        setMessage("generatorStatus","Validating with Godot…");await api("/api/validate",{data:generated.data});
        const before=snapshot("Generate level");
        state.data=generated.data;state.selected=null;state.hitEdit=false;state.point=-1;state.placing=null;state.duplicating=null;state.polygon=null;
        lockedDecorations.clear();record(before);persist({...c,seed:generated.seed});
        dialog.close();status("Generated "+generated.data.targets.length+" targets, "+generated.data.decorations.length+" decorations and "+generated.concealed+" partially concealed originals. Seed: "+generated.seed+". Review, then save.","good");
      }catch(e){setMessage("generatorStatus",e.message+"\nNo scene changes were applied.",true);}
      finally{inFlight=false;disableDialog(dialog,false);}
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
  globalThis.GeneratorUI={refresh,paint,drawing,pointerDown,pointerMove,pointerEnd,cancelDrawing,zoneDirty};
  refresh();
})();
