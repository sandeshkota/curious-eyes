/* Editor-only quality estimates, conservative collision bounds and productivity helpers. */
(function(root){
  const G=typeof module!=="undefined"?require("./geometry.js"):root.G;
  const defaults={reference_width:360,reference_play_height:520,small_target_px:24,large_target_px:72,stress_trials:30,stress_max_trials:100,stress_timeout_seconds:90,bulk_timeout_seconds:120};
  function config(raw={}){
    const c={...defaults};
    for(const key of Object.keys(defaults)){
      const v=raw?.[key];
      if(typeof v==="number"&&Number.isFinite(v)&&v>0)c[key]=v;
    }
    // Keep estimates meaningful and stress bounded even with edited config.
    c.reference_width=Math.max(100,c.reference_width);
    c.reference_play_height=Math.max(100,c.reference_play_height);
    c.small_target_px=Math.max(1,c.small_target_px);
    c.large_target_px=Math.max(c.small_target_px+1,c.large_target_px);
    c.stress_max_trials=Math.min(200,Math.max(1,Math.floor(c.stress_max_trials)));
    c.stress_trials=Math.min(c.stress_max_trials,Math.max(1,Math.floor(c.stress_trials)));
    return c;
  }
  function uniqueId(targets,base){
    const used=new Set(targets.map(t=>t.id)),prefix=String(base).replace(/[^a-zA-Z0-9_-]/g,"_")||"object";
    let id=prefix,n=2;while(used.has(id))id=prefix+"_"+n++;
    return id;
  }
  // A clone represents a new distinct target. Old alternate hiding spots are
  // intentionally not copied, because they refer to the original object.
  function duplicateAt(target,targets,scene,p){
    const copy=G.clone(target);
    copy.id=uniqueId(targets,target.id);
    copy.position=G.position(p,scene);
    delete copy.placements;
    return copy;
  }
  function rect(target,scene,placement=null,spriteSize=null){
    placement=placement&&Object.keys(placement).length?placement:{rotation_degrees:target.rotation_degrees??0};
    const h=G.bounds(target.hitbox);
    // Same conservative declared-box rule as ReplayLayout.bounds.
    const declared=target.sprite&&Number.isFinite(target.sprite.width)&&Number.isFinite(target.sprite.height)
      ?{width:target.sprite.width,height:target.sprite.height}:spriteSize;
    const scale=placement.scale??1,angle=(placement.rotation_degrees??0)*Math.PI/180;
    const halfX=Math.max(h.x,(declared?.width||0)/2)*scale;
    const halfY=Math.max(h.y,(declared?.height||0)/2)*scale;
    const x=Math.abs(Math.cos(angle))*halfX+Math.abs(Math.sin(angle))*halfY;
    const y=Math.abs(Math.sin(angle))*halfX+Math.abs(Math.cos(angle))*halfY;
    const p=placement.position||target.position,cx=p.x*scene.width,cy=p.y*scene.height;
    return {left:cx-x,top:cy-y,right:cx+x,bottom:cy+y,width:x*2,height:y*2};
  }
  function intersects(a,b){
    return a.left<b.right&&a.right>b.left&&a.top<b.bottom&&a.bottom>b.top;
  }
  function outside(r,s){return r.left<0||r.top<0||r.right>s.width||r.bottom>s.height;}
  function entries(level,includeAlternates=false,dimensions=()=>null){
    const out=[],s=level.scene_size;
    for(const t of level.targets){
      const size=dimensions(t);
      const slots=[{position:t.position,rotation_degrees:t.rotation_degrees??0},...(includeAlternates?t.placements||[]:[])];
      slots.forEach((p,i)=>out.push({id:t.id,name:t.name,slot:i,shape:t.hitbox.type,rect:rect(t,s,p,size)}));
    }
    return out;
  }
  function conflicts(slots,limit=60){
    const ordered=slots.slice().sort((a,b)=>a.rect.left-b.rect.left);
    const items=[],flagged=new Set(),baseFlagged=new Set();let total=0,base=0;
    for(let i=0;i<ordered.length;i++){
      const a=ordered[i];
      for(let j=i+1;j<ordered.length&&ordered[j].rect.left<a.rect.right;j++){
        const b=ordered[j];
        if(a.id===b.id||!intersects(a.rect,b.rect))continue; // same target never coexists
        total++;if(!a.slot&&!b.slot){base++;baseFlagged.add(a.id);baseFlagged.add(b.id);}
        flagged.add(a.id+":"+a.slot);flagged.add(b.id+":"+b.slot);
        if(items.length<limit)items.push({a,b});
      }
    }
    return {total,base,items,flagged,baseFlagged};
  }
  function difficulty(target,scene,raw={},actualSprite=null,placement={}){
    const c=config(raw),fit=Math.min(c.reference_width/scene.width,c.reference_play_height/scene.height);
    const h=G.bounds(target.hitbox),scale=placement.scale??1;
    const visual=actualSprite||{width:target.sprite?.width||h.x*2,height:target.sprite?.height||h.y*2};
    const short=Math.min(visual.width,visual.height)*scale*fit;
    const hitShort=Math.min(h.x*2,h.y*2)*scale*fit;
    const level=Math.min(short,hitShort)<c.small_target_px?"small":short>c.large_target_px?"large":"balanced";
    return {level,visualPx:Math.round(short*10)/10,hitPx:Math.round(hitShort*10)/10,fit};
  }
  function analyze(level,raw={},dimensions=()=>null,includeAlternates=true){
    const s=level.scene_size,slots=entries(level,includeAlternates,dimensions);
    const conflict=conflicts(slots);
    const off=slots.filter(item=>outside(item.rect,s));
    const difficultyRows=level.targets.flatMap(t=>{
      const placements=[{},...(includeAlternates&&level.randomization?.enabled?t.placements||[]:[])];
      return placements.map((p,slot)=>({id:t.id,name:t.name,slot,...difficulty(t,s,raw,dimensions(t),p)}));
    });
    const alternates=level.targets.reduce((n,t)=>n+(t.placements?.length||0),0);
    const shapeCounts={};for(const t of level.targets)shapeCounts[t.hitbox.type]=(shapeCounts[t.hitbox.type]||0)+1;
    const requested=level.randomization?.enabled?(level.randomization.target_count??level.targets.length):level.targets.length;
    return {slots,conflict,off,difficultyRows,alternates,pool:level.targets.length,requested,shapeCounts,
      withoutAlternates:level.targets.filter(t=>!(t.placements?.length)).length,
      small:difficultyRows.filter(t=>t.level==="small").length,large:difficultyRows.filter(t=>t.level==="large").length};
  }
  // Rank shapes by approximate excess area, requiring a shape to contain
  // every sampled visible pixel corner. A simpler shape within 15% of the
  // tightest area wins; otherwise use the convex alpha outline.
  function suggestHitbox(rgba,w,h,display){
    const points=[];let visible=0;
    for(let y=0;y<h;y++){
      let left=w,right=-1;
      for(let x=0;x<w;x++)if(rgba[(y*w+x)*4+3]>=32){visible++;left=Math.min(left,x);right=Math.max(right,x);}
      if(right>=0)for(const x of [left,right+1])for(const yy of [y,y+1])points.push({x:(x/w-.5)*display.width,y:(yy/h-.5)*display.height});
    }
    if(!visible)throw Error("Image contains no visible pixels");
    let hx=Math.max(1,...points.map(p=>Math.abs(p.x))),hy=Math.max(1,...points.map(p=>Math.abs(p.y)));
    const up=n=>Math.ceil((n+.001)*1000)/1000;
    const radius=up(Math.max(1,...points.map(p=>Math.hypot(p.x,p.y))));
    const expand=Math.max(1,...points.map(p=>Math.hypot(p.x/hx,p.y/hy)));
    const ellipse={type:"ellipse",radius_x:up(hx*expand),radius_y:up(hy*expand)};
    const rectangle={type:"rectangle",width:up(hx*2),height:up(hy*2)};
    let poly=G.alphaHitbox("polygon",rgba,w,h,display);
    // Tiny outward padding offsets 3-decimal rounding. Keep polygons convex.
    if(poly.type==="polygon"&&poly.points.length>=3){
      const cx=poly.points.reduce((sum,p)=>sum+p.x,0)/poly.points.length,cy=poly.points.reduce((sum,p)=>sum+p.y,0)/poly.points.length;
      poly={type:"polygon",points:poly.points.map(p=>({x:G.round(cx+(p.x-cx)*1.01),y:G.round(cy+(p.y-cy)*1.01)}))};
    }
    const area=h=>h.type==="circle"?Math.PI*h.radius*h.radius:h.type==="ellipse"?Math.PI*h.radius_x*h.radius_y:h.type==="rectangle"?h.width*h.height:
      Math.abs(h.points.reduce((s,p,i)=>{const q=h.points[(i+1)%h.points.length];return s+p.x*q.y-q.x*p.y;},0)/2);
    const candidates=[{type:"circle",radius},ellipse,rectangle,poly].filter(h=>area(h)>0&&points.every(p=>G.contains(h,p)));
    const min=Math.min(...candidates.map(area));
    const best=candidates.find(h=>area(h)<=min*1.15)||rectangle;
    return {hitbox:best,visiblePixels:visible,coverage:Math.round(Math.min(100,100*visible/w/h*display.width*display.height/area(best)))};
  }
  const api={defaults,config,uniqueId,duplicateAt,rect,intersects,outside,entries,conflicts,difficulty,analyze,suggestHitbox};
  if(typeof module!=="undefined")module.exports=api;else root.Quality=api;
})(globalThis);
