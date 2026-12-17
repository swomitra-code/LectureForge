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
const studioStageNames={prepare:'Prepare',narration:'Narration',avatars:'Avatars',production:'Production',assemble:'Assemble'};
function studioCache(id){try{return JSON.parse(studioRead('lectureforge-library:'+id)||'{}');}catch{return {};}}
function studioOpenedProject(id){studioStore('lectureforge-recent:'+id,String(Date.now()));}
function studioDecorateProjectCard(button,p){
 const cached=studioCache(p.id),mode=p.output_mode||cached.mode||'avatar',group=studioRead('lectureforge-group:'+p.id)||'';
 const title=document.createElement('strong');title.textContent=p.name;
 const info=document.createElement('small');info.textContent=[group,p.slides+' slides',mode==='voice'?'Voice-only':'Avatar + narration'].filter(Boolean).join(' · ');
 const state=document.createElement('span');state.className='library-card-status';state.textContent=cached.status?'Last checked: '+cached.status:'Open to check progress';
 const task=document.createElement('span');task.className='library-card-action';task.textContent=cached.next?'Continue to '+studioStageNames[cached.next]:'Open lecture';
 if(cached.progress!==undefined){const progress=document.createElement('progress');progress.max=100;progress.value=cached.progress;progress.setAttribute('aria-label','Last checked workflow stage progress');button.append(title,info,state,progress,task);}else button.append(title,info,state,task);
}
function studioRenderLibrary(){
 const term=$('lecture-search').value.trim().toLowerCase(),format=$('lecture-format-filter').value,sort=$('lecture-sort').value;
 const items=projects.filter(p=>[p.name,studioRead('lectureforge-group:'+p.id)||''].join(' ').toLowerCase().includes(term)&&(format==='all'||(p.output_mode||studioCache(p.id).mode||'avatar')===format));
 const groupOf=p=>studioRead('lectureforge-group:'+p.id)||'Uncategorized';
 items.sort((a,b)=>sort==='course'?groupOf(a).localeCompare(groupOf(b))||a.name.localeCompare(b.name):sort==='name'?a.name.localeCompare(b.name):sort==='modified'?(Date.parse(b.modified_utc)||0)-(Date.parse(a.modified_utc)||0)||a.name.localeCompare(b.name):(Number(studioRead('lectureforge-recent:'+b.id))||0)-(Number(studioRead('lectureforge-recent:'+a.id))||0)||a.name.localeCompare(b.name));
 const list=$('project-list');list.replaceChildren();studioText('library-count',items.length+' of '+projects.length+' lectures');
 let lastGroup=null;for(const p of items){if(sort==='course'&&groupOf(p)!==lastGroup){lastGroup=groupOf(p);const heading=document.createElement('h3');heading.className='library-group-heading';heading.textContent=lastGroup;list.append(heading);}const b=document.createElement('button');b.type='button';b.className='secondary library-card';studioDecorateProjectCard(b,p);b.onclick=()=>action(async()=>{const cache=studioCache(p.id);if(studioSteps.includes(cache.next))studioStore(studioStageKey(p.id),cache.next);studioProjectId=null;await openProject(p.id);});list.append(b);}
 if(!items.length){const empty=document.createElement('p');empty.className='muted';empty.textContent=projects.length?'No lectures match your search.':'No saved lectures yet. Create a lecture from a PowerPoint.';list.append(empty);}
}
for(const id of ['lecture-search','lecture-sort','lecture-format-filter'])$(id).addEventListener(id==='lecture-search'?'input':'change',studioRenderLibrary);
$('cancel-new').onclick=()=>{if(sourceBusy)return;$('new-form').hidden=true;$('projects').hidden=false;};
$('lecture-group').onclick=()=>{if(!project)return;const group=window.prompt('Course or module (optional, remembered on this browser)',studioRead('lectureforge-group:'+project.id)||'');if(group!==null){studioStore('lectureforge-group:'+project.id,group.trim().slice(0,100));message('Course / module label saved on this browser.');}};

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
 if(!['avatar','voice'].includes(mode))throw Error('Choose a lecture format.');if(mode!==studioOutputMode()&&placementDraft?.id===id&&(placementDraft.dirty||placementSaving||placementGesture))throw Error('Save or discard the pending avatar placement before changing lecture format.');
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
 if(studioStage!==stage){$('placement-batch-confirm').hidden=true;if(!$('message').classList.contains('error'))$('message').textContent='';}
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
 studioMovePlacement(stage);
 if(stage==='assemble')action(async()=>{await loadAssembly();await checkAssembly();});
 if(stage==='production')action(loadAvatarStatus);
 if(stage==='prepare')studioPrepareKeepVisible();
 if(scroll)window.scrollTo({top:0,behavior:'instant'});
 studioRefresh();
}
function studioProjectRendered(){
 if(!project)return;
 if(studioProjectId!==project.id){
  $('prepare-setup').open=!project.slides.some(s=>s.script?.trim());
  $('script-import-report').hidden=true;$('engine-picker').open=false;$('avatar-picker').open=false;$('avatar-placement-host').hidden=true;$('placement-batch-confirm').hidden=true;
  assemblyProject=null;assemblyReady=null;assemblyState=null;placementDraft=null;assemblyUIKey='';avatarViewProject=null;avatarState=null;avatarRowsSignature='';$('avatar-dashboard').hidden=true;$('avatar-jobs').replaceChildren();$('assembly-progress').textContent='';$('recording-kind').textContent='';$('recording-path').textContent='';$('open-recording').hidden=$('open-output').hidden=$('retry-assembly').hidden=true;$('create-recording').disabled=true;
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
  const status=document.createElement('small');const pic=document.createElement('img');pic.alt='';pic.loading='lazy';pic.src='/api/thumbnail?id='+encodeURIComponent(project.id)+'&slide='+n+'&source='+encodeURIComponent(project.source.sha256);pic.onerror=()=>{pic.hidden=true;};button.append(pic,name,status);item.append(check,button);list.append(item);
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
 // Scroll only the slide list; never move the entire page on a slide selection.
 studioPrepareKeepVisible();
 if(focus){selected.row.scrollIntoView({block:'center'});selected.row.querySelector('.script').focus({preventScroll:true});}
}
function studioPrepareKeepVisible(){
 const item=prepareItems.get(prepareNumber)?.item,nav=item?.closest('.prepare-slide-navigator');if(!nav?.clientHeight)return;
 const r=item.getBoundingClientRect(),v=nav.getBoundingClientRect();if(r.top<v.top)nav.scrollTop-=v.top-r.top+2;if(r.bottom>v.bottom)nav.scrollTop+=r.bottom-v.bottom+2;
}
window.addEventListener('resize',()=>{if(studioStage==='prepare')studioPrepareKeepVisible();});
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
 if(current){studioText('prepare-current-scope',current.check.checked?'Included in media production':'No new media; script retained.');const text=current.row.querySelector('.script').value.trim(),words=text?text.split(/\s+/).length:0,pause=Number(current.row.querySelector('.pause').value)||0;studioText('prepare-estimate',words?words+' words · approx. '+studioDuration(words/145*60+pause):'No script yet');} $('prepare-next-missing').hidden=!missing.length;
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
 if(!project||!(studioStage==='assemble'||studioStage==='avatars'&&!$('avatar-placement-host').hidden))return;const n=Number($('placement-slide').value),preview=$('studio-placement-preview'),img=$('studio-placement-slide-image'),outline=$('studio-placement-outline');
 if(!n||!project.source.width_emu||!project.source.height_emu){preview.hidden=true;return;}preview.hidden=false;preview.style.aspectRatio=project.source.width_emu+' / '+project.source.height_emu;const src='/api/thumbnail?id='+encodeURIComponent(project.id)+'&slide='+n+'&source='+encodeURIComponent(project.source.sha256);if(img.getAttribute('src')!==src){img.hidden=false;img.src=src;img.onerror=()=>{img.hidden=true;$('placement-guide').textContent='Slide preview unavailable. You can still position the avatar using the guide or precise values.';};img.onload=()=>{$('placement-guide').textContent='Placement guide, not the final presenter crop. Changes do not regenerate media.';};}
 const [left,top,width]=['left','top','width'].map(k=>Number($('placement-'+k).value));const height=width*project.source.width_emu/project.source.height_emu*560/640;const valid=placementValid([left,top,width]);outline.hidden=!valid;if(valid){Object.assign(outline.style,{left:left+'%',top:top+'%',width:width+'%',height:height+'%'});}
}
function studioFilterJobs(){
 const filter=$('studio-job-filter').value;
 let count=0;for(const row of $('avatar-jobs').querySelectorAll('article')){
  const state=row.dataset.state;row.hidden=filter==='exceptions'?state!=='exception':filter==='ready'?state!=='ready':filter==='active'?state==='ready'||state==='exception':false;if(!row.hidden)count++;
 }$('queue-empty-filter').hidden=count>0||$('avatar-dashboard').hidden;for(const b of document.querySelectorAll('[data-job-filter]'))b.setAttribute('aria-pressed',String(b.dataset.jobFilter===filter));
}
let previewStatusBusy=false;
async function studioPreviewStatus(){if(!project||stopped||studioStage!=='narration'||previewStatusBusy)return;previewStatusBusy=true;const id=project.id;try{const status=await request('/api/thumbnail-status?id='+id);if(project?.id!==id)return;const element=$('studio-preview-error');element.hidden=status.state!=='exception';if(!element.hidden)element.textContent='Slide previews could not be exported. Your imported PowerPoint and script edits are safe. If PowerPoint is busy, try Refresh previews when it is available. '+(status.error||'');}catch{}finally{previewStatusBusy=false;}}
function studioRefresh(){
 studioUpdateMode();if(!project||stopped||$('project').hidden)return;
 if(studioProjectId!==project.id){studioProjectRendered();return;}
 const enabled=project.slides.filter(s=>s.enabled), withScripts=enabled.filter(s=>s.script?.trim()).length;
 const selected=enabled.filter(s=>studioSlideState(s)==='selected').length;
 studioText('studio-project-facts',project.source.original_name+' · '+enabled.length+' of '+project.slides.length+' included · '+(studioOutputMode()==='voice'?'Voice-only':'Avatar + narration'));

 if(studioStage==='prepare')studioPrepareRefresh();
 studioSyncFormat();
 studioText('prepare-setup-summary',project.source.original_name+' · '+(studioOutputMode()==='voice'?'Voice-only':'Avatar + narration'));

 $('saved').dataset.dirty=String(dirty);
 const a=typeof avatarViewProject!=='undefined'&&avatarViewProject===project.id?avatarState:null;
 const reviewed=typeof selectionProjectId!=='undefined'&&selectionProjectId===project.id?selectionReview:null;
 const jobs=reviewed?.current?.snapshot;studioText('studio-avatar-name',jobs?.avatar_preset?.avatar?'Selected avatar: '+jobs.avatar_preset.avatar.name:'Avatar not yet loaded');


 $('studio-production-empty').hidden=!!a?.authorized;
 studioText('studio-queue-status',studioOutputMode()==='voice'&&!a?.authorized?'Voice-only: no avatar jobs needed':!a?'Checking background jobs...':a.authorized?(a.exceptions?'Attention: '+a.exceptions+' need review. ':'')+a.ready+' / '+a.authorized+' avatars ready'+(a.paused?' · paused':a.provider_processing?' · '+a.provider_processing+' processing':''):'No avatar jobs yet');
 const assembly=typeof assemblyProject!=='undefined'&&assemblyProject===project.id?assemblyState:null;

 studioWorkflowPresentation(enabled,withScripts,selected,a,reviewed,assembly);
 if(studioStage==='narration'){studioSlides();studioAudioPresentation();$('review-selections').classList.toggle('secondary',!narration||selected!==enabled.length);const allReady=!!narration&&enabled.length>0&&enabled.every(s=>{const n=narration.slides.find(x=>x.number===s.number);return n?.takes?.length>=Number(project.preset?.narration?.takes||3)&&n.takes.every(t=>t.state==='ready');});$('generate').classList.toggle('secondary',allReady||!!narration&&selected===enabled.length);}
 if(studioStage==='production'){studioProductionPresentation(a);studioFilterJobs();}
 if(studioStage==='assemble'||studioStage==='avatars'){studioAssemblyPresentation();if(assemblyMode()==='avatar')studioPlacementPreview();}
 if(offlineQA){$('pause-avatars').disabled=true;for(const b of $('avatar-jobs').querySelectorAll('button')){b.disabled=true;b.title='Unavailable in isolated QA';}}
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
 if(studioStage!=='narration'||event.ctrlKey||event.metaKey||/INPUT|TEXTAREA|SELECT|BUTTON|AUDIO/.test(document.activeElement?.tagName||'')||document.activeElement?.isContentEditable)return;
 if(event.altKey&&/^[1-5]$/.test(event.key)){const b=$('takes').children[Number(event.key)-1]?.querySelector('.select-take');if(b&&!b.disabled){event.preventDefault();b.click();}return;}if(event.altKey)return;
 if(event.code==='Space'){const audio=[...$('takes').querySelectorAll('audio')].find(a=>!a.paused)||$('takes').querySelector('[data-selected="true"] audio')||$('takes').querySelector('audio');if(audio){event.preventDefault();if(audio.paused)audio.play().catch(()=>message('Audio playback is not available.',true));else audio.pause();}return;}
 if(event.key==='ArrowLeft'&&!$('previous').disabled){event.preventDefault();$('previous').click();}
 if(event.key==='ArrowRight'&&!$('next').disabled){event.preventDefault();$('next').click();}
});

// Readable, strictly derived UI status. Cached library progress is labeled as last checked.
function studioDuration(seconds){
 const n=Math.max(0,Math.round(Number(seconds)||0));
 return n>=3600?Math.floor(n/3600)+' h '+Math.floor(n%3600/60)+' min':n>=60?Math.floor(n/60)+' min '+n%60+' sec':n+' sec';
}
function studioImportReport(text,p,success=true){
 const numbers=[...text.matchAll(/^[ \t]*(?:#{1,6}[ \t]*)?Slide[ \t]+(\d+)[ \t]*:?[^\r\n]*\r?\n/gim)].map(m=>Number(m[1]));
 const known=new Set(p.slides.map(s=>s.number)),valid=[...new Set(numbers.filter(n=>known.has(n)))],bad=[...new Set(numbers.filter(n=>!known.has(n)))],dup=[...new Set(numbers.filter((n,i)=>numbers.indexOf(n)!==i))];
 const missing=p.slides.filter(s=>s.enabled&&!s.script?.trim()).map(s=>s.number);
 const target=$('script-import-report');target.hidden=false;target.dataset.error=String(!success);
 target.textContent=success?valid.length+' matched slide scripts imported · '+(p.slides.length-valid.length)+' slides not replaced · '+missing.length+' included missing scripts.':(bad.length?'Unmatched slide numbers: '+bad.join(', ')+'. ':'')+(dup.length?'Duplicate slide numbers: '+dup.join(', ')+'. ':'')+(!numbers.length?'No valid slide headings found. ':'')+'Import not applied; review the error and correct the file.';
}
$('prepare-next-missing').onclick=()=>{const missing=prepareScope().missing;if(missing.length)studioPrepareShow(missing.find(n=>n>prepareNumber)||missing[0],true);};

function studioNextUnreviewed(){
 if(!project||!narration)return false;
 const remaining=project.slides.filter(s=>s.enabled&&s.number!==reviewNumber&&studioSlideState(s)!=='selected');
 if(!remaining.length)return false;studioSelectReview((remaining.find(s=>s.number>reviewNumber)||remaining[0]).number);return true;
}
$('next-unreviewed').onclick=()=>{if(!studioNextUnreviewed())message('There are no other unreviewed slides.');};
const speeds=[.8,1,1.15,1.25,1.5];
let playbackSpeed=Number(studioRead('lectureforge-playback-speed'))||1;
if(!speeds.includes(playbackSpeed))playbackSpeed=1;
$('playback-speed').value=String(playbackSpeed);
$('playback-speed').onchange=()=>{playbackSpeed=Number($('playback-speed').value);if(!speeds.includes(playbackSpeed))playbackSpeed=1;studioStore('lectureforge-playback-speed',String(playbackSpeed));for(const a of $('takes').querySelectorAll('audio'))a.playbackRate=playbackSpeed;};
function studioBindAudio(audio,card,i){
 audio.playbackRate=playbackSpeed;audio.setAttribute('aria-label','Listen to take '+i);
 const playing=document.createElement('span');playing.className='take-playing';playing.hidden=true;playing.textContent='Playing';card.append(playing);
 const update=()=>{const active=!audio.paused&&!audio.ended;card.dataset.playing=String(active);playing.hidden=!active;};
 for(const event of ['play','pause','ended','emptied'])audio.addEventListener(event,update);
}
function studioAudioPresentation(){
 const other=project?.slides.filter(s=>s.enabled&&s.number!==reviewNumber&&studioSlideState(s)!=='selected')||[];$('next-unreviewed').disabled=!narration||!other.length;
}
let nextTask=null;
function studioSetStep(name,state,detail){
 const link=document.querySelector('[data-step="'+name+'"]');if(!link)return;link.dataset.state=state;
 const prefix={complete:'Complete',active:'In progress',blocked:'Waiting',attention:'Needs attention',checking:'Checking',ready:'Ready',idle:'Not started'}[state]||state;
 const label=(detail?prefix+' · '+detail:prefix);studioText('step-'+name,label);link.title=label;
}
function studioWorkflowPresentation(enabled,withScripts,selected,a,reviewed,assembly){
 const mode=studioOutputMode(),total=enabled.length,prepared=total>0&&withScripts===total,approved=!!narration&&total>0&&selected===total;
 const selectionReady=reviewed?.current?.snapshot?.can_authorize===true;
 const authorized=['authorized','consumed'].includes(reviewed?.authorization_status)||!!a?.authorized;
 const avatarsReady=!!a?.authorized&&a.ready===a.authorized&&!a.exceptions;
 const current=assembly?.current,finished=current?.stage==='Complete'&&assemblyReady?.ready&&assemblyReady.binding===current.binding&&(current.mode||'avatar')===mode&&!dirty;
 const draftScope=studioStage==='prepare'&&dirty?prepareScope():null;
 studioSetStep('prepare',draftScope?'active':prepared?'complete':total?'attention':'blocked',draftScope?(draftScope.included.length-draftScope.missing.length)+'/'+draftScope.included.length+' scripts (draft)':withScripts+'/'+total+' scripts');
 studioSetStep('narration',!narration?'checking':approved&&!dirty?'complete':!prepared?'blocked':selected?'active':'ready',narration?selected+'/'+total+' selected':'Checking saved audio');
 studioSetStep('avatars',reviewed?.review_stale||reviewed?.authorization_status==='stale'?'attention':authorized?'complete':!reviewed?'checking':selectionReady?'ready':approved?'attention':'blocked',authorized?'Plan authorized':selectionReady?(reviewed.current.snapshot.expected_new_provider_jobs+' new jobs'):'Review narration');
 studioSetStep('production',!a?'checking':a.exceptions?'attention':avatarsReady?'complete':a.authorized?'active':'blocked',a?.authorized?a.ready+'/'+a.authorized+' ready':a?'No jobs yet':'');
 studioSetStep('assemble',finished?'complete':current?.stage==='Exception'?'attention':current&&!['Complete','Exception'].includes(current.stage)?'active':assemblyReady?.ready&&!dirty?'ready':mode==='voice'&&!approved||mode==='avatar'&&!avatarsReady?'blocked':'checking',finished?'PowerPoint ready':current?.stage==='Exception'?'Assembly exception':assemblyReady?.ready&&!dirty?'Inputs verified':'');
 let stage,status,label;
 if(dirty){stage='save';status='Unsaved lecture changes';label='Save changes';}
 else if(!prepared){stage='prepare';status='Scripts or slide scope incomplete';label='Complete preparation';}
 else if(!narration){stage='narration';status='Checking narration';label='View narration';}
 else if(!approved){stage='narration';status=selected+'/'+total+' narration selections';label='Review next slide';}
 else if(mode==='avatar'&&(!authorized||reviewed?.authorization_status==='stale'||reviewed?.review_stale)){stage='avatars';status='Avatar plan needs review';label='Review avatar plan';}
 else if(mode==='avatar'&&!avatarsReady){stage='production';status=a?.exceptions?'Production needs attention':'Avatar production in progress';label=a?.exceptions?'Review exceptions':'View production';}
 else {stage='assemble';status=finished?'PowerPoint complete':current?.stage==='Exception'?'Assembly needs attention':'Review final PowerPoint';label=finished?'Open output stage':'Review assembly';}
 nextTask={stage,label};studioText('studio-next-label',status);studioText('studio-next-action',label);
 $('studio-next-task').hidden=stage===studioStage||stage==='save'&&studioStage==='prepare';
 if(!dirty&&narration&&a&&reviewed&&assembly){const steps=mode==='voice'?3:5,done=Number(prepared)+Number(approved)+Number(mode==='avatar'&&authorized)+Number(mode==='avatar'&&avatarsReady)+Number(finished);studioStore('lectureforge-library:'+project.id,JSON.stringify({mode,next:stage,status,progress:Math.round(done/steps*100)}));}
}
$('studio-next-action').onclick=()=>{if(!nextTask||!project)return;const {stage}=nextTask;if(stage==='save'){$('save').click();return;}studioNavigate(stage);if(stage==='prepare'&&prepareScope().missing.length)studioPrepareShow(prepareScope().missing[0],true);if(stage==='narration'&&studioSlideState(project.slides.find(s=>s.number===reviewNumber)||{})==='selected')studioNextUnreviewed();if(stage==='production'&&avatarState?.exceptions){$('studio-job-filter').value='exceptions';studioFilterJobs();}};

function studioCostText(snapshot){
 if(!snapshot)return '';
 const rows=snapshot.slides||[],known=rows.length&&rows.every(r=>avatarCostKnown(r.cost_estimate));
 if(!known)return 'Estimated total unavailable. Review the individual costs; unknown costs block authorization.';
 const min=rows.reduce((sum,r)=>sum+r.cost_estimate.minimum_usd,0),max=rows.reduce((sum,r)=>sum+r.cost_estimate.maximum_usd,0);
 return 'Estimated total: USD $'+min.toFixed(2)+(max!==min?' – $'+max.toFixed(2):'')+' · estimate only; billing category unverified.';
}
function studioAvatarPresentation(d){
 const already=['authorized','consumed'].includes(d.authorization_status);studioText('avatar-estimated-total',already?'Existing authorization: review historical job estimates in Production.':studioCostText(d.current?.snapshot));studioText('confirmation-estimated-total',already?'':studioCostText(d.review?.snapshot));
 const s=project?.engine_selection,engine=engineProject===project?.id?engineSettings?.settings:null;
 studioText('engine-summary',(s||engine)?'Intro: '+avatarEngineLabel({type:(s||engine).intro})+' · Body: '+avatarEngineLabel({type:(s||engine).body}):'Review engine choices in Advanced settings when needed.');
}
function studioDecorateJob(row,j){
 row.dataset.slide=String(j.slide);if(j.stage==='Exception')row.dataset.priority='attention';
}
function studioFinalizeJob(row,j){
 const buttons=[...row.querySelectorAll('button')].filter(b=>b.parentElement===row);
 if(buttons.length){
  const actions=document.createElement('div');actions.className='job-actions';for(const b of buttons)actions.append(b);row.append(actions);
 }
 if(j.stage==='Exception'){
  const guidance=document.createElement('p');guidance.className='job-guidance';
  guidance.textContent=j.exception_kind==='existing submission'||(j.submission_intent&&!j.recovery&&j.provider_status!=='failed')?'Recover the existing provider video before considering regeneration.':j.provider_status==='failed'?'A replacement requires new paid authorization.':j.output_path||j.row?.reusable_avatar?'Retry local validation first; this does not create a new avatar generation.':'Review the error and available recovery actions.';
  row.insertBefore(guidance,actionsOrDetails(row));
 }
}
function actionsOrDetails(row){return row.querySelector('.job-actions')||null;}
function studioProductionPresentation(a){
 const loading=!a;studioText('production-empty-title',loading?'Checking queue...':'No avatar jobs yet');studioText('production-empty-description',loading?'Loading saved production status.':'Review narration and authorize the avatar plan first.');$('production-empty-next').hidden=loading;
 $('avatar-dashboard').hidden=!a?.authorized;$('studio-production-empty').hidden=!!a?.authorized;
 if(!a?.authorized)return;
 const total=a.authorized,ready=a.ready,exceptions=a.exceptions;studioText('metric-total',String(total));studioText('metric-ready',String(ready));studioText('metric-exceptions',String(exceptions));studioText('metric-active',String(Math.max(0,total-ready-exceptions)));
 const pct=Math.min(100,Math.max(0,Math.round(ready/total*100))),bar=$('production-progress');
 bar.setAttribute('aria-valuenow',String(pct));bar.firstElementChild.style.width=pct+'%';
}
for(const b of document.querySelectorAll('[data-job-filter]'))b.onclick=()=>{$('studio-job-filter').value=b.dataset.jobFilter;studioFilterJobs();};

function studioMovePlacement(stage){
 const panel=$('assembly-placement-panel'),host=$('avatar-placement-host');
 if(stage==='avatars'){
  if(panel.parentElement!==host){host.append(panel);host.hidden=true;$('avatar-placement-toggle').setAttribute('aria-expanded','false');}
 }else{if(panel.parentElement!==$('assembly-placement-host'))$('assembly-placement-host').append(panel);host.hidden=true;$('avatar-placement-toggle').setAttribute('aria-expanded','false');}
}
$('avatar-placement-toggle').onclick=()=>action(async()=>{
 const host=$('avatar-placement-host'),open=host.hidden;host.hidden=!open;$('avatar-placement-toggle').setAttribute('aria-expanded',String(open));
 if(open){studioMovePlacement('avatars');host.hidden=false;$('avatar-placement-toggle').setAttribute('aria-expanded','true');await checkAssembly();studioPlacementPreview();$('assembly-placement-panel').scrollIntoView({block:'nearest'});}
});
function studioPlacementControls(){
 const select=$('placement-slide'),pending=placementSaving||!!placementGesture||!placementDraft?.slide||placementDraft.dirty;
 $('placement-previous').disabled=pending||select.selectedIndex<=0;$('placement-next').disabled=pending||select.selectedIndex>=select.options.length-1;
 $('placement-apply-all').disabled=placementSaving||!!placementGesture||!placementDraft?.slide||!project||dirty||assemblyMode()!=='avatar'||!placementValid(placementValues());
 if(!placementDraft?.slide)$('placement-batch-confirm').hidden=true;
}
for(const [id,delta] of [['placement-previous',-1],['placement-next',1]])$(id).onclick=()=>{const select=$('placement-slide');if(select.selectedIndex+delta<0||select.selectedIndex+delta>=select.options.length||$(id).disabled)return;select.selectedIndex+=delta;select.dispatchEvent(new Event('change',{bubbles:true}));$('placement-batch-confirm').hidden=true;studioPlacementControls();};
$('placement-slide').addEventListener('change',()=>{$('placement-batch-confirm').hidden=true;studioPlacementControls();});
$('placement-apply-all').onclick=()=>{
 if($('placement-apply-all').disabled)return;const count=project.slides.filter(s=>s.enabled).length;$('placement-preserve').checked=true;
 studioText('placement-batch-summary','Use the currently displayed position on '+count+' included slides. Excluded slides and media are untouched. Existing custom placements on other slides are kept unless you uncheck the option.');
 $('placement-batch-confirm').hidden=false;
};
$('placement-batch-cancel').onclick=()=>{$('placement-batch-confirm').hidden=true;};
$('placement-batch-apply').onclick=()=>runButton($('placement-batch-apply'),'Applying...',async()=>{
 if(!project||placementSaving||placementGesture||dirty||assemblyMode()!=='avatar'||!placementDraft?.slide)return;
 const id=project.id,slide=placementDraft.slide,values=placementValues();if(!placementValid(values))throw Error('Invalid placement. Keep the presenter inside the slide.');
 const [left,top,width]=values.map(v=>v/100),placement={left,top,width,height:width*placementFactor()};
 placementSaving=true;placementStatus('Applying placement...');
 try{const result=await request('/api/assembly-placement?id='+id,{slide,placement,version:placementDraft.version,apply_all:true,preserve_custom:$('placement-preserve').checked});
  if(project?.id!==id)return;placementDraft.dirty=false;await checkAssembly();placementForm(true);$('placement-batch-confirm').hidden=true;
  const text='Placement applied to '+result.applied+' included slides'+(result.preserved?' · '+result.preserved+' custom placements kept':'')+'. Media unchanged.';placementStatus(text);message(text);
 }catch(e){if(project?.id===id)placementStatus('Batch placement not saved. Reload readiness and try again.');throw e;}
 finally{placementSaving=false;if(project?.id===id)placementStatus($('placement-status').textContent);}
});
let assemblyUIKey='';
function studioAssemblyPresentation(){
 if(!project)return;
 studioPlacementControls();
 const result=$('assembly-result');result.hidden=!($('assembly-progress').textContent||$('recording-path').textContent||!$('retry-assembly').hidden);
 const d=assemblyProject===project.id&&assemblyReady?.mode===assemblyMode()?assemblyReady:null,list=$('assembly-checklist');
 const key=JSON.stringify([project.id,d?.ready,d?.errors,d?.binding,dirty,placementDraft?.id===project.id&&placementDraft.dirty,assemblyState?.current?.stage]);
 if(key===assemblyUIKey)return;assemblyUIKey=key;list.replaceChildren();
 $('assembly-gate').classList.toggle('checklist-details',!!d&&!d.ready&&d.errors?.length>0);
 function row(label,state,actionLabel,handler){const item=document.createElement('div');item.className='readiness-row';item.dataset.state=state;const text=document.createElement('span');text.textContent=label;item.append(text);if(handler){const b=document.createElement('button');b.type='button';b.className='secondary';b.textContent=actionLabel;b.onclick=handler;item.append(b);}list.append(item);}
 if(!d){row('Checking saved media and source...','checking');studioText('assembly-duration','');return;}
 if(dirty)row('Save lecture changes before assembly.','attention','Save changes',()=>$('save').click());
 if(placementDraft?.id===project.id&&placementDraft.dirty&&assemblyMode()==='avatar')row('Save or discard pending placement.','attention','Review placement',()=>$('assembly-placement-panel').scrollIntoView({block:'start'}));
 if(d.ready)row('All included slides passed saved-input verification.','complete');
 else for(const error of d.errors||[]){
  const match=String(error).match(/Slide\s+(\d+)/i),n=match?Number(match[1]):null;
  const stage=/source|no enabled|script/i.test(error)?'prepare':/select a take|narration|audio/i.test(error)&&!/avatar|batch|authorization/i.test(error)?'narration':/batch|authoriz/i.test(error)?'avatars':'production';
  row(error,'attention',studioStageNames[stage],()=>{studioNavigate(stage);if(n&&stage==='prepare')studioPrepareShow(n,true);if(n&&stage==='narration')studioSelectReview(n);if(stage==='production'){$('studio-job-filter').value='exceptions';studioFilterJobs();}});
 }
 const rows=d.snapshot?.slides||[],values=rows.map(r=>Number(r.duration_seconds??r.narration?.duration_seconds));
 studioText('assembly-duration',rows.length&&values.every(v=>Number.isFinite(v)&&v>0)?(d.ready?'Verified media duration: ':'Verified media so far: ')+studioDuration(values.reduce((s,v)=>s+v,0))+' · '+rows.length+' included slides':'');
}

setInterval(studioRefresh,800);setInterval(studioPreviewStatus,3000);
studioRefresh();
