/* Step 82: editor-only generation presets, quality audit, and bulk planning. */
(function(root){
  const G=typeof module!=="undefined"?require("./geometry.js"):root.G;
  const Q=typeof module!=="undefined"?require("./quality.js"):root.Quality;
  const M=typeof module!=="undefined"?require("./level_generator.js"):root.LevelGenerator;
  const D=typeof module!=="undefined"?require("./decoration_model.js"):root.DecorationModel;
  const DEFAULT_BATCH_LIMIT=20, MAX_BATCH_LIMIT=40, MAX_PRESETS=30;
  const batchLimit=config=>{
    const v=config?.generator?.batchLimit;
    return Number.isInteger(v)&&v>=1&&v<=MAX_BATCH_LIMIT?v:DEFAULT_BATCH_LIMIT;
  };
  function cleanPreset(raw){
    const c=M.settings(raw),out={};
    for(const k of Object.keys(M.defaults))out[k]=k==="seed"?"":c[k];
    return out;
  }
  function presetList(raw){
    const result=[];
    if(!Array.isArray(raw))return result;
    for(const item of raw.slice(0,MAX_PRESETS)){
      if(!item||typeof item.name!=="string")continue;
      const name=item.name.trim().slice(0,60);
      if(!name||result.some(v=>v.name.toLowerCase()===name.toLowerCase()))continue;
      try{result.push({name,settings:cleanPreset(item.settings)});}catch{}
    }
    return result;
  }
  function savePreset(raw,name,settings){
    const rows=presetList(raw);name=String(name).trim();
    if(!name||name.length>60)throw Error("Enter a preset name (1–60 characters).");
    const found=rows.findIndex(v=>v.name.toLowerCase()===name.toLowerCase());
    const entry={name,settings:cleanPreset(settings)};
    if(found<0){
      if(rows.length>=MAX_PRESETS)throw Error("Delete a saved preset before creating another.");
      rows.push(entry);
    }else rows[found]=entry;
    return rows;
  }
  function deletePreset(raw,name){return presetList(raw).filter(v=>v.name!==name);}
  const targetPath=t=>t.sprite?.path;
  function usedIds(boot,currentId){
    return new Set([...(boot.levels||[]).map(x=>x.id),...(boot.bin||[]).map(x=>x.id),...(boot.retired_ids||[]),...(boot.registry?.data?.categories||[]).flatMap(x=>x.levels.map(v=>v.id)),currentId].filter(Boolean));
  }
  function planBatch(backgrounds,perBackground,boot,currentId,rawSeed){
    const limit=batchLimit(boot.config),unique=[...new Set(backgrounds)].sort();
    if(!unique.length)throw Error("Select at least one background.");
    if(!Number.isInteger(perBackground)||perBackground<1||perBackground>10)throw Error("Levels per background must be 1–10.");
    if(unique.length*perBackground>limit)throw Error("Batch limit: "+limit+" levels. Select fewer backgrounds or variants.");
    const allowed=new Set(boot.assets?.background||[]);
    if(unique.some(p=>!allowed.has(p)))throw Error("One or more selected backgrounds are no longer available. Refresh assets.");
    const used=usedIds(boot,currentId),paths=new Set([...(boot.levels||[]),...(boot.bin||[]),...(boot.registry?.data?.categories||[]).flatMap(x=>x.levels)].map(x=>x.path)),rootSeed=String(rawSeed||M.freshSeed()).slice(0,70);
    let n=1;
    const drafts=[];
    for(const background of unique)for(let i=0;i<perBackground;i++){
      let id;
      do{id="level_"+String(n++).padStart(3,"0");}while(used.has(id)||paths.has("res://levels/"+id+".json"));
      used.add(id);
      const base=background.split("/").at(-1).replace(/\.[^.]+$/,"").replace(/[_-]+/g," ").replace(/\b\w/g,c=>c.toUpperCase());
      const name=(base||"New level").slice(0,80)+(perBackground>1?" · "+(i+1):"");
      drafts.push({id,name,level_number:Number(id.slice(6)),background,seed:rootSeed+":"+drafts.length,variant:i+1});
    }
    return {drafts,seed:rootSeed};
  }
  function createDraft(plan,background,config,difficulty){
    if(![background.width,background.height].every(v=>Number.isFinite(v)&&v>0))throw Error("Background dimensions unavailable.");
    const data={schema_version:1,id:plan.id,level_number:plan.level_number,name:plan.name,difficulty,scene_size:{width:background.width,height:background.height},background:plan.background,targets:[]};
    if(config.default_hint_limit!==null&&config.default_hint_limit!==undefined)data.hint_limit=config.default_hint_limit;
    return data;
  }
  function hasVisiblePixels(asset){
    const m=asset?.mask;
    if(!m?.data)return null;
    for(let i=3;i<m.data.length;i+=4)if(m.data[i]>=32)return true;
    return false;
  }
  function actualSize(item,asset){
    if(!asset)return {width:item.sprite?.width||0,height:item.sprite?.height||0};
    return G.fit(item.sprite?.width??asset.width,item.sprite?.height??asset.height,asset.width,asset.height);
  }
  function withDimensions(item,asset){
    if(!item.sprite)return item;
    const d=actualSize(item,asset);
    return {...item,sprite:{...item.sprite,width:item.sprite.width??d.width,height:item.sprite.height??d.height}};
  }
  // Audit is non-mutating. Generator runs use their exact settings; authored
  // level checks use the configured quality thresholds and zero edge margin.
  // Bounding-box overlap is deliberately conservative, not a claim about
  // exact polygon intersection or actual phone comfort.
  function audit(level,items,quality={},rules=null){
    const issues=[],rows=[],stats={targets:0,decorations:0,slots:0,concealed:0,minimumVisible:100,minimumPhonePx:null};
    function add(severity,code,message,id=null,slot=null){issues.push({severity,code,message,id,slot});}
    const error=(...a)=>add("error",...a),warn=(...a)=>add("warning",...a);
    const s=level?.scene_size;
    if(!s||![s.width,s.height].every(x=>Number.isFinite(x)&&x>0)){
      error("scene","Invalid scene size.");return {issues,stats,errors:issues.length,warnings:0};
    }
    quality=quality||{};
    const q=Q.config(quality),c=rules?M.effectiveSettings(rules,s):null;
    const minVisible=c?c.minimumVisible/100:Number.isFinite(quality.min_visible_fraction)?Math.max(0,Math.min(1,quality.min_visible_fraction)):.30;
    const mobile=c?c.mobileMin:q.small_target_px,margin=c?.edgeMargin??0;
    const assets=items instanceof Map?items:new Map(items.map(a=>[a.path,a]));
    const targets=Array.isArray(level.targets)?level.targets:[],decorations=Array.isArray(level.decorations)?level.decorations:[];
    stats.targets=targets.length;stats.decorations=decorations.length;
    if(!level.background||!assets.has(level.background))error("missing_background","Background image missing or unreadable: "+(level.background||"(none)"));
    if(!targets.length)error("no_targets","Level has no targets.");
    const ids=new Set(),targetPaths=new Set(),targetNames=new Set(),validTargets=[],slots=[],visibleCache=new Map();
    function common(item){
      if(ids.has(item.id))error("duplicate_id","Duplicate element ID: "+item.id,item.id);
      ids.add(item.id);
      const path=targetPath(item);
      if(path&&!assets.has(path)){error("missing_asset","Missing or unreadable asset: "+path,item.id);return false;}
      if(path&&!visibleCache.has(path))visibleCache.set(path,hasVisiblePixels(assets.get(path)));
      if(path&&visibleCache.get(path)===false){error("invisible_asset","Image is completely transparent: "+path,item.id);return false;}
      return true;
    }
    function checkBounds(box,item,i){
      if(Q.outside(box,s))error("outside_scene",(item.name||item.id)+" outside scene",item.id,i);
      else if(box.left<margin-1e-6||box.top<margin-1e-6||box.right>s.width-margin+1e-6||box.bottom>s.height-margin+1e-6)
        (rules?error:warn)("edge_margin",(item.name||item.id)+" is inside the safety margin.",item.id,i);
    }
    for(const original of targets){
      const t=withDimensions(original,assets.get(targetPath(original))),ok=common(t),p=targetPath(t);
      if(p&&targetPaths.has(p))(rules?error:warn)("duplicate_target_art","Target image reused: "+p,t.id);
      if(p)targetPaths.add(p);
      const name=String(t.name||"").trim().toLowerCase();
      if(name&&targetNames.has(name))warn("duplicate_name","Target name repeated: "+t.name,t.id);
      if(name)targetNames.add(name);
      if(!ok)continue;
      try{
        if(!t.hitbox||!t.position||![t.position.x,t.position.y].every(Number.isFinite))throw Error("invalid geometry");
        const entries=M.allSlots(t,level.randomization?.enabled===true);
        entries.forEach((p,i)=>{
          const rect=Q.rect(t,s,p);
          if(![rect.left,rect.right,rect.top,rect.bottom].every(Number.isFinite))throw Error("invalid geometry");
          checkBounds(rect,t,i);slots.push({id:t.id,name:t.name||t.id,slot:i,rect});stats.slots++;
        });
        validTargets.push(t);
      }catch(e){error("geometry","Invalid target geometry: "+(t.name||t.id),t.id);}
    }
    for(const original of decorations){
      const d=withDimensions(original,assets.get(targetPath(original))),ok=common(d),p=targetPath(d);
      if(p&&targetPaths.has(p))(rules?error:warn)("target_decoration_duplicate","Target artwork also used as decoration: "+p,d.id);
      if(!ok||!d.sprite)continue;
      try{
        const rect=Q.rect(D.asPlacement(d),s,D.original(d));
        if(![rect.left,rect.right,rect.top,rect.bottom].every(Number.isFinite))throw Error("invalid geometry");
        checkBounds(rect,d,null);
        if((d.layer||"foreground")==="foreground"&&(d.opacity??1)>0){
          const mask=M.mask(d,assets.get(p));
          if(!mask)error("unreadable_mask","Cannot estimate coverage from "+p,d.id);
          else rows.push({d,mask});
        }
      }catch(e){error("geometry","Invalid decoration geometry: "+d.id,d.id);}
    }
    const inter=Q.conflicts(slots,120);
    if(inter.base)error("overlap",inter.base+" original target bound overlap pair(s).");
    for(const {a,b} of inter.items.filter(v=>!v.a.slot&&!v.b.slot).slice(0,20))
      warn("overlap_pair",a.name+" overlaps "+b.name+" (conservative bounds).",a.id,a.slot);
    if(inter.total>inter.base)warn("alternate_overlap",(inter.total-inter.base)+" potential replay slot conflict(s); runtime solver prevents simultaneous overlap.");
    for(const t of validTargets)for(const [i,slot] of M.allSlots(t,level.randomization?.enabled===true).entries()){
      const label=(t.name||t.id)+(i?" · spot "+(i+1):"");
      const v=M.fraction(t,slot,s,rows,assets),px=M.mobileSize(t,slot,s,v,assets,q);
      stats.minimumVisible=Math.min(stats.minimumVisible,v*100);
      stats.minimumPhonePx=stats.minimumPhonePx===null?px:Math.min(stats.minimumPhonePx,px);
      if(!i&&v<.999)stats.concealed++;
      if(v<=0)error("fully_hidden",label+" is completely covered.",t.id,i);
      else if(v+1e-8<minVisible)(rules?error:warn)("hidden",label+" only "+Math.round(v*100)+"% visible (min "+Math.round(minVisible*100)+"%).",t.id,i);
      if(px+1e-8<mobile)(rules?error:warn)("small",label+" estimated "+px.toFixed(1)+" px on phone (min "+mobile+" px).",t.id,i);
    }
    // Generated original positions must satisfy both requested separation rules.
    if(c){
      const base=slots.filter(v=>!v.slot);
      let tooClose=0;
      for(let i=0;i<base.length;i++)for(let j=i+1;j<base.length;j++){
        const a=base[i].rect,b=base[j].rect,gx=Math.max(a.left-b.right,b.left-a.right),gy=Math.max(a.top-b.bottom,b.top-a.bottom);
        const d=Math.hypot((a.left+a.right-b.left-b.right)/2,(a.top+a.bottom-b.top-b.bottom)/2);
        if((gx<c.spacing-1e-6&&gy<c.spacing-1e-6)||d<c.minCenterDistance-1e-6)tooClose++;
      }
      if(tooClose)error("spacing",tooClose+" original target pair(s) violate minimum spacing.");
      if(stats.targets!==c.targetCount||stats.decorations!==c.decorationCount)error("count","Generated element counts do not match requested counts.");
      if(stats.concealed!==c.concealCount)error("conceal_count","Generated concealed target count does not match requested count.");
    }
    stats.minimumVisible=Math.round(stats.minimumVisible*10)/10;
    stats.minimumPhonePx=stats.minimumPhonePx===null?null:Math.round(stats.minimumPhonePx*10)/10;
    return {issues,stats,errors:issues.filter(i=>i.severity==="error").length,warnings:issues.filter(i=>i.severity==="warning").length};
  }
  const api={batchLimit,cleanPreset,presetList,savePreset,deletePreset,planBatch,createDraft,audit,hasVisiblePixels};
  if(typeof module!=="undefined")module.exports=api;else root.GenerationTools=api;
})(globalThis);
