/* Deterministic, editor-only level generation. No DOM or game dependencies. */
(function(root){
  const G=typeof module!=="undefined"?require("./geometry.js"):root.G;
  const Q=typeof module!=="undefined"?require("./quality.js"):root.Quality;
  const D=typeof module!=="undefined"?require("./decoration_model.js"):root.DecorationModel;
  const F=typeof module!=="undefined"?require("./editor_features.js"):root.EditorFeatures;
  const defaults={targetCount:20,decorationCount:10,concealCount:4,minSize:90,maxSize:165,decorationMin:90,decorationMax:220,rotation:30,spacing:10,minimumVisible:60,concealMin:10,concealMax:40,mobileMin:24,alternatives:3,useZones:true,seed:""};
  const limits={targetCount:[1,100],decorationCount:[0,80],concealCount:[0,80],minSize:[8,4096],maxSize:[8,4096],decorationMin:[8,4096],decorationMax:[8,4096],rotation:[0,180],spacing:[0,200],minimumVisible:[1,100],concealMin:[1,99],concealMax:[1,99],mobileMin:[0,150],alternatives:[0,6]};
  const integer=new Set(["targetCount","decorationCount","concealCount","alternatives"]);
  function settings(raw={}){
    const c={...defaults,...raw};
    for(const [k,[lo,hi]] of Object.entries(limits)){
      if(!Number.isFinite(c[k])||c[k]<lo||c[k]>hi||(integer.has(k)&&!Number.isInteger(c[k])))throw Error("Invalid generator setting: "+k+" ("+lo+"–"+hi+")");
    }
    if(c.minSize>c.maxSize||c.decorationMin>c.decorationMax||c.concealMin>c.concealMax)throw Error("Each minimum must be less than or equal to its maximum.");
    if(c.concealCount>Math.min(c.targetCount,c.decorationCount))throw Error("Partially hidden targets cannot exceed targets or decorations.");
    if(c.concealCount&&100-c.concealMin<c.minimumVisible)throw Error("Minimum target visibility conflicts with requested concealment.");
    c.seed=String(c.seed??"").trim().slice(0,100);c.useZones=c.useZones!==false;
    return c;
  }
  let seedSequence=0;
  function freshSeed(){
    return globalThis.crypto?.randomUUID?.() || Date.now()+"-"+(++seedSequence)+"-"+Math.random().toString(36).slice(2);
  }
  function rng(seed){
    let h=2166136261;
    for(const c of String(seed)){h^=c.charCodeAt(0);h=Math.imul(h,16777619);}
    return ()=>{h=(h+0x6D2B79F5)|0;let t=Math.imul(h^(h>>>15),1|h);t^=t+Math.imul(t^(t>>>7),61|t);return ((t^(t>>>14))>>>0)/4294967296;};
  }
  const range=(r,a,b)=>a+(b-a)*r();
  const shuffle=(a,r)=>{a=a.slice();for(let i=a.length-1;i>0;i--){const j=Math.floor(r()*(i+1));[a[i],a[j]]=[a[j],a[i]];}return a;};
  const filename=p=>p.split("/").at(-1).replace(/\.[^.]+$/,"");
  const name=p=>filename(p).replace(/_/g," ").replace(/\b\w/g,c=>c.toUpperCase()).replace(/ \d+$/,"");
  function matches(z,path,kind){
    if(z.kind!=="any"&&z.kind!==kind)return false;
    const tokens=(z.filters||"").split(",").map(s=>s.trim().toLowerCase()).filter(Boolean);
    return !tokens.length||tokens.some(t=>path.toLowerCase().includes(t));
  }
  function areas(zones,path,kind,s,c){
    if(!c.useZones||!zones.length)return [{left:0,top:0,right:s.width,bottom:s.height}];
    return zones.filter(z=>matches(z,path,kind)).map(z=>({left:z.x*s.width,top:z.y*s.height,right:(z.x+z.width)*s.width,bottom:(z.y+z.height)*s.height}));
  }
  const fits=(box,area,pad=0)=>box.left>=area.left+pad&&box.right<=area.right-pad&&box.top>=area.top+pad&&box.bottom<=area.bottom-pad;
  const padded=(b,p)=>({left:b.left-p/2,right:b.right+p/2,top:b.top-p/2,bottom:b.bottom+p/2});
  const collision=(box,others,gap)=>others.some(y=>Q.intersects(padded(box,gap),padded(y.box??y,gap)));
  const center=(b)=>({x:(b.left+b.right)/2,y:(b.top+b.bottom)/2});
  const distance=(p,q)=>Math.hypot(p.x-q.x,p.y-q.y);
  function dim(it,asset){
    if(!asset)return {width:it.sprite.width,height:it.sprite.height};
    return G.fit(it.sprite.width??asset.width,it.sprite.height??asset.height,asset.width,asset.height);
  }
  function mask(it,asset){
    if(!asset?.mask)return null;
    return {...asset.mask,...dim(it,asset)};
  }
  function art(asset,long){
    const f=long/Math.max(asset.width,asset.height);
    return {path:asset.path,width:Math.max(.01,G.round(asset.width*f)),height:Math.max(.01,G.round(asset.height*f))};
  }
  function row(it,assets){return {d:it,mask:mask(it,assets.get(it.sprite.path))};}
  function foreground(decorations,assets){
    return decorations.filter(d=>(d.layer||"foreground")==="foreground"&&(d.opacity??1)>0).map(d=>{
      const r=row(d,assets);if(!r.mask)throw Error("Cannot read foreground alpha mask: "+d.sprite.path);return r;
    });
  }
  function fraction(t,slot,scene,rows,assets){return D.visibility(t,slot,scene,rows,G,F,mask(t,assets.get(t.sprite?.path)));}
  function mobileSize(t,slot,s,v,assets,quality){
    const d=t.sprite?dim(t,assets.get(t.sprite.path)):null,h=G.bounds(t.hitbox),q=Q.config(quality),fit=Math.min(q.reference_width/s.width,q.reference_play_height/s.height);
    return Math.min(d?.width??h.x*2,d?.height??h.y*2,h.x*2,h.y*2)*(slot.scale??1)*fit*Math.sqrt(v);
  }
  function fair(t,slot,s,rows,assets,c,quality){
    const v=fraction(t,slot,s,rows,assets);
    return v+1e-9>=c.minimumVisible/100&&mobileSize(t,slot,s,v,assets,quality)+1e-8>=c.mobileMin;
  }
  function makeTarget(a,long,id,angle){
    const sprite=art(a,long);
    const hitbox=a.hitbox?G.scaleHitbox(a.hitbox,long/1000):G.fromBounds("rectangle",sprite.width/2,sprite.height/2);
    return {id,name:name(a.path),position:{x:.5,y:.5},sprite,hitbox,color:"#78A38B",rotation_degrees:angle};
  }
  function makeDecoration(a,long,id,angle,order,layer){
    return {id,position:{x:.5,y:.5},sprite:art(a,long),layer,opacity:1,rotation_degrees:angle,draw_order:order};
  }
  const placement=(t,p,s,angle=t.rotation_degrees??0)=>({position:{x:p.x/s.width,y:p.y/s.height},scale:1,rotation_degrees:angle});
  function boxFor(t,s,p){
    if(t.hitbox)return Q.rect(t,s,p);
    return Q.rect(D.asPlacement(t),s,p);
  }
  function zoneBox(t,s,slot,zones,kind,c){
    return areas(zones,t.sprite?.path||"",kind,s,c).some(a=>fits(boxFor(t,s,slot),a,0.001));
  }
  // A bounded candidate search; a rectangle must fit completely inside its zone.
  // Prefer less clustered original placements, or a nearby distinct replay slot.
  function findSpot(t,s,zones,c,kind,occupied,r,accept=()=>true,prefer=null,prior=[],gap=c.spacing){
    const z=areas(zones,t.sprite?.path||"",kind,s,c), b=boxFor(t,s,{position:{x:.5,y:.5},scale:1,rotation_degrees:t.rotation_degrees??0});
    const hx=b.width/2+.01,hy=b.height/2+.01;
    const usable=z.filter(a=>a.right-a.left>hx*2&&a.bottom-a.top>hy*2);
    if(!usable.length)return null;
    let best=null,score=-Infinity,valid=0;
    for(let i=0;i<(prefer?360:180);i++){
      const a=usable[Math.floor(r()*usable.length)];
      let p;
      if(prefer&&i<240){
        const angle=r()*Math.PI*2,delta=range(r,Math.max(8,Math.min(hx,hy)*.35),Math.max(hx,hy)*1.8+24);
        p={x:prefer.x+Math.cos(angle)*delta,y:prefer.y+Math.sin(angle)*delta};
      }else p={x:range(r,a.left+hx,a.right-hx),y:range(r,a.top+hy,a.bottom-hy)};
      const slot=placement(t,p,s),box=boxFor(t,s,slot);
      if(!usable.some(area=>fits(box,area,.005))||collision(box,occupied,gap))continue;
      if(prior.some(q=>distance(p,q)<Math.max(8,Math.min(hx,hy)*.35)))continue;
      if(!accept(slot,box))continue;
      const spread=occupied.length?Math.min(...occupied.map(v=>distance(p,center(v.box??v)))):0;
      const rank=prefer?-distance(p,prefer):spread;
      if(rank>score){best={slot,box};score=rank;}
      if(++valid>=(prefer?5:12))break;
    }
    return best;
  }
  function validateAssets(items){
    const map=new Map();
    for(const a of items){
      if(typeof a.path!=="string"||!Number.isFinite(a.width)||!Number.isFinite(a.height)||a.width<=0||a.height<=0)throw Error("Invalid image size in selected pool.");
      map.set(a.path,a);
    }
    return map;
  }
  function allSlots(t,enabled=true){return [D.original(t),...(enabled?t.placements||[]:[])];}
  function addAlternates(targets,s,zones,occupied,rows,assets,c,r,quality,only=null){
    for(const t of targets){
      if(only&&t.id!==only)continue;
      const original=G.center(t,s),previous=[original];
      t.placements=[];
      for(let i=0;i<c.alternatives;i++){
        const other=occupied.filter(x=>x.id!==t.id);
        let chosen=findSpot(t,s,zones,c,"target",other,r,slot=>fair(t,slot,s,rows,assets,c,quality),original,previous);
        // If alternatives compete for space, permit conflicts with other
        // alternative spots only. Each retained spot is still individually
        // playable with every other original; the runtime solver selects
        // a non-overlapping combination and never displays a conflicting pair.
        if(!chosen)chosen=findSpot(t,s,zones,c,"target",other.filter(x=>!x.alternative),r,slot=>fair(t,slot,s,rows,assets,c,quality),original,previous);
        if(!chosen)throw Error("Not enough safe alternative hiding spots for "+t.name+". Reduce alternatives, spacing or size, or enlarge placement zones.");
        t.placements.push(chosen.slot);previous.push(G.center({position:chosen.slot.position},s));
        occupied.push({id:t.id,box:chosen.box,alternative:true});
      }
      if(!t.placements.length)delete t.placements;
    }
  }
  function generate(level,objects,props,zones,raw,quality={}){
    const c=settings(raw),s=level.scene_size;
    if(!level.background||!s||!(s.width>0&&s.height>0))throw Error("Choose a background before generating.");
    const obj=[...validateAssets(objects).values()],decPool=[...validateAssets(props).values()],assets=validateAssets([...objects,...props]);
    if(obj.length<c.targetCount)throw Error("Select at least "+c.targetCount+" distinct object images (currently "+obj.length+").");
    if(c.decorationCount&&!decPool.length)throw Error("Select at least one decoration image.");
    if(c.concealCount&&decPool.some(a=>!a.mask))throw Error("Decoration alpha masks are required for partial concealment.");
    const seed=c.seed||freshSeed(),r=rng(seed),q=Q.config(quality);
    let last;
    for(let attempt=0;attempt<4;attempt++){
      try{
        const targets=[],decorations=[],occupied=[],propBoxes=[],rows=[];
        const candidates=shuffle(obj,r);
        // A pool can contain sprites whose aspect ratio cannot meet the mobile minimum.
        // Skip them rather than stretching the artwork or silently lowering the setting.
        for(const a of candidates){
          if(targets.length===c.targetCount)break;
          const probe=makeTarget(a,c.maxSize,"probe",0),actual=mobileSize(probe,D.original(probe),s,1,assets,q);
          if(actual+1e-9<c.mobileMin)continue;
          const minimum=Math.max(c.minSize,c.mobileMin?c.maxSize*c.mobileMin/Math.max(actual,.001):0);
          const t=makeTarget(a,range(r,Math.min(c.maxSize,minimum),c.maxSize),Q.uniqueId(targets,"gen_"+filename(a.path)),G.round(range(r,-c.rotation,c.rotation)));
          const found=findSpot(t,s,zones,c,"target",occupied,r,slot=>fair(t,slot,s,rows,assets,c,q));
          if(!found)continue;
          t.position=found.slot.position;targets.push(t);occupied.push({id:t.id,box:found.box});
        }
        if(targets.length!==c.targetCount)throw Error("Only "+targets.length+" of "+c.targetCount+" targets fit. Try a larger pool/zones, smaller sprites or spacing, or a lower mobile minimum.");
        // A selected target image must never also appear as a non-selectable
        // prop in the same generated scene, even if it was in both pools.
        const targetPaths=new Set(targets.map(t=>t.sprite.path));
        const dec=decPool.filter(a=>!targetPaths.has(a.path));
        if(c.decorationCount&&!dec.length)throw Error("All decoration images were used as targets. Choose additional decoration-only images or reduce target count.");
        let concealed=0;
        // Keep every target except the one being partially concealed clear of the prop.
        for(const t of shuffle(targets,r)){
          if(concealed===c.concealCount)break;
          const targetSlot=D.original(t),tc=G.center(t,s),tb=boxFor(t,s,targetSlot),others=occupied.filter(x=>x.id!==t.id);
          let chosen=null;
          for(let i=0;i<200;i++){
            const a=dec[Math.floor(r()*dec.length)];
            const d=makeDecoration(a,range(r,c.decorationMin,c.decorationMax),Q.uniqueId([...targets,...decorations],"decor_"+filename(a.path)),G.round(range(r,-c.rotation,c.rotation)),decorations.length,"foreground");
            const theta=r()*Math.PI*2,span=Math.max(tb.width,tb.height,Math.max(d.sprite.width,d.sprite.height));
            const dist=range(r,0,span*.9);d.position={x:(tc.x+Math.cos(theta)*dist)/s.width,y:(tc.y+Math.sin(theta)*dist)/s.height};
            const slot=D.original(d),db=boxFor(d,s,slot);
            if(!zoneBox(d,s,slot,zones,"decoration",c)||!Q.intersects(tb,db)||collision(db,others,0)||collision(db,propBoxes,2))continue;
            const candidate=row(d,assets),v=fraction(t,targetSlot,s,[...rows,candidate],assets),covered=(1-v)*100;
            if(covered<c.concealMin-1e-8||covered>c.concealMax+1e-8||v+1e-8<c.minimumVisible/100||mobileSize(t,targetSlot,s,v,assets,q)<c.mobileMin)continue;
            chosen={d,db,candidate};break;
          }
          if(chosen){decorations.push(chosen.d);propBoxes.push(chosen.db);rows.push(chosen.candidate);concealed++;}
        }
        if(concealed!==c.concealCount)throw Error("Only "+concealed+" of "+c.concealCount+" requested partial concealments fit. Try fewer, different decoration artwork or wider decoration zones.");
        // Non-concealing decorations are behind targets; keep their base boxes clear.
        while(decorations.length<c.decorationCount){
          let result=null;
          for(let k=0;k<12;k++){
            const a=dec[Math.floor(r()*dec.length)],d=makeDecoration(a,range(r,c.decorationMin,c.decorationMax),Q.uniqueId([...targets,...decorations],"decor_"+filename(a.path)),G.round(range(r,-c.rotation,c.rotation)),decorations.length,"background");
            const spot=findSpot(d,s,zones,c,"decoration",[...occupied,...propBoxes],r,()=>true,null,[],2);
            if(spot){d.position=spot.slot.position;result={d,box:spot.box};break;}
          }
          if(!result)throw Error("Not enough space for the requested decorations. Reduce count or size.");
          decorations.push(result.d);propBoxes.push(result.box);
        }
        addAlternates(targets,s,zones,occupied,rows,assets,c,r,q);
        const result={...G.clone(level),targets,decorations};
        // Preserve other level metadata. Replay is enabled precisely when alternatives were generated.
        result.randomization={enabled:c.alternatives>0,target_count:targets.length};
        return {data:result,seed,concealed};
      }catch(e){last=e;}
    }
    throw last||Error("Generation could not find a valid arrangement.");
  }
  function regenerate(level,id,items,zones,raw,quality={}){
    const c=settings(raw),s=level.scene_size,result=G.clone(level),t=result.targets.find(x=>x.id===id);
    if(!t)throw Error("Select a target to regenerate.");
    const assets=validateAssets(items),rows=foreground(result.decorations||[],assets),enabled=result.randomization?.enabled===true;
    // Existing alternate spots must remain compatible with the relocated target.
    const resolved=x=>{
      if(!x.sprite)return x;
      const a=assets.get(x.sprite.path);
      if(!a)throw Error("Missing target image: "+x.sprite.path);
      return {...x,sprite:{...x.sprite,width:x.sprite.width??a.width,height:x.sprite.height??a.height}};
    };
    const occupied=result.targets.filter(x=>x.id!==id).flatMap(x=>allSlots(x,enabled).map((p,index)=>({id:x.id,box:boxFor(resolved(x),s,p),alternative:index>0})));
    const plan=resolved(t);
    const r=rng(c.seed||freshSeed()),old=G.center(t,s),altCount=t.placements?.length||0;
    // Preserve the exact sprite, size, identity, name, original rotation and number of slots.
    const spot=findSpot(plan,s,zones,c,"target",occupied,r,p=>fair(plan,p,s,rows,assets,c,quality),null,[old]);
    if(!spot)throw Error("No safe new position for "+t.name+". Try reducing spacing or visibility/mobile constraints.");
    plan.position=spot.slot.position;occupied.push({id,box:spot.box});
    addAlternates([plan],s,zones,occupied,rows,assets,{...c,alternatives:altCount},r,quality,id);
    t.position=plan.position;
    if(plan.placements?.length)t.placements=plan.placements;else delete t.placements;
    return result;
  }
  const api={defaults,limits,settings,freshSeed,rng,matches,areas,generate,regenerate,fraction,mobileSize,mask,foreground,allSlots};
  if(typeof module!=="undefined")module.exports=api;else root.LevelGenerator=api;
})(globalThis);
