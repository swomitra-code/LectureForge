'use strict';
// Only controlled categories and limited counts are exported; never raw provider errors, paths,
// scripts, project names, avatar IDs, voice IDs, session tokens, or credentials.
let facultyProfile=null,facultyLastIssue=null;
function facultyIssue(raw){
 const t=String(raw||'').toLowerCase();
 if(/uncertain|no automatic retry|reconcil|already consumed|duplicate/.test(t))return {code:'MEDIA_STATUS_UNCERTAIN',action:'Do not resubmit automatically. Open Production or Narration and recover or review the existing request first.'};
 if(/\b401\b|unauthori[sz]ed|invalid.*key|api.key.*not set|api.key.*unavailable|not connected/.test(t))return {code:'PROVIDER_CREDENTIALS',action:'Save your work, Stop Studio, then open LectureForge Faculty and check the active instructor’s API key. Test connections before retrying.'};
 if(/\b402\b|credit|quota|insufficient.balance|payment/.test(t))return {code:'PROVIDER_BALANCE',action:'Check the provider’s API balance or credit limit. Do not start another paid request until the original status is clear.'};
 if(/\b403\b|permission|scope|forbidden|voice.*not found|avatar.*not found/.test(t))return {code:'RESOURCE_PERMISSION',action:'Check the key permissions and that the voice ID or avatar is available in this instructor’s account.'};
 if(/\b429\b|rate.limit|too many/.test(t))return {code:'RATE_LIMIT',action:'Wait for the provider limit to reset and check the existing task. Retry only a confirmed failure.'};
 if(/timeout|timed out|network|failed to fetch|\b50[0234]\b|temporarily unavailable/.test(t))return {code:'CONNECTION',action:'Check internet and provider status, then refresh the current job. Do not retry an uncertain paid request.'};
 if(/powerpoint|ffmpeg|ffprobe|codec|decode|embedding|native.slide/.test(t))return {code:'LOCAL_MEDIA',action:'Confirm desktop PowerPoint opens, FFmpeg is installed, and the source file is readable. Preserve the original and export a support report if the issue persists.'};
 if(/source|path|folder|disk|space|file.*not found|read.only|access denied/.test(t))return {code:'LOCAL_FILE',action:'Check the source or output folder is available, writable, and has enough free space. Do not modify the original PowerPoint.'};
 if(/stale|changed in another|version|unsaved|selection/.test(t))return {code:'PROJECT_STATE',action:'Save changes, refresh the current stage, and check selections before retrying.'};
 return {code:'REVIEW_REQUIRED',action:'Review the error in the current stage. Save your work and export the privacy-safe support report if you need assistance.'};
}
function studioSetProfile(data){
 facultyProfile=data||null;
 $('faculty-bar').hidden=!facultyProfile;
 if(!data)return; if(data.practice) $('studio-mode-banner').textContent='FACULTY PRACTICE: no paid generation or final assembly.';
 $('faculty-active').textContent=data.name+' · '+(data.practice?'Practice (no paid generation)':data.has_heygen?'ElevenLabs + HeyGen':'Voice-only connection');
 $('faculty-switch-note').textContent=(data.release_version?'Version '+data.release_version+' | ':'')+'To switch instructors, save and Stop Studio, then open LectureForge Faculty.';
 const opt=$('new-output-mode').querySelector('option[value="avatar"]');opt.disabled=!data.practice&&!data.has_heygen;
 if($('new-form').hidden)$('new-output-mode').value=opt.disabled?'voice':data.mode;
}
function facultyRecordError(raw){
 if(!facultyProfile)return;
 facultyLastIssue=facultyIssue(raw);
 $('faculty-help').textContent='Help with error';
 $('faculty-error-hint').hidden=false;$('faculty-error-hint').textContent=facultyLastIssue.action;
}
function facultySupportIssue(){
 if(facultyLastIssue)return facultyLastIssue;
 if(typeof narration!=='undefined'&&narration?.slides?.some(s=>s.takes?.some(t=>['uncertain','failed'].includes(t.state))))return facultyIssue('Narration request status uncertain or failed');
 if(typeof avatarState!=='undefined'&&avatarState?.exceptions)return facultyIssue('Avatar job exception: review required');
 if(typeof assemblyState!=='undefined'&&assemblyState?.current?.stage==='Exception')return facultyIssue('PowerPoint assembly exception');
 return {code:'NO_ACTIVE_ERROR_RECORDED',action:'No active error recorded. Use the report to request help if a problem persists.'};
}
async function facultySupportReport(){
 let health={};try{health=await request('/api/health');}catch{}
 const issue=facultySupportIssue();
 const counts={slides:project?.slides?.length||0,included:project?.slides?.filter(s=>s.enabled).length||0,selected:typeof narration!=='undefined'?(narration?.slides||[]).filter(s=>s.enabled&&s.selected_take).length:0,avatar_ready:typeof avatarState!=='undefined'?Number(avatarState?.ready)||0:0,avatar_exceptions:typeof avatarState!=='undefined'?Number(avatarState?.exceptions)||0:0};
 return {format:'lectureforge-support-1',release_version:facultyProfile?.release_version||'development',created_utc:new Date().toISOString(),backend_revision:typeof health.backend_revision==='string'?health.backend_revision:'unavailable',worker:health.worker==='working'?'working':health.worker==='idle'?'idle':'unavailable',practice:!!facultyProfile?.practice,eleven_configured:!!facultyProfile?.has_eleven,heygen_configured:!!facultyProfile?.has_heygen,stage:project&&typeof studioStage==='string'&&['prepare','narration','avatars','production','assemble'].includes(studioStage)?studioStage:'library',counts,issue_code:issue.code,recommended_action:issue.action};
}
let facultyReportText='';
$('faculty-help').onclick=()=>action(async()=>{
 const issue=facultySupportIssue();$('faculty-help-code').textContent=issue.code.replaceAll('_',' ');$('faculty-help-action').textContent=issue.action;
 facultyReportText=JSON.stringify(await facultySupportReport(),null,2);$('faculty-report-preview').textContent=facultyReportText;$('faculty-support-dialog').showModal();
});
$('faculty-support-close').onclick=()=>$('faculty-support-dialog').close();
$('faculty-report-copy').onclick=()=>action(async()=>{await navigator.clipboard.writeText(facultyReportText);$('faculty-report-status').textContent='Support report copied. Review it before sharing.';});
$('faculty-report-download').onclick=()=>{const blob=new Blob([facultyReportText],{type:'application/json'});const url=URL.createObjectURL(blob);const a=document.createElement('a');a.href=url;a.download='LectureForge-support.json';a.click();setTimeout(()=>URL.revokeObjectURL(url),500);$('faculty-report-status').textContent='Support report prepared. Share it manually with your support contact.';};
