'use strict';
let avatarViewProject=null,avatarRowsSignature='';let avatarBusy=false,avatarState=null,avatarShown=null,avatarReadinessSignature=null,replacementSummary=null,resolutionBusy=false;
const avatarRecoveryDrafts=new Map();
function avatarSubmissionRetryButton(id,authorization,jobs,label){
 const button=document.createElement('button');button.className='secondary';button.textContent=label;
 button.onclick=()=>action(async()=>{
  if(project?.id!==id||!window.confirm(`Queue ${jobs.length} paid HeyGen generation(s) under the existing authorization? Slides ${jobs.map(j=>j.slide).join(', ')}.`))return;
  button.disabled=true;
  try{await request('/api/avatar-retry-submission?id='+id,{authorization,jobs:jobs.map(j=>j.id),confirm:true});}
  finally{button.disabled=false;await loadAvatarStatus();}
 });
 return button;
}
function videoTrashButton(id,j){
 const b=document.createElement('button');b.type='button';b.className='secondary';
 const restore=j.stage==='In Trash';b.textContent=restore?'Restore video':'Move video to Trash';
 b.onclick=()=>action(async()=>{
  if(project?.id!==id)return;
  const warning=restore?'Restore this generated video?':'Move local generated video for Slide '+j.slide+' to Trash? Narration, source slides and previously exported PowerPoints stay unchanged. Restore it before assembling this slide again.';
  if(!window.confirm(warning))return;
  b.disabled=true;try{await request('/api/video-trash?id='+id,{operation:restore?'restore':'trash',job:j.id,confirm:true});avatarRowsSignature='';await loadAvatarStatus();message(restore?'Video restored.':'Video moved to Trash. No HeyGen request was made.');}finally{b.disabled=false;}
 });
 return b;
}
async function loadAvatarStatus(){
 if(!project||stopped||avatarBusy||(document.activeElement&&$('avatar-jobs').contains(document.activeElement)&&document.activeElement.tagName==='INPUT'))return;avatarBusy=true;const id=project.id;
 try{
  const d=await request('/api/avatar-status?id='+id);if(project?.id!==id)return;avatarState=d;avatarViewProject=id;
  const signature=JSON.stringify([id,d.authorization,d.ready,d.exceptions,d.jobs.map(j=>[j.id,j.stage])]);
  if(signature!==avatarReadinessSignature&&typeof assemblyReady!=='undefined'&&assemblyReady&&assemblyProject===id){await checkAssembly(false);avatarReadinessSignature=signature;}
  $('avatar-dashboard').hidden=!d.authorized;if(!d.authorized){avatarRowsSignature='';return;}if(avatarShown!==d.authorization){avatarShown=d.authorization;$('selection-summary').hidden=false;if(typeof studioNavigate!=='function'){$('review-panel').hidden=true;$('avatar-dashboard').scrollIntoView({block:'start'});}}
  $('avatar-summary').textContent=`${d.authorized} authorized · ${d.ready} Avatar Ready · ${d.provider_processing} provider processing · ${d.queued} queued · ${d.exceptions} exceptions${d.paused?' · Queue paused':''}`;
  $('pause-avatars').textContent=d.paused?'Resume Queue':'Pause Queue';
  const rowsSignature=JSON.stringify([id,d]);if(typeof studioFilterJobs==='function'&&rowsSignature===avatarRowsSignature)return;avatarRowsSignature=rowsSignature;const open=new Set([...$('avatar-jobs').querySelectorAll('details[open]')].map(x=>x.dataset.job));
  $('avatar-jobs').replaceChildren();
  const retryable=d.jobs.filter(j=>j.can_retry_submission);
  if(retryable.length>1)$('avatar-jobs').append(avatarSubmissionRetryButton(id,d.authorization,retryable,'Retry Eligible Submissions'));
  for(const j of d.jobs){
   const row=document.createElement('article'),title=document.createElement('h3');title.textContent=`Slide ${j.slide} — ${j.stage}${j.stage==='Avatar Ready'&&j.validation?.prepared_pause_seconds?` — ${j.validation.prepared_pause_seconds.toFixed(3)} s pause verified`:''}`;row.append(title);
   row.dataset.job=j.id;row.dataset.state=j.stage==='Exception'?'exception':j.stage==='Avatar Ready'?'ready':'active';if(typeof studioDecorateJob==='function')studioDecorateJob(row,j);
   const engine=document.createElement('p');engine.className='avatar-engine';
   engine.textContent=`Recorded job engine: ${(j.recorded_engine?avatarEngineLabel(j.recorded_engine):'Unknown (legacy)')} | Intended ${j.stage==='Exception'?'replacement':'selection'} engine: ${avatarEngineLabel({type:project?.engine_selection?.overrides?.find(o=>Number(o.number)===Number(j.slide))?.engine||(Number(j.slide)===1?project?.engine_selection?.intro||'avatar_iv':project?.engine_selection?.body||'avatar_iii')})}`;
   const cost=document.createElement('p');cost.className='avatar-cost';cost.textContent=j.stage==='Avatar Ready'?(avatarCostKnown(j.cost_estimate)?avatarExpectedCost({cost_estimate:j.cost_estimate,reusable_avatar:j.row.reusable_avatar}).replace('Expected generation cost','Historical generation estimate'):'Historical generation estimate unavailable'):avatarExpectedCost({cost_estimate:j.cost_estimate,reusable_avatar:j.row.reusable_avatar});
   row.append(engine,cost);
   const details=document.createElement('details');details.dataset.job=j.id;details.open=open.has(j.id);const label=document.createElement('summary');label.textContent='View Details';const pre=document.createElement('pre');pre.style.whiteSpace='pre-wrap';pre.textContent=JSON.stringify({take:j.take,engine:j.engine,cost_estimate:j.cost_estimate,authorization:j.authorization,job_id:j.video_id,narration_sha256:j.row.narration.sha256,output:j.output_path,placement:j.placement,validation:j.validation,error:j.error,history:j.history},null,2);details.append(label,pre);row.append(details);
   if(j.stage==='Authorized'){
    const generate=document.createElement('button');generate.textContent='Generate Authorized Selection';
    generate.onclick=()=>action(async()=>{generate.disabled=true;try{await request('/api/avatar-retry?id='+id,{job:j.id,action:'generate'});await loadAvatarStatus();}finally{generate.disabled=false;}});row.append(generate);
   }
   if(j.stage==='Exception'){
    if(j.can_retry_submission)row.append(avatarSubmissionRetryButton(id,d.authorization,[j],'Retry Submission'));
    const recoverable=j.exception_kind==='existing submission'||(j.submission_intent&&!j.recovery&&j.provider_status!=='failed');
    const error=document.createElement('p');error.textContent=recoverable?'Existing HeyGen submission could not be linked automatically. Recover the existing video to continue.':j.error;row.append(error);
    if(recoverable){
     const key=id+'/'+j.id, draft=avatarRecoveryDrafts.get(key)||{open:false,url:''};
     const box=document.createElement('div'),toggle=document.createElement('button');toggle.className='secondary';toggle.textContent='Recover Existing HeyGen Video';box.hidden=!draft.open;
     toggle.onclick=()=>{draft.open=!draft.open;box.hidden=!draft.open;avatarRecoveryDrafts.set(key,draft);};
     const label=document.createElement('label'),input=document.createElement('input'),submit=document.createElement('button');label.textContent='Paste HeyGen video URL: ';input.type='url';input.placeholder='https://app.heygen.com/videos/...';input.value=draft.url;input.oninput=()=>{draft.url=input.value;avatarRecoveryDrafts.set(key,draft);};label.append(input);submit.textContent='Recover & Continue';
     submit.onclick=()=>action(async()=>{submit.disabled=true;try{const result=await request('/api/avatar-recover?id='+id,{job:j.id,url:input.value.trim()});avatarRecoveryDrafts.delete(key);await loadAvatarStatus();message(result.stage==='Exception'?'Existing HeyGen video recovered, but the provider reports that it failed. No new generation was created.':'Existing HeyGen video recovered. LectureForge is continuing avatar processing.');}finally{submit.disabled=false;}});
     box.append(label,submit);row.append(toggle,box);
    }
    let actions=[];
    if(j.video_id&&j.provider_status!=='failed')actions.push(['resume','Resume known HeyGen job']);
    if(j.video_id&&j.provider_status==='completed')actions.push(['download','Retry avatar download']);
    if(j.raw_path)actions.push(['convert','Retry white-avatar conversion']);
    if(j.output_path||j.row.reusable_avatar)actions.push(['validate','Retry local validation']);
    if(j.provider_status==='failed')actions.push(['replacement','Authorize Replacement Generation']);
    if(j.can_resume_authorization){
     const resume=document.createElement('button');resume.className='secondary';resume.textContent='Resume Current Authorization';
     resume.onclick=()=>action(async()=>{
      replacementSummary=await request('/api/avatar-resume-authorization?id='+id+'&job='+j.id);
      replacementSummary.project_id=id;replacementSummary.endpoint='resume-authorization';
      $('confirm-replacement').disabled=false;$('confirm-replacement').textContent='Resume Current Authorization';
      $('replacement-summary').textContent=`Slide ${replacementSummary.slide} — ${replacementSummary.title} · Take ${replacementSummary.selected_take} · Keep existing authorization ${replacementSummary.authorization}. Restore this job to Authorized; no new authorization or HeyGen submission.`;
      $('replacement-purpose').textContent='This preserves the existing authorization and records the resolved exception in history. Use Generate Authorized Selection separately to start generation.';
      $('replacement-confirmation').hidden=false;$('replacement-confirmation').scrollIntoView({block:'start'});
     });row.append(resume);
    }
    if(!j.can_resume_authorization&&j.exception_kind==='stale authorization'&&!j.submission_intent&&!j.video_id&&!j.raw_path&&!j.output_path&&!j.existing_submission_id)actions.push(['reauthorize','Reauthorize Current Selection']);
    for(const [kind,text] of actions){const b=document.createElement('button');b.className='secondary';b.textContent=text;b.onclick=()=>action(async()=>{if(kind==='replacement'||kind==='reauthorize'){$('replacement-purpose').textContent='This authorizes one paid generation for the selection shown. Authorization does not submit a HeyGen job. Choose Generate Authorized Selection afterward to start.';replacementSummary=await request('/api/avatar-'+kind+'?id='+id+'&job='+j.id);replacementSummary.project_id=id;replacementSummary.endpoint=kind;$('confirm-replacement').disabled=avatarEngineLabel(replacementSummary.engine)==='Unknown'||!avatarCostKnown(replacementSummary.cost_estimate);$('confirm-replacement').textContent=kind==='replacement'?'Authorize Replacement Generation':'Reauthorize Current Selection';const preset=replacementSummary.avatar_preset?.avatar;$('replacement-summary').textContent=`Slide ${replacementSummary.slide} — ${replacementSummary.title} · Take ${replacementSummary.selected_take} · Avatar ${preset?.name||preset?.id} | Recorded job engine: ${(j.recorded_engine?avatarEngineLabel(j.recorded_engine):'Unknown (legacy)')} | Replacement engine: ${avatarCostLabel(replacementSummary)} · ${replacementSummary.expected_new_provider_jobs} NEW HeyGen job · ${replacementSummary.reusable_avatars} reused · PAID generation authorization only - use Generate Authorized Selection afterward`;$('replacement-confirmation').hidden=false;$('replacement-confirmation').scrollIntoView({block:'start'});return;}const body={job:j.id,action:kind};await request('/api/avatar-retry?id='+project.id,body);await loadAvatarStatus();});row.append(b);}
   }
   if(j.stage==='Avatar Ready'&&j.calibration?.status==='preview ready'){const review=document.createElement('button');review.type='button';review.textContent='Review avatar framing';review.onclick=()=>action(async()=>{await loadSelectionReview();studioNavigate('avatars');$('avatar-framing')?.scrollIntoView({block:'start'});});row.append(review);}
   if(j.stage==='In Trash'||(['Avatar Ready','Exception'].includes(j.stage)&&(j.raw_path||j.output_path)&&!j.lease&&(!j.submission_intent||j.provider_terminal)))row.append(videoTrashButton(id,j));
   if(typeof studioFinalizeJob==='function')studioFinalizeJob(row,j);$('avatar-jobs').append(row);
  }
  const historical=(d.historical_jobs||[]).filter(j=>j.stage==='In Trash'||(['Avatar Ready','Exception'].includes(j.stage)&&(j.raw_path||j.output_path)&&!j.lease&&(!j.submission_intent||j.provider_terminal)));
  if(historical.length){const section=document.createElement('details'),label=document.createElement('summary');label.textContent='Historical videos ('+historical.length+')';section.append(label);for(const j of historical){const row=document.createElement('div'),name=document.createElement('span');row.className='readiness-row';name.textContent='Slide '+j.slide+' - '+j.stage+' - '+avatarEngineLabel(j.recorded_engine||j.engine);row.append(name,videoTrashButton(id,j));section.append(row);}$('avatar-jobs').append(section);}
 }catch(e){message(e.message,true);}finally{avatarBusy=false;}
}
$('pause-avatars').onclick=()=>action(async()=>{if(!avatarState||offlineQA)return;const id=project.id,paused=!avatarState.paused;await request('/api/avatar-pause?id='+id,{paused});await loadAvatarStatus();if(project?.id===id)message(paused?'Queue paused. Already submitted jobs continue.':'Queue resumed.');});
$('confirm-replacement').onclick=()=>action(async()=>{
 if(!replacementSummary||resolutionBusy)return;
 const summary=replacementSummary;if(summary.project_id!==project.id){replacementSummary=null;$('replacement-confirmation').hidden=true;return;}
 resolutionBusy=true;$('confirm-replacement').disabled=true;
 try{await request('/api/avatar-'+summary.endpoint+'?id='+summary.project_id,{job:summary.job,confirm:true,expected:summary.selection_binding});replacementSummary=null;$('replacement-confirmation').hidden=true;await loadAvatarStatus();message('Current selection authorized. Choose Generate Authorized Selection to start generation.');}finally{resolutionBusy=false;$('confirm-replacement').disabled=false;}
});
$('cancel-replacement').onclick=()=>{replacementSummary=null;$('replacement-confirmation').hidden=true;};
setInterval(loadAvatarStatus,2000);
