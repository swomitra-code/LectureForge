'use strict';
let assemblyReady=null,assemblyProject=null,assemblyBusy=false,assemblySubmitting=false,assemblyState=null,choiceTimer=null;
const assemblyMode=()=>$('assembly-mode').value==='voice'?'voice':'avatar';
function setAssemblyModeUI(){const voice=assemblyMode()==='voice';$('assembly-placement-panel').hidden=voice;$('assembly-mode-help').textContent=voice?'Embed the selected narration on each enabled slide. No new avatar jobs or HeyGen charges; existing submitted jobs are unaffected.':'Embed verified presenter video on each enabled slide.';$('create-recording').textContent=voice?'Create voice-only PowerPoint':'Create recording PowerPoint';}
function placementForm(){if(!assemblyReady)return;const n=Number($('placement-slide').value);const p=assemblyReady.placement.overrides.find(x=>x.slide===n)?.placement||assemblyReady.default_placement;for(const k of ['left','top','width'])$('placement-'+k).value=(p[k]*100).toFixed(4);}
async function checkAssembly(refreshPlacement=true){
 if(!project||stopped)return;
 const id=project.id,mode=assemblyMode();setAssemblyModeUI();const d=await request('/api/assembly-ready?id='+id+(mode==='voice'?'&mode=voice':''));
 if(project?.id!==id||assemblyMode()!==mode)return;
 assemblyReady={...d,mode};assemblyProject=id;
 $('assembly-gate').textContent=d.ready&&mode==='voice'?`${d.snapshot.slides.length} slides have verified selected audio. Ready for voice-only assembly.`:d.ready?`${d.snapshot.slides.length} slides ready for assembly ? `+d.snapshot.slides.map(s=>`Slide ${s.slide}: ${s.engine_label} (verified reuse)`).join('; '):d.errors.join('\n');
 const active=assemblyState?.current&&!['Complete','Exception'].includes(assemblyState.current.stage);
 $('create-recording').disabled=offlineQA||dirty||active||!d.ready;
 if(refreshPlacement&&mode==='avatar'){
  const selected=$('placement-slide').value;
  $('placement-slide').replaceChildren();
  for(const s of project.slides.filter(s=>s.enabled)){const o=document.createElement('option');o.value=s.number;o.textContent='Slide '+s.number;$('placement-slide').append(o);}
  if([...$('placement-slide').options].some(o=>o.value===selected))$('placement-slide').value=selected;
  placementForm();
 }
}
async function loadAssembly(){
 if(!project||stopped||assemblyBusy)return;
 assemblyBusy=true;const id=project.id;
 try{
  const changedProject=assemblyProject!==id;
  if(changedProject){assemblyReady=null;assemblyState=null;assemblyProject=id;$('assembly-mode').value=localStorage.getItem('lectureforge-output:'+id)==='voice'?'voice':'avatar';await checkAssembly();}
  const d=await request('/api/assembly-status?id='+id);
  if(project?.id!==id)return;
  assemblyState=d;const c=d.current,active=c&&!['Complete','Exception'].includes(c.stage);
  const stale=c?.stage==='Complete'&&assemblyReady&&c.binding!==assemblyReady.binding;
  $('assembly-mode').disabled=!!active||assemblySubmitting;
  $('assembly-progress').textContent=stale?'Previous recording available. Inputs changed; create a new recording.':c?(c.stage==='Complete'?'RECORDING POWERPOINT READY':c.stage+(c.slide?' - Slide '+c.slide:'')+(c.error?' - '+c.error:'')):'';
  $('create-recording').disabled=offlineQA||dirty||active||!assemblyReady?.ready||assemblyReady.mode!==assemblyMode();
  $('retry-assembly').hidden=c?.stage!=='Exception'||(c.mode||'avatar')!==assemblyMode();$('retry-assembly').disabled=offlineQA;
  $('recording-path').textContent=d.last_success?.output||'';$('recording-kind').textContent=d.last_success?(d.last_success.mode==='voice'?'Last completed: voice-only':'Last completed: avatar + narration'):'';
  $('open-recording').hidden=$('open-output').hidden=!d.last_success;
  if(changedProject)$('output-folder').value=c?.folder||'';
 }catch(e){message(e.message,true);}finally{assemblyBusy=false;}
}
async function createRecording(){
 if(assemblySubmitting)return;if(offlineQA)throw Error('Final assembly is disabled in isolated QA.');
 let submitted=false;
 assemblySubmitting=true;$('assembly-mode').disabled=true;$('create-recording').disabled=true;$('retry-assembly').disabled=true;
 $('assembly-progress').textContent='Validating readiness...';message('Validating Recording PowerPoint inputs.');
 try{
  await save();await checkAssembly();
  if(!assemblyReady.ready)throw Error(assemblyReady.errors.join('; ')||'Recording PowerPoint inputs are not ready.');
  $('assembly-progress').textContent='Readiness passed. Submitting assembly request...';
  const accepted=await request('/api/assembly-create?id='+project.id,{expected:assemblyReady.binding,folder:$('output-folder').value,mode:assemblyMode()});
  submitted=true;
  assemblyState=accepted;$('assembly-progress').textContent=accepted.current?.stage||'Assembly request accepted';
  message('Assembly request accepted. Progress will update here.');await loadAssembly();
 }catch(e){$('assembly-progress').textContent='Assembly request failed - '+e.message;throw e;}
 finally{assemblySubmitting=false;await loadAssembly();if(!submitted)$('create-recording').disabled=offlineQA||dirty||!assemblyReady?.ready;}
}
$('assembly-mode').onchange=()=>action(async()=>{if(!project)return;assemblyReady=null;$('create-recording').disabled=true;localStorage.setItem('lectureforge-output:'+project.id,assemblyMode());await checkAssembly();});
$('check-assembly').onclick=()=>action(checkAssembly);$('create-recording').onclick=$('retry-assembly').onclick=()=>action(createRecording);$('placement-slide').onchange=placementForm;
async function savePlacement(reset){if(!assemblyReady)await checkAssembly();const width=Number($('placement-width').value)/100;const p=reset?null:{left:Number($('placement-left').value)/100,top:Number($('placement-top').value)/100,width,height:width*project.source.width_emu/project.source.height_emu*560/640};await request('/api/assembly-placement?id='+project.id,{slide:Number($('placement-slide').value),placement:p,version:assemblyReady.placement.version});await checkAssembly();message('Placement saved. Narration and avatar media are unchanged.');}
$('placement-save').onclick=()=>action(()=>savePlacement(false));$('placement-reset').onclick=()=>action(()=>savePlacement(true));
$('open-recording').onclick=()=>action(()=>request('/api/recording-open?id='+project.id,{kind:'deck'}));$('open-output').onclick=()=>action(()=>request('/api/recording-open?id='+project.id,{kind:'folder'}));
$('choose-output').onclick=()=>action(async()=>{const id=project.id;await request('/api/output-choose?id='+id,{});clearInterval(choiceTimer);let count=0;choiceTimer=setInterval(async()=>{try{const d=await request('/api/output-choice?id='+id);if(++count>120||['selected','cancelled'].includes(d.state)){clearInterval(choiceTimer);if(project?.id===id&&d.state==='selected')$('output-folder').value=d.path;}}catch{clearInterval(choiceTimer);}},1000);});
setInterval(loadAssembly,2000);
