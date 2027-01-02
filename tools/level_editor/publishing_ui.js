"use strict";
// Editor-owned state; no remote HTTP calls or tokens in the browser.
globalThis.PublishingUI=(()=>{
  let data=null, running=false, openFlag=false;
  const el=id=>document.getElementById(id);
  const text=(tag,value,cls="")=>{const n=document.createElement(tag);n.textContent=value??"";if(cls)n.className=cls;return n;};
  const badge=(value,tone="")=>{const n=text("span",value,"publish-badge");n.dataset.tone=tone;return n;};
  const tone=value=>["Unpublish","Will unpublish"].includes(value)?"danger":(["Draft","Updated","Review changes","Draft — in review","Update in review","In catalog — review changes"].includes(value)?"warn":"");
  const mb=n=>n===0?"0 MB":n<1048576?(n/1024).toFixed(1)+" KB":(n/1048576).toFixed(2)+" MB";
  const show=(message,error=false)=>{el("publishingStatus").textContent=message;el("publishingStatus").classList.toggle("error",error);};
  function row(values){const tr=document.createElement("tr");for(const v of values){const td=document.createElement("td");if(v instanceof Node)td.append(v);else td.textContent=v;tr.append(td);}return tr;}
  function controls(){
    const ready=!!data?.repo&&!data.repo.dirty&&!data.repo_error;
    const pending=!!data?.pending;
    const review=data?.review;
    el("publishingConnect").disabled=running||pending;
    el("publishingRefresh").disabled=running;
    el("publishingPath").disabled=el("publishingBranch").disabled=running||pending;
    el("publishingBuild").disabled=running||!ready||pending;
    el("publishingRetry").disabled=running||!ready||!pending;
    el("publishingConfirm").disabled=running||!review||!ready||pending||!!data?.review_stale||!review.diff.changed;
    el("publishingPublish").disabled=el("publishingConfirm").disabled||!el("publishingConfirm").checked;
    for(const b of el("publishingHistory").querySelectorAll("button"))b.disabled=running||!ready||pending;
    // Keep the editor hidden and prevent switching views during mutations.
    if(openFlag&&!el("publishingView").hidden){
      el("editorTab").disabled=el("settingsTab").disabled=el("publishingTab").disabled=running;
    }
  }
  function render(){
    const repo=data.repo, config=data.config||{}, pending=data.pending, review=data.review;
    if(config.path)el("publishingPath").value=config.path;
    if(config.branch)el("publishingBranch").value=config.branch;
    const b=el("publishingConnectionBadge");
    b.textContent=repo?(repo.dirty?"Local changes":"Connected"):"Not connected";
    b.dataset.tone=repo&&!repo.dirty?"":"warn";
    el("publishingRepoInfo").textContent=data.repo_error||(!repo?"Clone the content repo once in Terminal, then connect it here.":repo.dirty?"The checkout has local changes. Resolve in Terminal before releasing.":repo.branch+" · "+repo.head.slice(0,12)+" · Local checkout; remote is verified on publish.");
    if(data.last_push&&repo&&data.last_push.path===repo.path&&data.last_push.branch===repo.branch&&data.last_push.commit===repo.head)
      el("publishingRepoInfo").textContent+=" Last confirmed push: "+new Date(data.last_push.pushed_at).toLocaleString()+". Pages deployment is separate.";
    el("publishingPending").hidden=!pending;
    if(pending)el("publishingPendingInfo").textContent=pending.commit.slice(0,12)+" · A commit exists in the local clone. Push has not been confirmed. Retry sends only that commit; if origin diverged, resolve in Terminal.";
    el("publishingWorlds").replaceChildren(...data.worlds.map(w=>row([w.name,w.levels,w.committed,badge(w.status,tone(w.status))])));
    if(!data.worlds.length)el("publishingWorlds").append(row(["No saved worlds",0,0,"—"]));
    el("publishingReview").hidden=!review;
    el("publishingConfirm").checked=false;
    if(review){
      const diff=review.diff, stale=data.review_stale;
      el("publishingReviewTitle").textContent=review.rollback?"Rollback review · "+review.rollback.slice(0,12):"Release review";
      const mark=el("publishingReviewBadge");
      mark.textContent=stale?"Stale — rebuild":diff.changed?"Ready for confirmation":"No changes";
      mark.dataset.tone=stale?"danger":"";
      el("publishingReviewInfo").textContent=(review.rollback?"Historical package hashes verified.":"Registry and enabled downloadable levels validated. PNGs optimized; package hashes verified.")+" · "+new Date(review.created).toLocaleString()+(diff.order_changed?" · World order changed.":"");
      el("publishingMetrics").replaceChildren(...[[diff.levels,"Level packages"],[mb(diff.bytes),"Total catalog size"],[diff.new_packages,"New revisions"],[mb(diff.new_bytes),"New revision bytes"],[diff.reused,"Unchanged revisions"]].map(([v,label])=>{
        const box=text("div","","publish-metric");box.append(text("strong",v),text("span",label));return box;
      }));
      el("publishingDiff").replaceChildren(...diff.worlds.map(w=>{
        const details=text("details","","publish-level-details");
        details.append(text("summary",w.name));
        const list=text("ul","");
        for(const level of w.level_changes||[]){
          const li=text("li",level.name+" ("+level.id+") · "+level.status);
          li.append(text("small",[level.old_revision,level.new_revision].filter(Boolean).join(" → ")+(level.bytes?" · "+mb(level.bytes):"")));
          list.append(li);
        }
        details.append(list);
        return row([details,badge(w.status,tone(w.status)),w.added,w.updated,w.removed,mb(w.bytes)]);
      }));
      el("publishingWarnings").hidden=!review.warnings.length;
      el("publishingWarningList").replaceChildren(...review.warnings.map(w=>text("li",w)));
    }
    const history=el("publishingHistory");
    history.replaceChildren();
    for(const h of data.history){
      const item=text("div","","publish-history-row"), name=text("div"), btn=text("button","Review rollback");
      name.append(text("strong",h.message),text("small",h.commit.slice(0,12)+" · "+new Date(h.date).toLocaleString()));
      btn.onclick=()=>action("Preparing historical catalog…",async()=>{
        await api("/api/publishing/rollback",{commit:h.commit});return "Rollback prepared. Review changes before committing; authored levels are unchanged.";
      });
      item.append(name,btn);history.append(item);
    }
    if(!data.history.length)history.append(text("p","Connect a committed content checkout to view its catalog history.","help"));
    controls();
  }
  async function refresh(){
    data=await api("/api/publishing");
    render();
  }
  async function action(message,fn){
    if(running)return;
    running=true;show(message);controls();
    try{
      const result=await fn();
      await refresh();
      show(result||"Ready.");
    }catch(e){
      try{await refresh();}catch{}
      show(e.message,true);
    }finally{running=false;controls();}
  }
  function open(){
    if(state.busy||drag||state.mode!=="edit")return;
    if(!el("publishingView").hidden)return;
    if(dirty()&&!confirm("The publishing dashboard uses saved levels only. Your unsaved edits stay in the editor. Continue?"))return;
    el("editorView").hidden=true;
    el("settingsView").hidden=true;
    el("publishingView").hidden=false;
    document.body.classList.add("settings-active");
    for(const id of ["editorTab","settingsTab","publishingTab"]){
      el(id).classList.toggle("active",id==="publishingTab");
      el(id).setAttribute("aria-pressed",String(id==="publishingTab"));
    }
    openFlag=true;
    action("Loading publishing dashboard…",async()=>{return "Ready. Build and review saved content to prepare a release.";});
  }
  el("publishingTab").onclick=open;
  el("publishingRefresh").onclick=()=>action("Refreshing checkout…",async()=>"Checkout refreshed.");
  el("publishingConnect").onclick=()=>action("Checking separate content repository…",async()=>{
    await api("/api/publishing/connect",{path:el("publishingPath").value.trim(),branch:el("publishingBranch").value.trim()});
    return "Repository connected.";
  });
  el("publishingBuild").onclick=()=>action("Validating saved levels and optimizing content packages…",async()=>{
    // Refresh registry token, not the user's currently open unsaved level.
    const boot=await api("/api/bootstrap");
    await api("/api/publishing/review",{registry_version:boot.registry.version});
    return "Release prepared. Review additions, changes and removals below.";
  });
  el("publishingConfirm").onchange=controls;
  el("publishingPublish").onclick=()=>{
    if(!data?.review||!el("publishingConfirm").checked||!confirm("Commit and push this reviewed catalog to the connected GitHub branch? This changes which worlds are available after Pages deploys."))return;
    const token=data.review.token;
    action("Committing and checking the remote branch…",async()=>(await api("/api/publishing/publish",{confirm_token:token})).message);
  };
  el("publishingRetry").onclick=()=>{
    if(!data?.pending||!confirm("Retry pushing only the pending content release?"))return;
    const commit=data.pending.commit;
    action("Checking and pushing pending release…",async()=>(await api("/api/publishing/retry",{confirm_commit:commit})).message);
  };
  return {open,busy:()=>running};
})();
