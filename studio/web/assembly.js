'use strict';
let assemblyReady=null,assemblyProject=null,assemblyBusy=false,assemblySubmitting=false,assemblyState=null,choiceTimer=null;
const assemblyMode=()=>typeof studioOutputMode==='function'?studioOutputMode():($('assembly-mode').value==='voice'?'voice':'avatar');
function setAssemblyModeUI(){const voice=assemblyMode()==='voice';$('assembly-placement-panel').hidden=voice;$('assembly-mode-help').textContent=voice?'Embed the selected narration on each enabled slide. No new avatar jobs or HeyGen charges; existing submitted jobs are unaffected.':'Embed verified presenter video on each enabled slide.';$('create-recording').textContent=voice?'Create voice-only PowerPoint':'Create recording PowerPoint';}
let destinationProject=null,destinationMode=null,destinationAutoName='',outputPreferences=null,outputPreferenceSaving=false;
const outputValue=()=>($('output-folder').value||'').trim();
const defaultOutputFolder=()=>outputPreferences?.default_folder||'';
function outputControls(){
 const active=assemblyState?.current&&assemblyProject===project?.id&&!['Complete','Exception'].includes(assemblyState.current.stage);
 const locked=!!active||assemblySubmitting||outputPreferenceSaving||destinationProject!==project?.id;
 $('output-filename').disabled=locked;$('output-folder').disabled=locked;
 $('choose-output').disabled=locked||!!choiceTimer;
 const folder=outputValue(),saved=defaultOutputFolder(),same=folder.toLowerCase()===saved.toLowerCase();
 $('output-default-status').textContent=saved?'Default: '+saved:'Default: project output folder';
 $('output-make-default').disabled=locked||!folder||same;
 $('output-use-default').disabled=locked||same;
 $('output-clear-default').hidden=!saved;$('output-clear-default').disabled=locked;
}
function syncOutputFilename(){
 if(!assemblyReady||destinationProject!==project?.id||assemblyReady.mode!==assemblyMode())return;
 const next=assemblyReady.default_filename||'';
 const input=$('output-filename');
 if(destinationMode!==assemblyMode()){
  if(!input.value||input.value===destinationAutoName)input.value=next;
  destinationMode=assemblyMode();
 }
 destinationAutoName=next;input.placeholder=next||'Automatic file name';
}
async function initializeOutput(id,current){
 if(destinationProject===id)return;
 const prefs=await request('/api/output-preferences');
 if(project?.id!==id)return;
 outputPreferences=prefs;destinationProject=id;destinationMode=assemblyMode();
 destinationAutoName=assemblyReady?.default_filename||'';
 const pending=current&&current.stage!=='Complete';
 $('output-folder').value=pending&&current.folder?current.folder:(defaultOutputFolder()||current?.folder||'');
 $('output-filename').value=current&&(current.mode||'avatar')===destinationMode&&current.filename?current.filename:destinationAutoName;
 $('output-filename').placeholder=destinationAutoName||'Automatic file name';
 outputControls();
}
async function saveOutputPreference(clear=false){
 const id=project?.id;if(!id||outputPreferenceSaving)return;
 const previous=defaultOutputFolder();
 outputPreferenceSaving=true;outputControls();
 try{
  const prefs=await request('/api/output-preferences',{default_folder:clear?'':outputValue()});
  if(project?.id!==id)return;
  outputPreferences=prefs;
  if(!clear)$('output-folder').value=prefs.default_folder;
  else if(outputValue().toLowerCase()===previous.toLowerCase())$('output-folder').value='';
  message(clear?'Default output folder cleared.':'Default output folder saved.');
 }finally{outputPreferenceSaving=false;outputControls();}
}
$('output-folder').oninput=outputControls;
$('output-make-default').onclick=()=>action(()=>saveOutputPreference());
$('output-clear-default').onclick=()=>action(()=>saveOutputPreference(true));
$('output-use-default').onclick=()=>{$('output-folder').value=defaultOutputFolder();outputControls();};
let placementDraft=null,placementSaving=false,placementGesture=null;
const placementKeys=['left','top','width'];
const placementFactor=()=>project.source.width_emu/project.source.height_emu*560/640;
const placementValues=()=>placementKeys.map(k=>{const v=$('placement-'+k).value;return String(v).trim()===''?NaN:Number(v);});
function placementFields(values){placementKeys.forEach((k,i)=>{$('placement-'+k).value=values[i].toFixed(4);});if(typeof studioPlacementPreview==='function')studioPlacementPreview();}
function placementStatus(text=''){
 const pending=!!placementDraft?.dirty;
 $('placement-status').textContent=text|| (pending?'Unsaved placement':'');
 $('placement-save').hidden=!pending;$('placement-discard').hidden=!pending;
 $('placement-save').disabled=placementSaving;$('placement-discard').disabled=placementSaving;
 $('placement-reset').disabled=placementSaving||!placementDraft?.slide;
 $('placement-slide').disabled=placementSaving||!!placementGesture;if(typeof studioPlacementControls==='function')studioPlacementControls();
 for(const k of placementKeys)$('placement-'+k).disabled=placementSaving;
}
function placementForm(force=false){
 if(!assemblyReady||assemblyReady.mode!=='avatar'||!assemblyReady.placement)return;
 const n=Number($('placement-slide').value),same=placementDraft?.id===project.id&&placementDraft?.slide===n;
 if(!force&&same&&(placementDraft.dirty||placementGesture||placementSaving))return;
 placementDraft={id:project.id,slide:n,version:assemblyReady.placement.version,dirty:false};
 if(!n){placementStatus('No enabled slides.');return;}
 const p=assemblyReady.placement.overrides.find(x=>x.slide===n)?.placement||project.slides.find(s=>s.number===n)?.placement_override||assemblyReady.default_placement;
 $('placement-width').max=Math.min(30,30/placementFactor()).toFixed(4);
 placementFields(placementKeys.map(k=>p[k]*100));placementStatus();
}
function markPlacement(){if(!placementDraft?.slide||placementSaving)return;placementDraft.dirty=true;placementStatus();if(typeof studioPlacementPreview==='function')studioPlacementPreview();}
function placementValid(values){const [l,t,w]=values,h=w*placementFactor();return values.every(Number.isFinite)&&l>=0&&t>=0&&w>=1&&w<=30.00000001&&h<=30.00000001&&l+w<=100.00000001&&t+h<=100.00000001;}
function beginPlacement(e){
 if(placementSaving||placementGesture||!placementDraft?.slide||e.button!==0||!placementValid(placementValues()))return;
 const frame=$('studio-placement-preview').getBoundingClientRect();
 if(!frame.width||!frame.height)return;
 e.preventDefault();
 placementGesture={pointer:e.pointerId,id:project.id,slide:placementDraft.slide,x:e.clientX,y:e.clientY,w:$('studio-placement-preview').clientWidth,h:$('studio-placement-preview').clientHeight,values:placementValues(),resize:e.target.id==='placement-resize',wasDirty:placementDraft.dirty,moved:false,capture:e.target};
 e.target.setPointerCapture(e.pointerId);placementStatus('Drag to position or resize');
}
function movePlacement(e){
 const g=placementGesture;if(!g||g.pointer!==e.pointerId||g.id!==project?.id)return;if(e.pointerType==='mouse'&&!(e.buttons&1)){endPlacement(e,true);return;}
 const dx=(e.clientX-g.x)*100/g.w,dy=(e.clientY-g.y)*100/g.h;
 if(!g.moved&&Math.abs(dx)+Math.abs(dy)<0.05)return;
 const f=placementFactor(),[l,t,w]=g.values;
 const clamp=(x,lo,hi)=>Math.floor(Math.max(lo,Math.min(x,hi))*10000+1e-7)/10000;
 let values;
 if(g.resize){const delta=Math.abs(dx)>=Math.abs(dy/f)?dx:dy/f;values=[l,t,clamp(w+delta,1,Math.min(30,30/f,100-l,(100-t)/f))];}
 else values=[clamp(l+dx,0,100-w),clamp(t+dy,0,100-w*f),w];
 if(!placementValid(values))return;
 g.moved=true;placementFields(values);markPlacement();placementStatus('Release to save');
}
function endPlacement(e,cancel=false){
 const g=placementGesture;if(!g||g.pointer!==e.pointerId)return;
 placementGesture=null;
 if(g.capture.hasPointerCapture(e.pointerId))g.capture.releasePointerCapture(e.pointerId);
 if(g.id!==project?.id||g.slide!==placementDraft?.slide)return;
 if(cancel){placementFields(g.values);placementDraft.dirty=g.wasDirty;placementStatus();return;}
 placementStatus();
 if(g.moved)action(()=>savePlacement(false));
}
const placementOutline=$('studio-placement-outline');
placementOutline.onpointerdown=beginPlacement;
if(typeof window!=='undefined'){window.addEventListener('pointermove',movePlacement);window.addEventListener('pointerup',e=>endPlacement(e));window.addEventListener('pointercancel',e=>endPlacement(e,true));window.addEventListener('blur',()=>{if(placementGesture)endPlacement({pointerId:placementGesture.pointer},true);});}
for(const k of placementKeys)$('placement-'+k).oninput=markPlacement;
$('placement-discard').onclick=()=>action(async()=>{if(placementSaving)return;await checkAssembly(false);placementForm(true);});

async function checkAssembly(refreshPlacement=true){
 if(!project||stopped)return;
 const id=project.id,version=project.version,mode=assemblyMode();setAssemblyModeUI();const d=await request('/api/assembly-ready?id='+id+(mode==='voice'?'&mode=voice':''));
 if(project?.id!==id||project.version!==version||assemblyMode()!==mode)return;
 assemblyReady={...d,mode};assemblyProject=id;syncOutputFilename();
 $('assembly-gate').textContent=d.ready&&mode==='voice'?`${d.snapshot.slides.length} slides have verified selected audio. Ready for voice-only assembly.`:d.ready?`${d.snapshot.slides.length} slides ready for assembly.`:d.errors.join('\n');
 const active=assemblyState?.current&&!['Complete','Exception'].includes(assemblyState.current.stage);
 $('create-recording').disabled=offlineQA||dirty||destinationProject!==id||active||!d.ready||!!(mode==='avatar'&&placementDraft?.id===id&&placementDraft.dirty);
 if(refreshPlacement&&mode==='avatar'){
  const selected=$('placement-slide').value;
  $('placement-slide').replaceChildren();
  for(const s of project.slides.filter(s=>s.enabled)){const o=document.createElement('option');o.value=s.number;o.textContent='Slide '+s.number+' - '+s.title;$('placement-slide').append(o);}
  if([...$('placement-slide').options].some(o=>o.value===selected))$('placement-slide').value=selected;
  placementForm();
 }
 if(typeof studioAssemblyPresentation==='function')studioAssemblyPresentation();
}
async function loadAssembly(){
 if(!project||stopped||assemblyBusy)return;
 assemblyBusy=true;const id=project.id;
 try{
  const changedProject=assemblyProject!==id;
  if(changedProject){assemblyReady=null;assemblyState=null;assemblyProject=id;$('assembly-mode').value=assemblyMode();}
  if(!assemblyReady)await checkAssembly();
  const d=await request('/api/assembly-status?id='+id);
  if(project?.id!==id)return;
  assemblyState=d;const c=d.current,active=c&&!['Complete','Exception'].includes(c.stage);
  await initializeOutput(id,c);if(project?.id!==id)return;
  const stale=c?.stage==='Complete'&&assemblyReady&&c.binding!==assemblyReady.binding;
  $('assembly-mode').disabled=!!active||assemblySubmitting;
  $('assembly-progress').textContent=stale?'Previous recording available. Inputs changed; create a new recording.':c?(c.stage==='Complete'?'RECORDING POWERPOINT READY':c.stage+(c.slide?' - Slide '+c.slide:'')+(c.error?' - '+c.error:'')):'';
  $('create-recording').disabled=offlineQA||dirty||active||!assemblyReady?.ready||assemblyReady.mode!==assemblyMode()||!!(assemblyMode()==='avatar'&&placementDraft?.id===id&&(placementDraft.dirty||placementSaving));
  $('retry-assembly').hidden=c?.stage!=='Exception'||(c.mode||'avatar')!==assemblyMode();$('retry-assembly').disabled=offlineQA;
  $('recording-path').textContent=d.last_success?.output||'';$('recording-kind').textContent=d.last_success?(d.last_success.mode==='voice'?'Last completed: voice-only':'Last completed: avatar + narration'):'';
  $('open-recording').hidden=$('open-output').hidden=!d.last_success;
  syncOutputFilename();outputControls();if(typeof studioAssemblyPresentation==='function')studioAssemblyPresentation();
 }catch(e){message(e.message,true);}finally{assemblyBusy=false;}
}
async function createRecording(){
 if(assemblySubmitting)return;if(outputPreferenceSaving||destinationProject!==project?.id)throw Error('Wait for the output settings to finish loading or saving.');if(offlineQA)throw Error('Final assembly is disabled in isolated QA.');
 if(assemblyMode()==='avatar'&&placementDraft?.id===project?.id&&(placementDraft.dirty||placementSaving))throw Error('Save or discard the pending avatar placement before assembly.');
 let submitted=false,failure='';
 assemblySubmitting=true;outputControls();$('assembly-mode').disabled=true;$('create-recording').disabled=true;$('retry-assembly').disabled=true;
 $('assembly-progress').textContent='Validating readiness...';message('Validating Recording PowerPoint inputs.');
 try{
  await save();await checkAssembly();
  if(!assemblyReady.ready)throw Error(assemblyReady.errors.join('; ')||'Recording PowerPoint inputs are not ready.');
  $('assembly-progress').textContent='Readiness passed. Submitting assembly request...';
  const accepted=await request('/api/assembly-create?id='+project.id,{expected:assemblyReady.binding,folder:$('output-folder').value,filename:$('output-filename').value,mode:assemblyMode()});
  submitted=true;
  assemblyState=accepted;if(accepted.current){$('output-filename').value=accepted.current.filename||$('output-filename').value;$('output-folder').value=accepted.current.folder||$('output-folder').value;}$('assembly-progress').textContent=accepted.current?.stage||'Assembly request accepted';
  message('Assembly request accepted. Progress will update here.');await loadAssembly();
 }catch(e){failure='Assembly request failed - '+e.message;$('assembly-progress').textContent=failure;throw e;}
 finally{assemblySubmitting=false;outputControls();await loadAssembly();if(!submitted){$('create-recording').disabled=offlineQA||dirty||!assemblyReady?.ready;if(failure)$('assembly-progress').textContent=failure;}}
}
$('assembly-mode').onchange=()=>action(async()=>{if(!project)return;const mode=$('assembly-mode').value;try{await studioSetFormat(mode);}finally{studioSyncFormat();}});
$('check-assembly').onclick=()=>typeof runButton==='function'?runButton($('check-assembly'),'Checking...',async()=>{await checkAssembly();message(assemblyReady?.ready?'Readiness check passed.':'Readiness check complete. Review the listed requirements.',false);}):action(checkAssembly);$('create-recording').onclick=$('retry-assembly').onclick=()=>action(createRecording);$('placement-slide').onchange=()=>{if(placementDraft?.id===project?.id&&(placementDraft.dirty||placementSaving)){$('placement-slide').value=String(placementDraft.slide);placementStatus('Save or discard the pending placement before changing slides.');}else placementForm();};
async function savePlacement(reset){
 if(placementSaving||!project||assemblyMode()!=='avatar')return;
 if(!assemblyReady||assemblyProject!==project.id)await checkAssembly();
 const id=project.id,slide=Number($('placement-slide').value),values=placementValues();
 if(!slide||!placementDraft||placementDraft.id!==id||placementDraft.slide!==slide)throw Error('Select an enabled slide.');
 if(!reset&&!placementValid(values)){placementDraft.dirty=true;placementStatus('Invalid position or size. Keep the avatar inside the slide.');throw Error('Invalid avatar placement.');}
 const [left,top,width]=values.map(v=>v/100),p=reset?null:{left,top,width,height:width*placementFactor()};
 placementSaving=true;placementStatus('Saving placement...');
 try{
  await request('/api/assembly-placement?id='+id,{slide,placement:p,version:placementDraft.version});
  if(project?.id!==id)return;
  placementDraft.dirty=false;await checkAssembly();placementForm(true);
  placementStatus(reset?'Project default restored':'Placement saved');message('Placement saved. Narration and avatar media are unchanged.');
 }catch(e){if(project?.id===id){placementDraft.dirty=true;placementStatus('Unable to save. Retry or discard to reload saved placement.');}throw e;}
 finally{placementSaving=false;placementStatus(project?.id===id?$('placement-status').textContent:'');}
}
$('placement-save').onclick=()=>action(()=>savePlacement(false));$('placement-reset').onclick=()=>action(()=>savePlacement(true));
$('open-recording').onclick=()=>action(()=>request('/api/recording-open?id='+project.id,{kind:'deck'}));$('open-output').onclick=()=>action(()=>request('/api/recording-open?id='+project.id,{kind:'folder'}));
$('choose-output').onclick=()=>action(async()=>{
 const button=$('choose-output'),id=project.id;if(button.disabled)return;button.disabled=true;
 const original=button.textContent;button.textContent='Choosing folder...';
 function finish(){clearInterval(choiceTimer);choiceTimer=null;button.textContent=original;outputControls();}
 try{await request('/api/output-choose?id='+id,{folder:$('output-folder').value});message('Choose a folder in the Windows Explorer dialog.');
 let count=0,polling=false;choiceTimer=setInterval(async()=>{if(polling)return;polling=true;try{
  const d=await request('/api/output-choice?id='+id);if(++count>300||['selected','cancelled','error'].includes(d.state)){finish();if(project?.id===id){if(d.state==='selected'){$('output-folder').value=d.path;outputControls();message('Output folder selected.');}else message(d.state==='cancelled'?'Folder selection cancelled.':d.error||'Folder selection did not complete.',d.state==='error');}}
 }catch(e){finish();if(project?.id===id)message(e.message,true);}finally{polling=false;}},1000);
 }catch(e){finish();throw e;}
});
setInterval(loadAssembly,2000);
