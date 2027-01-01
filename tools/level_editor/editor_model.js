/* Editor-only navigation and viewport helpers. No DOM or game dependencies. */
(function(root){
  function layerVisibility(mode="scene",preview=false,decorations=true){
    if(preview)return {background:true,targets:true,decorations:true};
    if(mode==="targets")return {background:false,targets:true,decorations:false};
    if(mode==="decorations")return {background:false,targets:false,decorations:true};
    if(mode==="skeleton")return {background:false,targets:true,decorations:true};
    return {background:true,targets:true,decorations:!!decorations};
  }
  function levelGroups(registry, levels){
    const byPath=new Map(levels.map(l=>[l.path,l]));
    const registered=new Set();
    const groups=registry.categories.map(category=>{
      const items=category.levels.map(entry=>{
        registered.add(entry.path);
        const file=byPath.get(entry.path);
        return {...entry,name:file?.name||entry.id,missing:!file||file.id!==entry.id};
      });
      return {id:category.id,name:category.name,enabled:category.enabled!==false,items};
    });
    const items=levels.filter(l=>!registered.has(l.path));
    return [...groups,{id:"__unregistered__",name:"Unregistered",enabled:true,items,unregistered:true}];
  }
  const parts=path=>path.replace(/^res:\/\//,"").split("/").filter(p=>p&&p!==".");
  function assetTree(paths, configuredRoots){
    const roots=[...new Set(configuredRoots.map(r=>parts(r).join("/")))].sort();
    const base={name:"",key:"",files:[],children:[]};
    function folder(parent,name,key){
      let item=parent.children.find(v=>v.name===name);
      if(!item){item={name,key,files:[],children:[]};parent.children.push(item);}
      return item;
    }
    for(const path of [...new Set(paths)].sort()){
      const full=parts(path).join("/");
      // A nested configured root wins over a broader root.
      const match=roots.filter(r=>full.startsWith(r+"/")).sort((a,b)=>b.length-a.length)[0];
      let parent=base;
      if(roots.length>1&&match)parent=folder(parent,match,"root:"+match);
      const relative=match?full.slice(match.length+1):full;
      const folders=relative.split("/").slice(0,-1);
      for(const name of folders)parent=folder(parent,name,parent.key+"/"+name);
      parent.files.push(path);
    }
    function finish(item){
      item.children.sort((a,b)=>a.name.localeCompare(b.name));
      item.count=item.files.length+item.children.reduce((n,c)=>n+finish(c),0);
      return item.count;
    }
    finish(base);
    return base;
  }
  const orientations=["scene","portrait","landscape"];
  function orientation(value){return orientations.includes(value)?value:"scene";}
  // Letterbox a 9:16 or 16:9 editor viewport; never alter level data.
  function viewportFrame(w,h,mode,padding=12){
    if(mode==="scene"||!orientations.includes(mode))return {x:0,y:0,width:w,height:h};
    const aw=Math.max(1,w-2*padding),ah=Math.max(1,h-2*padding),ratio=mode==="portrait"?9/16:16/9;
    const width=Math.min(aw,ah*ratio),height=width/ratio;
    return {x:(w-width)/2,y:(h-height)/2,width,height};
  }
  function fitView(frame,size,padding=18){
    const scale=Math.max(.0001,Math.min(Math.max(1,frame.width-2*padding)/size.width,Math.max(1,frame.height-2*padding)/size.height));
    return {scale,x:frame.x+(frame.width-size.width*scale)/2,y:frame.y+(frame.height-size.height*scale)/2};
  }
  function insideFrame(p,f){return p.x>=f.x&&p.y>=f.y&&p.x<=f.x+f.width&&p.y<=f.y+f.height;}
  function previewHit(targets,size,p,found,G){
    let best=null,distance=Infinity;
    for(const t of targets){
      if(found.has(t.id))continue;
      const c=G.center(t,size),dx=p.x-c.x,dy=p.y-c.y,a=-(t._placement_rotation??t.rotation_degrees??0)*Math.PI/180,scale=t._placement_scale||1;
      const local={x:(Math.cos(a)*dx-Math.sin(a)*dy)/scale,y:(Math.sin(a)*dx+Math.cos(a)*dy)/scale};
      const d=dx*dx+dy*dy;
      if(d<distance&&G.contains(t.hitbox,local)){best=t;distance=d;}
    }
    return best;
  }
  const api={layerVisibility,previewHit,levelGroups,assetTree,orientation,viewportFrame,fitView,insideFrame};
  if(typeof module!=="undefined")module.exports=api;else root.EditorModel=api;
})(globalThis);
