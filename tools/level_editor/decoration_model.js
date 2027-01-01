/* Editor equivalents of scene-space occlusion and visibility sampling. */
(function(root){
  const BLOCK_ALPHA=.55,MASK_EDGE=384,SAMPLE_EDGE=24,MAX_DECORATIONS=80;
  const ordered=(data,layer)=>(data.decorations||[]).filter(d=>(d.layer||"foreground")===layer).sort((a,b)=>(a.draw_order??0)-(b.draw_order??0));
  function pixelAlpha(d,size,p,mask,G,F){
    const c=G.center(d,size),r=F.localPoint(p,c,d.rotation_degrees);
    const x=r.x/mask.width+.5,y=r.y/mask.height+.5;
    if(x<0||y<0||x>=1||y>=1)return 0;
    const alpha=mask.data?mask.data[(Math.min(mask.h-1,Math.floor(y*mask.h))*mask.w+Math.min(mask.w-1,Math.floor(x*mask.w)))*4+3]/255:1;
    return alpha*(d.opacity??1);
  }
  function blocked(rows,size,p,G,F){
    let remaining=1;
    for(const {d,mask} of rows){
      remaining*=1-pixelAlpha(d,size,p,mask,G,F);
      if(1-remaining>=BLOCK_ALPHA)return true;
    }
    return false;
  }
  function bounds(h,G){
    if(h.type==="polygon"){
      const xs=h.points.map(p=>p.x),ys=h.points.map(p=>p.y);
      const x=Math.min(...xs),y=Math.min(...ys);
      return {x,y,width:Math.max(...xs)-x,height:Math.max(...ys)-y};
    }
    const b=G.bounds(h);return {x:-b.x,y:-b.y,width:b.x*2,height:b.y*2};
  }
  function original(t){return {position:t.position,scale:1,rotation_degrees:t.rotation_degrees??0};}
  function visibility(t,slot,size,rows,G,F,targetMask=null){
    if(!rows.length)return 1;
    const b=bounds(t.hitbox,G),c=G.center({position:slot.position},size),a=(slot.rotation_degrees??0)*Math.PI/180,scale=slot.scale??1;
    const cos=Math.cos(a),sin=Math.sin(a);
    const corners=[[b.x,b.y],[b.x+b.width,b.y],[b.x,b.y+b.height],[b.x+b.width,b.y+b.height]].map(([x,y])=>({x:c.x+scale*(x*cos-y*sin),y:c.y+scale*(x*sin+y*cos)}));
    const minX=Math.min(...corners.map(p=>p.x)),maxX=Math.max(...corners.map(p=>p.x)),minY=Math.min(...corners.map(p=>p.y)),maxY=Math.max(...corners.map(p=>p.y));
    rows=rows.filter(({d,mask})=>{
      if((d.opacity??1)<=0)return false;
      const center=G.center(d,size),theta=(d.rotation_degrees??0)*Math.PI/180,dx=(Math.abs(Math.cos(theta))*mask.width+Math.abs(Math.sin(theta))*mask.height)/2,dy=(Math.abs(Math.sin(theta))*mask.width+Math.abs(Math.cos(theta))*mask.height)/2;
      return center.x+dx>=minX&&center.x-dx<=maxX&&center.y+dy>=minY&&center.y-dy<=maxY;
    });
    if(!rows.length)return 1;
    let count=0,visible=0,geometric=0,geometricVisible=0;
    for(let y=0;y<SAMPLE_EDGE;y++)for(let x=0;x<SAMPLE_EDGE;x++){
      const local={x:b.x+b.width*(x+.5)/SAMPLE_EDGE,y:b.y+b.height*(y+.5)/SAMPLE_EDGE};
      if(!G.contains(t.hitbox,local))continue;
      const p={x:c.x+scale*(local.x*cos-local.y*sin),y:c.y+scale*(local.x*sin+local.y*cos)};
      const open=!blocked(rows,size,p,G,F);
      geometric++;if(open)geometricVisible++;
      if(targetMask&&pixelAlpha({position:{x:0,y:0},opacity:1},size,local,targetMask,G,F)<.1)continue;
      count++;if(open)visible++;
    }
    return count?visible/count:geometric?geometricVisible/geometric:1;
  }
  function asPlacement(d){const {width,height}=d.sprite;return {...d,hitbox:{type:"rectangle",width,height}};}
  function sidebars(raw){
    const width=(v,def)=>Number.isFinite(v)?Math.max(180,Math.min(650,Math.round(v))):def;
    return {libraryWidth:width(raw?.libraryWidth,260),inspectorWidth:width(raw?.inspectorWidth,315),libraryCollapsed:raw?.libraryCollapsed===true,inspectorCollapsed:raw?.inspectorCollapsed===true};
  }
  const api={BLOCK_ALPHA,MASK_EDGE,MAX_DECORATIONS,ordered,pixelAlpha,blocked,original,visibility,asPlacement,sidebars};
  if(typeof module!=="undefined")module.exports=api;else root.DecorationModel=api;
})(globalThis);
