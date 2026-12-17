'use strict';
// Presentation-only workspace. Existing Studio handlers remain the authority for writes,
// paid requests, recovery, and source identity. Navigation itself makes no provider calls.
const studioSteps=['prepare','narration','avatars','production','assemble'];
let studioProjectId=null,studioStage='prepare',studioSlideSignature='',studioModeBusy=false,prepareNumber=null,prepareItems=new Map();
function studioStore(key,value){try{if(localStorage.getItem(key)!==value)localStorage.setItem(key,value);}catch{}}
function studioRead(key){try{return localStorage.getItem(key);}catch{return null;}}
// Appearance is a browser preference, not lecture state. No project or provider request.
const studioThemes=['forge-mist','quiet-harbor','warm-stone','midnight-studio'];
function studioApplyTheme(value,{persist=false}={}){
 const theme=studioThemes.includes(value)?value:'forge-mist';
 document.documentElement.dataset.theme=theme;
 $('studio-theme').value=theme;
 if(persist)studioStore('lectureforge-theme',theme);
}
studioApplyTheme(studioRead('lectureforge-theme'));
$('studio-theme').addEventListener('change',()=>studioApplyTheme($('studio-theme').value,{persist:true}));
function studioText(id,value){const element=$(id);if(element&&element.textContent!==value)element.textContent=value;}
function studioDecorateProjectCard(button,p){const title=document.createElement('strong');title.textContent=p.name;const info=document.createElement('small');const last=studioRead(studioStageKey(p.id));info.textContent=p.slides+' slides'+(studioSteps.includes(last)?' · Last viewed: '+last:'');button.replaceChildren(title,info);}
function studioUpdateMode(){const banner=$('studio-mode-banner');banner.hidden=!offlineQA;$('narration-qa-help').hidden=!offlineQA;if(!offlineQA)return;for(const id of ['generate','narration-test','authorize-preview','confirm-avatars','create-recording','retry-assembly','refresh-avatar-looks']){const button=$(id);button.disabled=true;button.title='Disabled in isolated real-file QA.';}}
function studioOutputMode(p=project){return p?.output_mode==='voice'||(!p?.output_mode&&studioRead('lectureforge-output:'+p?.id)==='voice')?'voice':'avatar';}
function studioFormatHelp(mode){return mode==='voice'?'Prepare, review narration, then assemble. Avatar generation is not required.':'Prepare, review narration, generate avatars, then assemble.';}
function studioSyncFormat(){
 if(!project)return;
 const mode=studioOutputMode();$('project-output-mode').value=mode;$('assembly-mode').value=mode;
 studioText('project-format-help',studioFormatHelp(mode));if($('review-selections').dataset.running!=='true')studioText('review-selections',mode==='voice'?'Continue to assembly':'Review avatar plan');
 const jobs=typeof avatarViewProject!=='undefined'&&avatarViewProject===project.id?avatarState:null;
 const hasJobs=!!jobs?.authorized;
 const avatar=document.querySelector('[data-step="avatars"]'),production=document.querySelector('[data-step="production"]');
 avatar.hidden=mode==='voice';production.hidden=mode==='voice'&&!hasJobs;
 production.querySelector('strong').textContent=mode==='voice'?'Existing avatar jobs':'Production';
 production.querySelector('span').hidden=mode==='voice';
 $('assemble-step-number').textContent=mode==='voice'?'03':'05';
 $('studio-steps').dataset.mode=mode;
 const active=assemblyProject===project.id&&assemblyState?.current&&!['Complete','Exception'].includes(assemblyState.current.stage);
 const disabled=studioModeBusy||assemblySubmitting||!!active;
 $('project-output-mode').disabled=$('assembly-mode').disabled=disabled;
}
async function studioSetFormat(mode){
 if(!project||studioModeBusy)return;
 const id=project.id;
 if(!['avatar','voice'].includes(mode))throw Error('Choose a lecture format.');
 if(assemblyProject===id&&assemblyState?.current&&!['Complete','Exception'].includes(assemblyState.current.stage))throw Error('Wait for the current assembly to complete before changing the lecture format.');
 if(project.output_mode===mode){studioSyncFormat();return;}
 studioModeBusy=true;
 try{
  const result=await request('/api/workflow-mode?id='+id,{mode});
  if(project?.id!==id)return;
  project.output_mode=result.mode;studioStore('lectureforge-output:'+id,result.mode);
  assemblyReady=null;$('create-recording').disabled=true;
  if(typeof setAssemblyModeUI==='function')setAssemblyModeUI();
  studioRefresh();message(result.mode==='voice'?'Voice-only format saved. Avatar generation is skipped. Existing paid jobs, if any, continue.':'Avatar + narration format saved. Existing media and selections are unchanged.');
  if(studioStage==='assemble')await checkAssembly();
 }finally{studioModeBusy=false;if(project?.id===id)studioSyncFormat();}
}
function studioStageKey(id){return 'lectureforge-workspace-stage:'+id;}
function studioSlideKey(id){return 'lectureforge-workspace-slide:'+id;}
function studioNavigate(stage,{scroll=true,persist=true}={}){
 if(!project||!studioSteps.includes(stage)||stopped)return;
 if(studioOutputMode()==='voice'&&stage==='avatars')stage='assemble';
 if(studioOutputMode()==='voice'&&stage==='production'&&!(typeof avatarViewProject!=='undefined'&&avatarViewProject===project.id&&avatarState?.authorized))stage='assemble';
 studioStage=stage;
 $('project').classList.add('workspace-ready');
 for(const panel of document.querySelectorAll('[data-workspace-stage]')){
  const active=panel.dataset.workspaceStage===stage;panel.classList.toggle('is-current',active);
 }
 for(const link of document.querySelectorAll('[data-step]')){
  if(link.dataset.step===stage)link.setAttribute('aria-current','step');else link.removeAttribute('aria-current');
 }
 if(persist)studioStore(studioStageKey(project.id),stage);
 if(stage==='narration'&&project.slides.some(s=>s.enabled)){
  $('review-panel').hidden=false;
  if(narration)renderReview();
 }
 if(stage==='avatars')$('engine-picker').open=true;
 if(stage==='assemble')action(async()=>{await loadAssembly();await checkAssembly();});
 if(scroll)window.scrollTo({top:0,behavior:'instant'});
 studioRefresh();
}
function studioProjectRendered(){
 if(!project)return;
 if(studioProjectId!==project.id){
  studioProjectId=project.id;studioSlideSignature='';prepareNumber=Number(studioRead('lectureforge-prepare-slide:'+project.id))||null;
  const remembered=Number(studioRead(studioSlideKey(project.id)));
  if(project.slides.some(s=>s.number===remembered&&s.enabled))reviewNumber=remembered;
  $('studio-slide-filter').value='all';$('studio-job-filter').value='all';$('script-import-status').textContent='Choosing a file imports and saves its scripts automatically. Use headings such as ## Slide 1.';$('script-import').value='';$('script-paste').open=false;studioText('prepare-scope-status','');studioText('narration-action-status','');
  const stage=studioRead(studioStageKey(project.id));
  studioNavigate(studioSteps.includes(stage)?stage:'prepare',{scroll:false});
 }
 studioBuildPrepare();
 studioRefresh();
}
function prepareRows(){return [...$('slides').children];}
function prepareScope(){
 const rows=prepareRows(),included=rows.filter(r=>r.querySelector('.enabled').checked);
 const missing=included.filter(r=>!r.querySelector('.script').value.trim()).map(r=>Number(r.dataset.number));
 return {rows,included,missing};
}
function studioBuildPrepare(){
 const scope=prepareScope(),list=$('prepare-slide-list');list.replaceChildren();prepareItems=new Map();studioText('prepare-scope-status','');
 for(const row of scope.rows){
  const n=Number(row.dataset.number),slide=project.slides.find(s=>s.number===n),enabled=row.querySelector('.enabled');
  const heading=row.querySelector('h3');heading.textContent='Slide '+n+' - '+slide.title;enabled.hidden=true;row.append(enabled);
  const item=document.createElement('div');item.className='prepare-slide-item';item.dataset.slide=n;
  const check=document.createElement('input');check.type='checkbox';check.setAttribute('aria-label','Include slide '+n+' in media production');check.checked=enabled.checked;
  const button=document.createElement('button');button.type='button';button.className='secondary prepare-slide-choice';button.dataset.slide=n;
  const name=document.createElement('strong');name.textContent='Slide '+n+' - '+slide.title;
  const status=document.createElement('small');button.append(name,status);item.append(check,button);list.append(item);
  prepareItems.set(n,{row,check,button,status,item});
  check.onchange=()=>{enabled.checked=check.checked;row.classList.toggle('disabled',!check.checked);changed();studioText('prepare-scope-status','Slide '+n+(check.checked?' included.':' excluded.'));};
  button.onclick=()=>studioPrepareShow(n);
 }
 const initial=scope.rows.find(r=>Number(r.dataset.number)===prepareNumber)||scope.rows.find(r=>r.querySelector('.enabled').checked)||scope.rows[0];
 if(initial)studioPrepareShow(Number(initial.dataset.number));else studioPrepareRefresh();
}
function studioPrepareShow(n,focus=false){
 const selected=prepareItems.get(n);if(!selected)return;
 prepareNumber=n;studioStore('lectureforge-prepare-slide:'+project.id,String(n));
 for(const [number,entry] of prepareItems){entry.row.hidden=number!==n;if(number===n)entry.button.setAttribute('aria-current','true');else entry.button.removeAttribute('aria-current');}
 studioPrepareRefresh();
 if(focus){selected.row.scrollIntoView({block:'center'});selected.row.querySelector('.script').focus({preventScroll:true});}
}
function studioPrepareRefresh(){
 if(!project||!prepareItems.size)return;
 const {included,missing,rows}=prepareScope(),current=prepareItems.get(prepareNumber);
 studioText('prepare-scope-count',included.length+' of '+rows.length+' included');
 studioText('prepare-script-count',(included.length-missing.length)+' of '+included.length+(dirty?' included scripts ready (draft)':' included scripts saved'));
 $('prepare-script-count').dataset.ready=String(included.length>0&&!missing.length);
 studioText('prepare-missing-scripts',!included.length?'No slides included.':missing.length?'Missing scripts: Slides '+missing.slice(0,12).join(', ')+(missing.length>12?' and '+(missing.length-12)+' more':''):'All included slides have narration scripts.');
 studioText('prepare-edit-status',typeof saveInFlight!=='undefined'&&saveInFlight?'Saving...':dirty?'Unsaved changes':'Saved');
 for(const entry of prepareItems.values()){
  const enabled=entry.row.querySelector('.enabled').checked,hasScript=!!entry.row.querySelector('.script').value.trim();
  entry.check.checked=enabled;entry.item.dataset.included=String(enabled);entry.status.dataset.state=!enabled?'excluded':hasScript?'ready':'missing';
  const label=!enabled?(hasScript?'Excluded · script retained':'Excluded'):hasScript?'Included · script ready':'Included · missing script';
  if(entry.status.textContent!==label)entry.status.textContent=label;
 }
 if(current)studioText('prepare-current-scope',current.check.checked?'Included in media production':'No new media on this slide. Script is retained.');
}
function studioSlideState(s){
 const n=narration?.slides?.find(x=>x.number===s.number);
 return n?.selected_take?'selected':n?.takes?.some(t=>['failed','uncertain','local exception'].includes(t.state))?'failed':n?.takes?.length&&n.takes.every(t=>t.state==='ready')?'review':n?.takes?.length?'generating':'missing';
}
const studioStatusLabels={selected:'Selected',failed:'Needs attention',review:'Ready to review',generating:'Generating',missing:'Not generated'};
function studioSlides(){
 if(!project)return;
 const enabled=project.slides.filter(s=>s.enabled), filter=$('studio-slide-filter').value;
 if(!narration){const loading='loading:'+project.id;if(studioSlideSignature!==loading){studioSlideSignature=loading;$('studio-slide-list').replaceChildren();}studioText('studio-filter-count','Checking saved narration...');for(const b of $('slide-filter-buttons').querySelectorAll('button'))b.disabled=true;$('review-slide').disabled=true;$('review-panel').hidden=true;$('studio-review-empty').hidden=false;studioText('studio-review-empty','Checking saved narration...');return;}
 for(const b of $('slide-filter-buttons').querySelectorAll('button'))b.disabled=false;$('review-slide').disabled=!enabled.length;$('review-panel').hidden=!enabled.length;studioText('studio-review-empty',enabled.length?'Select an included slide to review its narration.':'No slides included. Return to Prepare to choose slides.');
 const signature=JSON.stringify([project.id,project.source.sha256,filter,enabled.map(s=>[s.number,s.title,studioSlideState(s)])]);
 const list=$('studio-slide-list');
 if(signature!==studioSlideSignature){
  studioSlideSignature=signature;
  const priorFocus=document.activeElement?.dataset?.slide;list.replaceChildren();
  for(const s of enabled){
   const state=studioSlideState(s);
   if(filter==='approved'&&state!=='selected'||filter==='attention'&&state==='selected')continue;
   const button=document.createElement('button');button.type='button';button.className='secondary studio-slide-card';button.dataset.slide=s.number;button.dataset.state=state;
   const image=document.createElement('img');image.alt='';image.loading='lazy';image.src='/api/thumbnail?id='+encodeURIComponent(project.id)+'&slide='+s.number+'&source='+encodeURIComponent(project.source.sha256);image.onerror=()=>{image.hidden=true;let tries=Number(image.dataset.retries||0);if(tries<3){image.dataset.retries=String(tries+1);setTimeout(()=>{if(image.isConnected){image.hidden=false;image.src=image.src;}},4000);}};
   const name=document.createElement('strong');name.textContent='Slide '+s.number+' · '+s.title;
   const status=document.createElement('small');status.textContent=studioStatusLabels[state];button.append(image,name,status);
   button.onclick=()=>studioSelectReview(s.number);
   list.append(button);
   if(priorFocus===String(s.number))button.focus({preventScroll:true});
  }
  if(!list.children.length){const empty=document.createElement('p');empty.className='muted';empty.textContent='No slides match this filter.';list.append(empty);}
 }
 for(const button of list.querySelectorAll('button')){if(Number(button.dataset.slide)===reviewNumber)button.setAttribute('aria-current','true');else button.removeAttribute('aria-current');}
 const count=enabled.filter(s=>studioMatches(s,filter)).length;studioText('studio-filter-count',count+' of '+enabled.length+' included slides shown');
 for(const b of $('slide-filter-buttons').querySelectorAll('button')){const f=b.dataset.filter,n=enabled.filter(s=>studioMatches(s,f)).length;b.setAttribute('aria-pressed',String(f===filter));studioTextButton(b,({all:'All',attention:'To review',approved:'Selected'})[f]+' ('+n+')');}
 const offFilter=enabled.some(s=>s.number===reviewNumber&&!studioMatches(s,filter));$('studio-filter-current').hidden=!offFilter;if(offFilter)studioText('studio-filter-current','Reviewing Slide '+reviewNumber+' (outside this list filter).');
 if(enabled.some(s=>s.number===reviewNumber))studioStore(studioSlideKey(project.id),String(reviewNumber));
 $('studio-review-empty').hidden=enabled.length>0&&!$('review-panel').hidden;
 if(!enabled.length)$('review-panel').hidden=true;const selected=narration?.slides?.find(s=>s.number===reviewNumber)?.selected_take;
 [...$('takes').children].forEach((card,i)=>{card.dataset.selected=String(selected===i+1);});

}
function studioTextButton(b,text){if(b.textContent!==text)b.textContent=text;}
function studioMatches(s,f){return f==='all'||f==='approved'&&studioSlideState(s)==='selected'||f==='attention'&&studioSlideState(s)!=='selected';}
function studioSelectReview(n,{keepFilter=false}={}){
 const s=project?.slides.find(s=>s.enabled&&s.number===n);if(!s)return;
 if(!keepFilter&&!studioMatches(s,$('studio-slide-filter').value))$('studio-slide-filter').value='all';
 reviewNumber=n;$('review-panel').hidden=false;renderReview();studioRefresh();
}
function studioFilterReview(f){
 $('studio-slide-filter').value=f;
 const matches=project?.slides.filter(s=>s.enabled&&studioMatches(s,f))||[];
 if(matches.length&&!matches.some(s=>s.number===reviewNumber))studioSelectReview(matches[0].number,{keepFilter:true});else studioSlides();
}
function studioPlacementPreview(){
 if(!project||studioStage!=='assemble')return;const n=Number($('placement-slide').value),preview=$('studio-placement-preview'),img=$('studio-placement-slide-image'),outline=$('studio-placement-outline');
 if(!n||!project.source.width_emu||!project.source.height_emu){preview.hidden=true;return;}preview.hidden=false;preview.style.aspectRatio=project.source.width_emu+' / '+project.source.height_emu;const src='/api/thumbnail?id='+encodeURIComponent(project.id)+'&slide='+n+'&source='+encodeURIComponent(project.source.sha256);if(img.getAttribute('src')!==src){img.hidden=false;img.src=src;img.onerror=()=>{img.hidden=true;$('placement-guide').textContent='Slide preview unavailable. You can still position the avatar using the guide or precise values.';};img.onload=()=>{$('placement-guide').textContent='Placement guide, not the final presenter crop. Changes do not regenerate media.';};}
 const [left,top,width]=['left','top','width'].map(k=>Number($('placement-'+k).value));const height=width*project.source.width_emu/project.source.height_emu*560/640;const valid=placementValid([left,top,width]);outline.hidden=!valid;if(valid){Object.assign(outline.style,{left:left+'%',top:top+'%',width:width+'%',height:height+'%'});}
}
function studioFilterJobs(){
 const filter=$('studio-job-filter').value;
 for(const row of $('avatar-jobs').querySelectorAll('article')){
  const state=row.dataset.state;row.hidden=filter==='exceptions'?state!=='exception':filter==='ready'?state!=='ready':filter==='active'?state==='ready'||state==='exception':false;
 }
}
let previewStatusBusy=false;
async function studioPreviewStatus(){if(!project||stopped||studioStage!=='narration'||previewStatusBusy)return;previewStatusBusy=true;const id=project.id;try{const status=await request('/api/thumbnail-status?id='+id);if(project?.id!==id)return;const element=$('studio-preview-error');element.hidden=status.state!=='exception';if(!element.hidden)element.textContent='Slide previews could not be exported. Your imported PowerPoint and script edits are safe. If PowerPoint is busy, try Refresh previews when it is available. '+(status.error||'');}catch{}finally{previewStatusBusy=false;}}
function studioRefresh(){
 studioUpdateMode();if(!project||stopped||$('project').hidden)return;
 if(studioProjectId!==project.id){studioProjectRendered();return;}
 const enabled=project.slides.filter(s=>s.enabled), withScripts=enabled.filter(s=>s.script?.trim()).length;
 const selected=enabled.filter(s=>studioSlideState(s)==='selected').length;
 studioText('studio-project-facts',project.source.original_name+' · '+enabled.length+' of '+project.slides.length+' slides enabled');
 studioText('step-prepare',withScripts+' / '+enabled.length+' scripts');
 if(studioStage==='prepare')studioPrepareRefresh();
 studioSyncFormat();
 studioText('step-narration',narration?selected+' / '+enabled.length+' selected':'Loading narration...');
 $('saved').dataset.dirty=String(dirty);
 const a=typeof avatarViewProject!=='undefined'&&avatarViewProject===project.id?avatarState:null;
 const reviewed=typeof selectionProjectId!=='undefined'&&selectionProjectId===project.id?selectionReview:null;
 const jobs=reviewed?.current?.snapshot;studioText('studio-avatar-name',jobs?.avatar_preset?.avatar?'Selected avatar: '+jobs.avatar_preset.avatar.name:'Avatar not yet loaded');
 studioText('step-avatars',jobs?jobs.expected_new_provider_jobs+' new · '+jobs.reusable_avatars+' reusable':'Configure & authorize');
 studioText('step-production',a?.authorized?a.ready+' / '+a.authorized+' ready'+(a.exceptions?' · '+a.exceptions+' exceptions':''):'No authorized jobs');
 $('studio-production-empty').hidden=!!a?.authorized;
 studioText('studio-queue-status',studioOutputMode()==='voice'&&!a?.authorized?'Voice-only: no avatar jobs needed':a?.authorized?(a.exceptions?'Attention: '+a.exceptions+' exception(s). ':'')+a.ready+' / '+a.authorized+' avatars ready'+(a.paused?' · paused':a.provider_processing?' · '+a.provider_processing+' processing':''):'No authorized avatar jobs');
 const assembly=typeof assemblyProject!=='undefined'&&assemblyProject===project.id?assemblyState:null;
 studioText('step-assemble',assembly?.current?.stage==='Complete'?'Recording ready':assembly?.current?.stage==='Exception'?'Needs attention':assembly?.current?.stage||'Recording PowerPoint');
 if(studioStage==='narration')studioSlides();
 if(studioStage==='production')studioFilterJobs();if(studioStage==='assemble'&&assemblyMode()==='avatar')studioPlacementPreview();
}
function studioTakeSelected(number){
 if(project&&studioStage==='narration'&&reviewNumber===number&&$('studio-auto-next').checked&&!$('next').disabled)$('next').click();
 studioRefresh();
}
function studioRestoreReview(){
 // Existing saved review/confirmation continues to govern authorization; the selected
 // presentation stage merely controls what the instructor can see.
 if(studioStage==='narration'&&project?.slides.some(s=>s.enabled)){$('review-panel').hidden=false;renderReview();}
}
for(const button of document.querySelectorAll('[data-step],[data-go]'))button.addEventListener('click',()=>studioNavigate(button.dataset.step||button.dataset.go));
$('studio-edit-script').addEventListener('click',()=>{if(!project)return;const number=reviewNumber;studioNavigate('prepare',{scroll:false});studioPrepareShow(number,true);});$('studio-slide-filter').addEventListener('change',()=>studioFilterReview($('studio-slide-filter').value));for(const b of $('slide-filter-buttons').querySelectorAll('button'))b.onclick=()=>studioFilterReview(b.dataset.filter);
async function prepareContinue(){if(!project)return;const {included,missing}=prepareScope();if(!included.length)throw Error('Include at least one slide before continuing.');if(missing.length){studioPrepareShow(missing[0],true);throw Error('Add narration scripts to included slides before continuing (missing: '+missing.join(', ')+').');}await save();studioNavigate('narration');message('Slides and scripts saved. Continue by generating or reviewing narration.');}
for(const id of ['prepare-continue','prepare-continue-bottom'])$(id).onclick=()=>runButton($(id),'Saving...',prepareContinue);
$('prepare-save').onclick=()=>runButton($('prepare-save'),'Saving...',async()=>{if(!dirty){message('All slide choices and scripts are already saved.');return;}await save();});for(const id of ['placement-slide','placement-left','placement-top','placement-width'])$(id).addEventListener('input',studioPlacementPreview);
$('studio-job-filter').addEventListener('change',studioFilterJobs);
$('new-output-mode').addEventListener('change',()=>studioText('new-format-help',studioFormatHelp($('new-output-mode').value)));
$('project-output-mode').addEventListener('change',()=>action(async()=>{const mode=$('project-output-mode').value;try{await studioSetFormat(mode);}finally{studioSyncFormat();}}));
$('studio-auto-next').checked=studioRead('lectureforge-auto-next')==='true';
$('studio-auto-next').addEventListener('change',()=>studioStore('lectureforge-auto-next',String($('studio-auto-next').checked)));
document.addEventListener('keydown',event=>{
 if(!project||stopped)return;
 if((event.ctrlKey||event.metaKey)&&event.key.toLowerCase()==='s'){event.preventDefault();$('save').click();return;}
 if(studioStage!=='narration'||event.altKey||event.ctrlKey||event.metaKey||/INPUT|TEXTAREA|SELECT|BUTTON|AUDIO/.test(document.activeElement?.tagName||'')||document.activeElement?.isContentEditable)return;
 if(event.key==='ArrowLeft'&&!$('previous').disabled){event.preventDefault();$('previous').click();}
 if(event.key==='ArrowRight'&&!$('next').disabled){event.preventDefault();$('next').click();}
});
setInterval(studioRefresh,800);setInterval(studioPreviewStatus,3000);
studioRefresh();
