/* Shared, dependency-free canvas geometry in native scene coordinates. */
(function(root) {
  const clone = value => JSON.parse(JSON.stringify(value));
  const clamp = (n, min, max) => Math.max(min, Math.min(max, n));
  const round = (n, digits=3) => Number(n.toFixed(digits));
  const center = (t, size) => ({x:t.position.x*size.width, y:t.position.y*size.height});
  const position = (p, size) => ({x:round(clamp(p.x/size.width,0,1),7), y:round(clamp(p.y/size.height,0,1),7)});
  function fit(width,height,nw,nh) {
    const scale=Math.min(width/nw,height/nh);
    return {width:nw*scale,height:nh*scale};
  }
  function bounds(h) {
    if(h.type==="circle") return {x:h.radius,y:h.radius};
    if(h.type==="ellipse") return {x:h.radius_x,y:h.radius_y};
    if(h.type==="rectangle") return {x:h.width/2,y:h.height/2};
    return {x:Math.max(1,...h.points.map(p=>Math.abs(p.x))),y:Math.max(1,...h.points.map(p=>Math.abs(p.y)))};
  }
  function onSegment(p,a,b){
    const cross=(p.x-a.x)*(b.y-a.y)-(p.y-a.y)*(b.x-a.x);
    return Math.abs(cross)<1e-7 && p.x>=Math.min(a.x,b.x)-1e-7 && p.x<=Math.max(a.x,b.x)+1e-7 && p.y>=Math.min(a.y,b.y)-1e-7 && p.y<=Math.max(a.y,b.y)+1e-7;
  }
  function contains(h,p) {
    if(h.type==="circle") return p.x*p.x+p.y*p.y<=h.radius*h.radius;
    if(h.type==="ellipse") return (p.x/h.radius_x)**2+(p.y/h.radius_y)**2<=1;
    if(h.type==="rectangle") return Math.abs(p.x)<=h.width/2&&Math.abs(p.y)<=h.height/2;
    let inside=false;
    const pts=h.points;
    for(let i=0,j=pts.length-1;i<pts.length;j=i++){
      const a=pts[i],b=pts[j];
      if(onSegment(p,a,b))return true;
      if((a.y>p.y)!==(b.y>p.y) && p.x<(b.x-a.x)*(p.y-a.y)/(b.y-a.y)+a.x)inside=!inside;
    }
    return inside;
  }
  function hit(targets,size,p,found=new Set()) {
    let winner=null,best=Infinity;
    for(const t of targets){
      if(found.has(t.id))continue;
      const c=center(t,size), rel={x:p.x-c.x,y:p.y-c.y};
      const dist=rel.x**2+rel.y**2;
      if(contains(t.hitbox,rel)&&dist<best){winner=t;best=dist;}
    }
    return winner;
  }
  function fromBounds(type,x,y) {
    x=Math.max(1,x);y=Math.max(1,y);
    if(type==="circle")return {type,radius:round(Math.max(x,y))};
    if(type==="ellipse")return {type,radius_x:round(x),radius_y:round(y)};
    if(type==="rectangle")return {type,width:round(2*x),height:round(2*y)};
    return {type:"polygon",points:[{x:-x,y:-y},{x:x,y:-y},{x:x,y:y},{x:-x,y:y}].map(p=>({x:round(p.x),y:round(p.y)}))};
  }
  function scaleHitbox(h,s) {
    const result=clone(h);
    for(const k of ["radius","radius_x","radius_y","width","height"])
      if(k in result)result[k]=Math.max(.01,round(result[k]*s));
    if(result.points)result.points=result.points.map(p=>({x:round(p.x*s),y:round(p.y*s)}));
    return result;
  }
  function hull(points){
    const pts=points.slice().sort((a,b)=>a.x-b.x||a.y-b.y);
    const cross=(o,a,b)=>(a.x-o.x)*(b.y-o.y)-(a.y-o.y)*(b.x-o.x);
    const half=seq=>{const stack=[];for(const p of seq){while(stack.length>=2&&cross(stack.at(-2),stack.at(-1),p)<=0)stack.pop();stack.push(p);}return stack;};
    const a=half(pts),b=half(pts.slice().reverse());a.pop();b.pop();return a.concat(b);
  }
  function alphaHitbox(type, rgba, w, h, display) {
    // Sample the extreme visible pixels of each row; convex hull for polygon.
    let x=0,y=0,r=0; const pts=[];
    for(let j=0;j<h;j++){
      let lo=w,hi=-1;
      for(let i=0;i<w;i++)if(rgba[(j*w+i)*4+3]>=32){lo=Math.min(lo,i);hi=Math.max(hi,i);}
      if(hi<0)continue;
      for(const i of [lo,hi+1])for(const k of [j,j+1]){
        const p={x:(i/w-.5)*display.width,y:(k/h-.5)*display.height};
        pts.push(p);x=Math.max(x,Math.abs(p.x));y=Math.max(y,Math.abs(p.y));r=Math.max(r,Math.hypot(p.x,p.y));
      }
    }
    if(!pts.length)throw Error("Image contains no opaque pixels");
    if(type==="circle")return {type,radius:round(Math.max(r,1))};
    if(type==="ellipse")return fromBounds(type,x*Math.SQRT2,y*Math.SQRT2);
    if(type==="polygon"){
      const outline=hull(pts).map(p=>({x:round(p.x),y:round(p.y)}));
      if(outline.length>=3)return {type,points:outline};
    }
    return fromBounds(type,x,y);
  }
  function transform(p,v){return {x:p.x*v.scale+v.x,y:p.y*v.scale+v.y};}
  function inverse(p,v){return {x:(p.x-v.x)/v.scale,y:(p.y-v.y)/v.scale};}
  const api={clone,clamp,round,center,position,fit,bounds,contains,hit,fromBounds,scaleHitbox,alphaHitbox,transform,inverse};
  if(typeof module!=="undefined")module.exports=api;else root.G=api;
})(globalThis);
