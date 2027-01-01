/* Editor-only authoring preferences and bounded random placement. */
(function(root){
  const panels={
    library:[["library:levels","Categories & levels"],["library:assets","Asset library"]],
    inspector:[["inspector:level","Level details"],["inspector:replay","Replay randomization"],["inspector:scene","Scene & background"],["inspector:hints","Hints"],["inspector:touch","Adaptive touch overrides"],["inspector:quality","Quality & statistics"],["inspector:targets","Targets"],["inspector:decorations","Decorations"],["inspector:decoration","Selected decoration"],["inspector:target","Selected target"],["inspector:sprite","Sprite"],["inspector:hitbox","Hitbox"],["inspector:placements","Alternative hiding spots"]]
  };
  const nested=[["category","Category level lists"],["unregistered","Unregistered levels"],["bin","Bin"],["background","Background folders"],["object","Object folders"],["decoration","Decoration folders"],["placement","Individual alternative spots"]];
  function preferences(raw){
    const p={order:{},open:{},categorySort:"registry",folderSort:"asc",visibilityWarningPercent:null};
    if(Number.isFinite(raw?.visibilityWarningPercent)&&raw.visibilityWarningPercent>=0&&raw.visibilityWarningPercent<=100)p.visibilityWarningPercent=raw.visibilityWarningPercent;
    for(const [side,items] of Object.entries(panels)){
      const keys=items.map(([key])=>key),given=Array.isArray(raw?.order?.[side])?raw.order[side]:[];
      p.order[side]=[...new Set([...given.filter(k=>keys.includes(k)),...keys])];
    }
    for(const [key] of [...Object.values(panels).flat(),...nested])p.open[key]=raw?.open?.[key]===true;
    if(["registry","asc","desc"].includes(raw?.categorySort))p.categorySort=raw.categorySort;
    if(["asc","desc"].includes(raw?.folderSort))p.folderSort=raw.folderSort;
    return p;
  }
  function defaultOpen(p,key){
    const type=key.startsWith("level:category:")?"category":key==="level:unregistered"?"unregistered":key==="level:bin"?"bin":key.startsWith("asset:background:")?"background":key.startsWith("asset:object:")?"object":key.startsWith("asset:decoration:")?"decoration":key.startsWith("placement:")?"placement":key;
    return p.open[type]===true;
  }
  const compare=(a,b,sort)=>sort==="registry"?0:(sort==="desc"?-1:1)*a.localeCompare(b,undefined,{numeric:true,sensitivity:"base"});
  function localPoint(p,center,degrees=0){
    const a=-degrees*Math.PI/180,x=p.x-center.x,y=p.y-center.y;
    return {x:x*Math.cos(a)-y*Math.sin(a),y:x*Math.sin(a)+y*Math.cos(a)};
  }
  function wrapAngle(angle){return ((angle+180)%360+360)%360-180;}
  // Pure, atomic planner: returns new copies in input order, or null. Collision
  // checks include all authored original sprite/hitbox bounds, not replay slots.
  function randomPlacement(existing,additions,scene,Quality,random=Math.random,dimensions=()=>null){
    const fixed=existing.map(t=>Quality.rect(t,scene,{},dimensions(t)));
    const items=additions.map((t,index)=>({t,index,rect:Quality.rect(t,scene,{},dimensions(t))})).sort((a,b)=>b.rect.width*b.rect.height-a.rect.width*a.rect.height);
    const pad=2;
    for(const item of items)if(item.rect.width+2*pad>scene.width||item.rect.height+2*pad>scene.height)return null;
    for(let restart=0;restart<5;restart++){
      const occupied=fixed.slice(),result=[];
      for(const {t,index,rect} of items){
        const hx=rect.width/2+pad,hy=rect.height/2+pad;
        let placed=false;
        for(let attempt=0;attempt<320;attempt++){
          const x=hx+random()*(scene.width-2*hx),y=hy+random()*(scene.height-2*hy);
          // Keep full precision so coordinate rounding cannot move a box outside.
          const copy={...t,position:{x:x/scene.width,y:y/scene.height}};
          const box=Quality.rect(copy,scene,{},dimensions(copy));
          if(Quality.outside(box,scene)||occupied.some(b=>Quality.intersects(box,b)))continue;
          occupied.push(box);result[index]=copy;placed=true;break;
        }
        if(!placed)break;
      }
      if(result.filter(Boolean).length===items.length)return result;
    }
    return null;
  }
  const api={panels,nested,preferences,defaultOpen,compare,localPoint,wrapAngle,randomPlacement};
  if(typeof module!=="undefined")module.exports=api;else root.EditorFeatures=api;
})(globalThis);
