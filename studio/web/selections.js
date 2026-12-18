'use strict';
function avatarEngineLabel(engine){return ({avatar_iv:'Avatar IV',avatar_iii:'Avatar III',avatar_v:'Avatar V','heygen-avatar-6-turbo':'Avatar VI Turbo','heygen-avatar-6':'Avatar VI Pro'})[engine?.type]||'Unknown';}
function avatarCostKnown(c){return !!c&&Number.isFinite(c.minimum_usd)&&Number.isFinite(c.maximum_usd)&&c.minimum_usd>=0&&c.maximum_usd>=c.minimum_usd;}
function avatarExpectedCost(r){
 const c=r.cost_estimate;
 if(!avatarCostKnown(c))return 'Cost Unknown - generation blocked';
 if(r.reusable_avatar&&c.minimum_usd===0&&c.maximum_usd===0)return 'Expected generation cost: USD $0.0000 - verified reusable asset';
 return `Expected generation cost: USD $${c.minimum_usd.toFixed(4)} to $${c.maximum_usd.toFixed(4)} (billing category unverified)`;
}
function avatarCostLabel(r){return `${avatarEngineLabel(r.engine)} | ${avatarExpectedCost(r)}`;}
function renderCalibrationControls(box,records,onApproved,{allowPilot=false}={}){
 const key=JSON.stringify(records||[]);
 if(box.dataset.renderKey===key)return;
 box.dataset.renderKey=key;box.replaceChildren();
 for(const c of records||[]){
  const row=document.createElement('div');row.className='calibration-row';
  const info=document.createElement('div');info.className='framing-info';
  const title=document.createElement('strong');title.textContent=avatarEngineLabel({type:c.engine});info.append(title);
  const status=document.createElement('span');status.className='framing-status';
  const ready=['calibrated','legacy calibrated'].includes(c.status),pending=c.status==='preview ready';
  status.dataset.state=ready?'ready':pending?'review':'pilot';status.textContent=ready?'Ready to use':pending?'Review needed':'Pilot needed';info.append(status);
  if(c.slide_count){const count=document.createElement('small');count.textContent=c.slide_count+' included slide'+(c.slide_count===1?'':'s');info.append(count);}
  row.append(info);
  if(c.sha256){
   const play=document.createElement('button');play.type='button';play.className=pending?'':'secondary';play.textContent=pending?'Review preview':'View saved preview';row.append(play);
   const viewer=document.createElement('div');viewer.className='framing-viewer';viewer.hidden=true;row.append(viewer);
   play.onclick=()=>{if(!viewer.hidden){viewer.hidden=true;play.textContent=pending?'Review preview':'View saved preview';viewer.querySelector('video')?.pause();return;}viewer.hidden=false;play.textContent='Hide preview';
    if(viewer.querySelector('video'))return;
    const v=document.createElement('video');v.controls=true;v.preload='metadata';v.src='/api/avatar-calibration-preview?'+new URLSearchParams({look:c.look,engine:c.engine,sha:c.sha256});viewer.append(v);
    if(pending){const help=document.createElement('p');help.textContent='Check that the head and shoulders are visible and lip-sync looks natural. Approval is saved for this avatar and engine; it does not send a new paid job.';viewer.append(help);const accept=document.createElement('button');accept.type='button';accept.textContent='Approve framing';accept.onclick=()=>action(async()=>{accept.disabled=true;try{await request('/api/avatar-calibration-approve',{look:c.look,engine:c.engine,sha256:c.sha256,confirm:true});message('Framing approved. This avatar and engine are ready for batching.');await onApproved();}finally{accept.disabled=false;}});viewer.append(accept);}
   };
  }else if(!ready&&allowPilot){const pilot=document.createElement('button');pilot.type='button';pilot.className='secondary';pilot.textContent='Choose pilot slide';pilot.onclick=()=>studioNavigate('prepare');row.append(pilot);}
  box.append(row);
 }
}
function renderAvatarFraming(d){
 const panel=$('avatar-framing'),rows=$('framing-rows');if(!panel||!rows)return;
 const plan=d.calibration,records=plan?.display||[];
 panel.hidden=!plan?.enabled||!records.length||d.current?.snapshot?.avatar_missing;
 if(panel.hidden)return;
 const pending=records.some(c=>c.status==='preview ready'),pilot=records.some(c=>c.status==='calibration required');
 $('framing-guide').textContent=[pending?'Review the existing preview and approve framing before generating a batch.':null,pilot?'For a new avatar or engine, enable just one pilot slide in Prepare, then review paid avatar generation. Return here after Production finishes.':null,!pending&&!pilot?'Framing is ready for the engines used in this lecture.':null].filter(Boolean).join(' ');
 renderCalibrationControls(rows,records,async()=>{await loadSelectionReview();if($('engine-picker').open)await loadEngineSettings();if(typeof loadAvatarStatus==='function')await loadAvatarStatus();},{allowPilot:true});
}
let selectionReview=null,selectionProjectId=null,selectionBusy=false,selectionPolling=false;
async function loadSelectionReview(restore=false){
 if(!project||stopped)return;
 const id=project.id,d=await request('/api/selections?id='+id);
 if(project?.id!==id)return;
 selectionReview=d;selectionProjectId=id;
 if(restore){
  $('selection-summary').hidden=false;
  if(typeof studioRestoreReview==='function')studioRestoreReview();else {$('review-panel').hidden=!!d.saved&&d.saved.phase!=='narration';if(d.saved?.phase==='narration'&&d.saved.slide){reviewNumber=d.saved.slide;$('review-panel').hidden=false;renderReview();}}
 }
 renderSelectionReview();
}
function renderSelectionReview(){
 const d=selectionReview;if(!d||!project||selectionProjectId!==project.id)return;
 const s=d.current.snapshot,already=['authorized','consumed'].includes(d.authorization_status);
 $('selection-summary').hidden=false;
 renderAvatarFraming(d);
 const selected=s.slides.filter(r=>r.status==='narration selected').length;
 $('avatar-readiness').textContent=selected+' / '+s.slides.length+' required narration takes selected and valid';
 const avatar=s.avatar_preset?.avatar;
 if($('engine-picker')?.open&&engineProject!==project.id)action(loadEngineSettings);
 if(avatarPickerProject!==project.id){$('avatar-look-list').replaceChildren();$('avatar-look-status').textContent='Open or refresh to view your HeyGen avatar looks.';if($('avatar-picker').open)loadAvatarPicker();}
 $('avatar-configuration').textContent=avatar?'Avatar: '+avatar.name+' ('+avatar.id+') | Background RGB: '+avatar.background_rgb.join(', ')+' | Crop: '+avatar.crop.width+' x '+avatar.crop.height+' at '+avatar.crop.x+', '+avatar.crop.y+' | Selected narration is the final audio.':'Avatar configuration unavailable; review the project preset.';
 $('review-production').disabled=selectionBusy;
 $('authorization-status').textContent=d.authorization_status==='authorized'?'Avatar generation authorized — waiting for production worker':d.authorization_status==='stale'?'Avatar authorization stale — review and authorize again':d.authorization_status==='consumed'?'Avatar authorization already consumed — resubmission blocked':s.can_authorize?'NARRATION SELECTED — avatar generation not authorized':'Narration selections incomplete — avatar generation not authorized';
 $('summary-warning').textContent=d.review_stale?'The saved summary is stale. Refresh the plan to review current inputs.':!s.can_authorize?'Resolve every missing, stale, or invalid selection before authorization.':'';
 const focused=typeof document.activeElement!=='undefined'&&$('selection-rows').contains?.(document.activeElement);const rowsKey=JSON.stringify([project.id,s.slides,already]);
 if(!focused&&$('selection-rows').dataset.renderKey!==rowsKey){$('selection-rows').dataset.renderKey=rowsKey;$('selection-rows').replaceChildren();
 for(const r of s.slides){
  const tr=document.createElement('tr');
  const cells=[`Slide ${r.number} — ${r.title}`,r.selected_take?`Take ${r.selected_take}`:'Missing',r.narration?`${r.narration.duration_seconds.toFixed(3)} s`:'—',r.preparation?.post_speech_silence_seconds?`${r.preparation.post_speech_silence_seconds.toFixed(3)} s prepared pause`:'None',r.status+' | '+(already?avatarEngineLabel(r.engine):avatarCostLabel(r)),already?'Existing authorization · see Production':r.reusable_avatar?'Reusable approved asset · 0 new jobs':r.narration?'1 new job':'Blocked'];
  for(const text of cells){const td=document.createElement('td');td.textContent=text;tr.append(td);}
  const td=document.createElement('td'),change=document.createElement('button');change.className='secondary';change.textContent='Change take';change.setAttribute('aria-label',`Change Slide ${r.number} narration`);change.onclick=()=>action(async()=>{
   await save();await request('/api/selection-change?id='+project.id,{slide:r.number});await loadNarration();reviewNumber=r.number;$('selection-summary').hidden=false;$('review-panel').hidden=false;renderReview();if(typeof studioNavigate==='function')studioNavigate('narration');$('review-panel').scrollIntoView({block:'start'});
  });td.append(change);tr.append(td);$('selection-rows').append(tr);
 }}
 $('selection-cost').textContent=already?`${s.slides.length} enabled slides · Existing authorization · No new batch can be submitted from this plan. View Production for actual job status.`:`${s.slides.length} enabled slides · ${s.expected_new_provider_jobs} NEW HeyGen jobs expected · ${s.reusable_avatars} reusable approved avatars`;
 $('selection-excluded').textContent='Excluded slides: '+(s.excluded_slides.join(', ')||'none');
 if(d.calibration?.blocked&&!already)$('summary-warning').textContent='Resolve the framing step above before generating multiple slides with an unapproved engine.';
 $('authorize-preview').disabled=offlineQA||selectionBusy||!s.can_authorize||d.review_stale||already||!!d.calibration?.blocked;
 $('authorization-confirmation').hidden=already||d.saved?.phase!=='confirmation';
 const reviewed=d.review?.snapshot;
 if(reviewed){
  $('confirmation-cost').textContent=`${reviewed.slides.length} slides · ${reviewed.expected_new_provider_jobs} NEW HeyGen jobs · ${reviewed.reusable_avatars} reusable approved avatars`;
  $('confirmation-mapping').replaceChildren();for(const r of reviewed.slides){const li=document.createElement('li');li.textContent=`Slide ${r.number} → Take ${r.selected_take} | ${avatarCostLabel(r)}${r.preparation?.post_speech_silence_seconds?` · ${r.preparation.post_speech_silence_seconds.toFixed(3)} s prepared pause`:''}`;$('confirmation-mapping').append(li);}
  $('confirmation-excluded').textContent='Excluded slides: '+(reviewed.excluded_slides.join(', ')||'none');
 }
 $('confirm-avatars').disabled=offlineQA||selectionBusy||d.review_stale||!s.can_authorize||already||!reviewed||!!d.calibration?.blocked;if(typeof studioAvatarPresentation==='function')studioAvatarPresentation(d);
}
async function reviewSelections(){
 await save();if(typeof studioOutputMode==='function'&&studioOutputMode()==='voice'){studioNavigate('assemble');return;}await loadSelectionReview();
 await request('/api/selection-review?id='+project.id,{expected:selectionReview.current.binding_sha256,phase:'review'});
 await loadSelectionReview();$('review-panel').hidden=true;$('selection-summary').hidden=false;if(typeof studioNavigate==='function')studioNavigate('avatars');else $('selection-summary').scrollIntoView({block:'start'});
}
for(const id of ['review-selections','review-production'])$(id).onclick=()=>typeof runButton==='function'?runButton($(id),'Checking selections...',reviewSelections):action(reviewSelections);
$('authorize-preview').onclick=()=>action(async()=>{
 if(selectionBusy)return;selectionBusy=true;renderSelectionReview();
 try{await save();await loadSelectionReview();await request('/api/selection-review?id='+project.id,{expected:selectionReview.current.binding_sha256,phase:'confirmation'});await loadSelectionReview();$('authorization-confirmation').scrollIntoView({block:'start'});}finally{selectionBusy=false;renderSelectionReview();}
});
$('confirm-avatars').onclick=()=>action(async()=>{
 if(selectionBusy)return;selectionBusy=true;renderSelectionReview();
 const id=project.id,reviewId=selectionReview.review.id;
 try{await request('/api/avatar-authorize?id='+id,{confirm:true,review_id:reviewId,expected:reviewId});await loadSelectionReview();if(typeof loadAvatarStatus==='function')await loadAvatarStatus();if(typeof studioNavigate==='function')studioNavigate('production');message('Avatar generation authorized — waiting for production worker. Background production will now begin.');}finally{selectionBusy=false;renderSelectionReview();}
});
$('cancel-confirmation').onclick=()=>action(reviewSelections);
setInterval(async()=>{
 if(!project||stopped||$('selection-summary').hidden||selectionPolling||selectionBusy)return;
 selectionPolling=true;try{await loadSelectionReview();}catch(e){$('summary-warning').textContent=e.message;$('authorize-preview').disabled=true;$('confirm-avatars').disabled=true;}finally{selectionPolling=false;}
},5000);

let avatarPickerProject=null,avatarPickerBusy=false,avatarPickerData=null,avatarPreferenceBusy=false;
const avatarLiveNames=new Map();
function avatarDisplayName(avatar){return avatarLiveNames.get(avatar?.id)||avatar?.name||'Unknown avatar';}
function avatarCatalogLabel(look){return look.group_name&&look.group_name.toLowerCase()!==look.name.toLowerCase()?`${look.group_name} · ${look.name}`:look.name;}
async function saveAvatarPreference(update){
 if(avatarPreferenceBusy||!avatarPickerData||avatarPickerProject!==project?.id)return;
 const data=avatarPickerData,id=avatarPickerProject;avatarPreferenceBusy=true;renderAvatarPicker(data);
 try{
  const preferences=await request('/api/avatar-preferences',update);
  if(project?.id===id&&avatarPickerData===data){data.preferences=preferences;}
 }finally{avatarPreferenceBusy=false;if(avatarPickerData&&avatarPickerProject===project?.id)renderAvatarPicker(avatarPickerData);}
}
function renderAvatarPicker(data){
 avatarPickerData=data;
 const box=$('avatar-look-list');box.replaceChildren();
 const prefs=data.preferences||{favorites:[],filter:'all'};
 const favorites=new Set((prefs.favorites||[]).map(id=>String(id).toLowerCase()));
 const chosen=look=>favorites.has(String(look.id).toLowerCase());
 const filtered=prefs.filter==='favorites';
 const visible=data.looks.filter(look=>!filtered||chosen(look)||look.id===data.selected_id);
 const filter=$('avatar-view-filter');
 filter.value=filtered?'favorites':'all';filter.disabled=avatarPreferenceBusy;
 $('refresh-avatar-looks').disabled=avatarPreferenceBusy;
 $('avatar-favorite-summary').textContent=visible.length+' of '+data.looks.length+' avatars shown'+(filtered?' (current selection stays visible).':'. Star a look to add it to Favorites.');
 avatarLiveNames.clear();for(const look of data.looks)avatarLiveNames.set(look.id,avatarCatalogLabel(look));
 const current=data.looks.find(look=>look.id===data.selected_id);
 $('avatar-look-status').textContent=(data.locked?'This recording is protected. Choose another avatar to create a new version with the same slides and verified narration. No generation is started.':'Choose one look for all slides in this lecture. No credits are used by choosing.')+(current&&avatarCatalogLabel(current)!==data.selected_name?' Current HeyGen label: '+avatarCatalogLabel(current)+' (saved production label: '+data.selected_name+').':'')+(data.group_names_synced===false?' Avatar group names could not be refreshed; showing look names.':'');
 if(typeof studioText==='function'&&current)studioText('studio-avatar-name','Selected avatar: '+avatarCatalogLabel(current));
 for(const look of visible){
  const b=document.createElement('button');b.type='button';b.className='secondary avatar-look-card';b.setAttribute('aria-pressed',String(look.id===data.selected_id));
  b.disabled=!look.selectable||look.id===data.selected_id;
  if(look.preview){const image=document.createElement('img');image.src=look.preview;image.alt='';image.referrerPolicy='no-referrer';image.loading='lazy';image.onerror=()=>image.remove();b.append(image);}
  const name=document.createElement('strong');name.textContent=avatarCatalogLabel(look);b.append(name);
  const desc=document.createElement('span');desc.textContent=look.id===data.selected_id?'Selected':!look.selectable?'Not compatible with current engine policy':(data.locked?'Create new version · ':'')+(look.type==='digital_twin'?'Digital twin':look.type==='photo_avatar'?'Photo avatar':look.type);b.append(desc);if(look.calibration?.length){const status=document.createElement('span');const ready=look.calibration.filter(c=>['calibrated','legacy calibrated'].includes(c.status)).length;const pending=look.calibration.filter(c=>c.status==='preview ready').length;status.textContent=pending?'Saved preview to review':ready?'Has approved framing':'New framing required';b.append(status);}
  b.onclick=()=>action(async()=>{
   if(avatarPickerBusy||project?.id!==avatarPickerProject)return;
   const cropNote=look.calibration?.length?'Check Avatar framing for this lecture before batching.':look.id==='3425dc336b42484f86f2cd3ff404a14c'?'The crop is calibrated for this digital twin. All five engines passed technical tests.':look.id==='f04bc24f9fd7480885c266c4f1d71f98'?'The original SKM-BLUE-7 crop is calibrated.':look.id==='bc8b2a066d92486389f54c87560104e8'?'A centered crop is verified for VI Turbo. Check framing for other engines.':'This look uses the original crop; check a first-slide render before batching.'; if(!confirm(data.locked?'Create a separate avatar version using '+avatarCatalogLabel(look)+'? Your existing lecture, paid videos, and approved narration will be preserved. The new version will contain verified narration and require a new cost review before generation. '+cropNote:'Use '+avatarCatalogLabel(look)+' for this lecture? Existing narration is preserved. '+cropNote))return;
   avatarPickerBusy=true;
   try{const id=project.id;await save();if(project?.id!==id)return;b.disabled=true;const p=await request((data.locked?'/api/avatar-version':'/api/avatar-choice')+'?id='+id,{version:project.version,look_id:look.id,confirm:true});if(project?.id!==id)return;if(data.locked){await refresh();await openProject(p.id);if(typeof studioNavigate==='function')studioNavigate('avatars');message('New avatar version created. Original lecture preserved; review included slides and paid generation plan before authorizing.'+(p.avatar_version_folder_warning?' '+p.avatar_version_folder_warning:''));}else{renderProject(p);message('Avatar selected. Review the production summary before authorizing generation.');}await loadAvatarPicker();if($('engine-picker').open)await loadEngineSettings();}
   finally{avatarPickerBusy=false;if(b.isConnected)b.disabled=!look.selectable||look.id===data.selected_id;}
  });
  const tile=document.createElement('div');tile.className='avatar-look-tile';tile.setAttribute('data-preview',String(!!look.preview));tile.setAttribute('data-look-id',look.id);tile.append(b);
  const star=document.createElement('button');star.type='button';star.className='avatar-favorite';star.textContent=chosen(look)?'\u2605':'\u2606';star.disabled=avatarPreferenceBusy;
  const label=(chosen(look)?'Remove from favorites: ':'Add to favorites: ')+avatarCatalogLabel(look);
  star.title=label;star.setAttribute('aria-label',label);star.setAttribute('aria-pressed',String(chosen(look)));
  star.onclick=()=>action(()=>saveAvatarPreference({operation:'favorite',look_id:look.id,favorite:!chosen(look)}));
  tile.append(star);box.append(tile);
 }
 if(!data.looks.length)box.textContent='No private avatar looks were returned by HeyGen.';
 else if(!visible.length)box.textContent='No favorites yet. Choose All avatars and star the looks you want to keep.';
 const previewLooks=visible.filter(l=>l.calibration?.some(c=>c.sha256));
 let previews=$('avatar-calibration-library');
 if(previewLooks.length&&!previews){previews=document.createElement('details');previews.id='avatar-calibration-library';box.after(previews);}
 if(previews){previews.hidden=!previewLooks.length;previews.replaceChildren();if(previewLooks.length){const heading=document.createElement('summary');heading.textContent=filtered?'Saved previews for visible avatars':'Saved previews for all avatars';previews.append(heading);}
  for(const look of previewLooks){const details=document.createElement('details'),label=document.createElement('summary'),body=document.createElement('div');label.textContent=avatarCatalogLabel(look);details.append(label,body);renderCalibrationControls(body,look.calibration.filter(c=>c.sha256),async()=>{await loadAvatarPicker();if($('engine-picker').open)await loadEngineSettings();await loadSelectionReview();});previews.append(details);}
 }
}
async function loadAvatarPicker(){
 if(!project)return;
 if(offlineQA){$('avatar-look-status').textContent='Avatar provider access is disabled in QA. Existing saved avatar settings are unchanged.';return;}
 const id=project.id;avatarPickerProject=id;
 avatarPickerData=null;$('avatar-view-filter').disabled=true;$('avatar-favorite-summary').textContent='';
 $('avatar-look-status').textContent='Loading private HeyGen looks...';
 try{const d=await request('/api/avatar-looks?id='+id,{});if(project?.id!==id)return;renderAvatarPicker(d);}
 catch(e){if(project?.id===id){$('avatar-look-status').textContent=e.message;$('avatar-look-list').replaceChildren();}}
}
$('avatar-view-filter').onchange=()=>action(()=>saveAvatarPreference({operation:'filter',filter:$('avatar-view-filter').value}));
$('refresh-avatar-looks').onclick=()=>action(loadAvatarPicker);
$('avatar-picker').ontoggle=()=>{if($('avatar-picker').open)action(loadAvatarPicker);};
let engineProject=null, engineSettings=null,engineLoading=null,engineComparisonBusy=false;
async function loadEngineSettings(){
 if(!project||engineLoading===project.id)return;
 const id=project.id;engineLoading=id;let d;
 try{d=await request('/api/engine-settings?id='+id,{});}finally{if(engineLoading===id)engineLoading=null;}
 if(project?.id!==id)return;
 engineProject=id;engineSettings=d;
 const fill=(sel,value,inherit=false)=>{
  sel.replaceChildren();
  if(inherit)sel.add(new Option('Use lecture default',''));
  for(const type of d.available)sel.add(new Option(avatarEngineLabel({type}),type));
  sel.value=value||'';sel.disabled=d.locked;
 };
 fill($('engine-intro'),d.settings.intro);fill($('engine-body'),d.settings.body);
 const list=$('engine-overrides');list.replaceChildren();
 for(const slide of d.slides){const label=document.createElement('label');label.style.display='block';label.textContent='Slide '+slide.number+': '+slide.title+' ';const sel=document.createElement('select');sel.dataset.slide=slide.number;fill(sel,(d.settings.overrides||[]).find(o=>o.number===slide.number)?.engine,true);label.append(sel);list.append(label);}
 $('engine-save').disabled=d.locked;
 const comparison=$('engine-comparison-select'),previous=comparison.value;
 comparison.replaceChildren();for(const type of d.comparison_engines||[])comparison.add(new Option(avatarEngineLabel({type}),type));
 if((d.comparison_engines||[]).includes(previous))comparison.value=previous;
 else if((d.comparison_engines||[]).includes('avatar_iv'))comparison.value='avatar_iv';
 $('engine-comparison').hidden=!d.locked||!(d.comparison_engines||[]).length;
 $('engine-comparison-create').disabled=engineComparisonBusy;
 $('engine-status').textContent=d.locked?'This recording is protected. Use Compare another engine to create a separate version with the same avatar.':(d.catalog_status==='current'?'HeyGen-compatible engines: ':'Previously verified engines: ')+d.available.map(type=>avatarEngineLabel({type})).join(', ')+'. Costs update after saving.'+(d.catalog_status==='unavailable'?' Live compatibility check unavailable; try Refresh engine choices.':'')+(d.calibration?.length?' Review Avatar framing below before batching.':d.turbo_crop_calibrated?' Centered crop tested for VI Turbo; check other engines on one slide.':d.crop_calibrated===false?' This avatar has not been crop-calibrated; check a one-slide render before batching.':'');
}
$('engine-picker').ontoggle=()=>{if($('engine-picker').open)action(loadEngineSettings);};
$('engine-refresh').onclick=()=>action(loadEngineSettings);
$('engine-save').onclick=()=>action(async()=>{
 if(!project||engineProject!==project.id||!engineSettings)return;
 const id=project.id,settings={intro:$('engine-intro').value,body:$('engine-body').value,overrides:[...$('engine-overrides').querySelectorAll('select')].filter(s=>s.value).map(s=>({number:Number(s.dataset.slide),engine:s.value}))};
 await save();const p=await request('/api/engine-choice?id='+id,{version:project.version,settings});
 if(project?.id!==id)return;renderProject(p);await loadEngineSettings();await loadSelectionReview();message('Engine choices saved. Review the updated costs before authorizing.');
});

$('engine-comparison-create').onclick=()=>action(async()=>{
 if(engineComparisonBusy||!project||engineProject!==project.id||!engineSettings?.locked)return;
 const engine=$('engine-comparison-select').value,id=project.id;
 if(!(engineSettings.comparison_engines||[]).includes(engine))throw Error('Choose a verified comparison engine.');
 if(!confirm('Create a separate '+avatarEngineLabel({type:engine})+' comparison? The original recording and paid assets are preserved. No new generation is started.'))return;
 engineComparisonBusy=true;$('engine-comparison-create').disabled=true;
 try{
  await save();if(project?.id!==id)return;
  const p=await request('/api/engine-version?id='+id,{version:project.version,engine,confirm:true});
  if(project?.id!==id)return;
  await refresh();await openProject(p.id);if(typeof studioNavigate==='function')studioNavigate('avatars');
  $('engine-picker').open=true;await loadEngineSettings();await loadSelectionReview();
  message('Engine comparison created. Original lecture preserved; review the generation plan before authorizing.'+(p.avatar_version_folder_warning?' '+p.avatar_version_folder_warning:''));
 }finally{engineComparisonBusy=false;$('engine-comparison-create').disabled=false;}
});