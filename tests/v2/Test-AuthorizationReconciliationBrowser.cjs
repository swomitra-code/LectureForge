// Real Edge + shipped Milestone E UI. Only resume-authorization POSTs are permitted.
const fs=require('node:fs'),path=require('node:path'),assert=require('node:assert/strict');
const {spawn}=require('node:child_process');
const repo=path.resolve(__dirname,'../..'),live=process.argv[2]==='--live';
const fixture=live?null:JSON.parse(fs.readFileSync(process.argv[2],'utf8'));
const runtime=live?path.join(process.env.LOCALAPPDATA,'LectureForge'):fixture.root;
if(!live){assert.ok(path.resolve(runtime).startsWith(path.join(repo,'work','reconcile-')));assert.equal(JSON.parse(fs.readFileSync(path.join(runtime,'avatar-policy.json'))).provider_calls_enabled,false);}
const id=live?'ce5cda47e686':fixture.id,slides=live?[1,3,11]:[2],port=live?8770:18987,url=`http://127.0.0.1:${port}`,debug=19287;
const out=live?path.join(repo,'work','reconciliation-live'):path.join(runtime,'browser-evidence');fs.mkdirSync(out,{recursive:true});
const dir=path.join(runtime,'Projects',id),queueBefore=fs.readFileSync(path.join(dir,'avatar-queue.json'),'utf8');
const queue=JSON.parse(queueBefore),beforeJobs=Object.fromEntries(queue.jobs.map(j=>[j,fs.readFileSync(path.join(dir,'a',j,'job.json'),'utf8')]));
function approvals(){return fs.readdirSync(path.join(dir,'approvals')).sort().map(f=>[f,fs.readFileSync(path.join(dir,'approvals',f),'utf8')]);}
const beforeApprovals=approvals(),requests=[],results=[];let edge,ws,server,seq=0,boot;const pending=new Map();
const sleep=ms=>new Promise(r=>setTimeout(r,ms));
function command(method,params={}){return new Promise((resolve,reject)=>{const n=++seq,timer=setTimeout(()=>reject(Error('CDP timeout '+method)),15000);pending.set(n,{resolve:r=>{clearTimeout(timer);resolve(r)},reject});ws.send(JSON.stringify({id:n,method,params}));});}
async function evaluate(expression){const r=await command('Runtime.evaluate',{expression,awaitPromise:true,returnByValue:true});if(r.exceptionDetails)throw Error(JSON.stringify(r.exceptionDetails));return r.result.value;}
async function until(expression){for(let n=0;n<100;n++){if(await evaluate(expression))return;await sleep(150)}throw Error('UI timeout '+expression+' '+await evaluate("document.getElementById('message').textContent"));}
function row(slide){return `[...document.querySelectorAll('#avatar-jobs article')].find(r=>r.querySelector('h3').textContent.startsWith('Slide ${slide} '))`;}
async function clickResume(slide){await evaluate(`(()=>{const b=[...${row(slide)}.querySelectorAll('button')].find(b=>b.textContent==='Resume Current Authorization');if(!b)throw Error('Resume button missing');b.click()})()`);await until("!document.getElementById('replacement-confirmation').hidden");}
async function post(body){const r=await fetch(url+'/api/avatar-resume-authorization?id='+id,{method:'POST',headers:{'Content-Type':'application/json','X-LF-Token':boot.token},body:JSON.stringify(body)});const d=await r.json();assert.equal(r.status,200,JSON.stringify(d));return d;}
(async()=>{try{
 if(!live)server=spawn('powershell.exe',['-NoProfile','-ExecutionPolicy','Bypass','-File',path.join(repo,'studio/Server.ps1'),'-RuntimeRoot',runtime,'-Port',String(port),'-Instance','resume-browser','-WorkerPid',String(process.pid)],{windowsHide:true,stdio:'ignore'});
 for(let n=0;n<60;n++){try{boot=await(await fetch(url+'/api/bootstrap')).json();break}catch{}await sleep(150)}assert.equal(boot.milestone,'E');
 const initial=await(await fetch(url+'/api/avatar-status?id='+id)).json();
 for(const slide of slides)assert.equal(initial.jobs.find(j=>j.slide===slide).can_resume_authorization,true);
 edge=spawn('C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe',['--headless=new','--no-first-run','--disable-background-networking','--disable-sync','--remote-debugging-port='+debug,'--user-data-dir='+path.join(out,'edge-'+Date.now()),'about:blank'],{windowsHide:true,stdio:'ignore'});
 let target;for(let n=0;n<60;n++){try{target=(await(await fetch(`http://127.0.0.1:${debug}/json`)).json()).find(t=>t.type==='page');if(target)break}catch{}await sleep(150)}assert.ok(target);
 ws=new WebSocket(target.webSocketDebuggerUrl);await new Promise((r,j)=>{ws.onopen=r;ws.onerror=j});
 ws.onmessage=e=>{const r=JSON.parse(e.data);if(r.id&&pending.has(r.id)){const p=pending.get(r.id);pending.delete(r.id);r.error?p.reject(Error(r.error.message)):p.resolve(r.result)}if(r.method==='Network.requestWillBeSent')requests.push(r.params.request);if(r.method==='Fetch.requestPaused'){const p=r.params,u=new URL(p.request.url);const allowed=u.origin===url&&(p.request.method==='GET'||['/api/thumbnails','/api/avatar-resume-authorization'].includes(u.pathname));command(allowed?'Fetch.continueRequest':'Fetch.failRequest',allowed?{requestId:p.requestId}:{requestId:p.requestId,errorReason:'BlockedByClient'}).catch(()=>{});}};
 await command('Network.enable');await command('Fetch.enable',{patterns:[{urlPattern:'http*',requestStage:'Request'}]});await command('Emulation.setDeviceMetricsOverride',{width:1440,height:1000,deviceScaleFactor:1,mobile:false});
 await command('Page.navigate',{url});await until("typeof token!=='undefined'&&!!token");
 await evaluate("document.getElementById('open').click()");await until("!document.getElementById('projects').hidden");
 const name=live?'PV Sizing':'Authorization fixture';await evaluate(`[...document.querySelectorAll('#project-list button')].find(b=>b.textContent.startsWith(${JSON.stringify(name+' ')})).click()`);
 await until(`document.querySelectorAll('#avatar-jobs article').length===${initial.jobs.length}`);
 for(const slide of slides){
  const old=initial.jobs.find(j=>j.slide===slide);await clickResume(slide);
  assert.equal(await evaluate('replacementSummary.authorization'),old.authorization);assert.equal(await evaluate('replacementSummary.job'),old.id);
  assert.equal(fs.readFileSync(path.join(dir,'a',old.id,'job.json'),'utf8'),beforeJobs[old.id]);assert.deepEqual(approvals(),beforeApprovals);
  await evaluate("document.getElementById('cancel-replacement').click()");await clickResume(slide);
  await evaluate("document.getElementById('confirm-replacement').click();document.getElementById('confirm-replacement').click()");
  await until(`${row(slide)}.querySelector('h3').textContent.includes('Authorized') && document.getElementById('replacement-confirmation').hidden`);
  const buttons=await evaluate(`[...${row(slide)}.querySelectorAll('button')].map(b=>b.textContent)`);assert.ok(buttons.includes('Generate Authorized Selection'));assert.ok(!buttons.includes('Resume Current Authorization'));
  const file=path.join(dir,'a',old.id,'job.json'),bytes=fs.readFileSync(file,'utf8'),fresh=JSON.parse(bytes);
  assert.equal(fresh.authorization,old.authorization);assert.equal(fresh.stage,'Authorized');assert.equal(fresh.provider_calls,0);assert.equal(fresh.submission_intent,false);assert.equal(fresh.video_id,null);assert.equal(fresh.authorization_reconciliation.exception_kind,'stale authorization');
  const repeated=await post({job:old.id,confirm:true,expected:fresh.authorization_reconciliation.selection_binding});assert.equal(repeated.already_reconciled,true);assert.equal(fs.readFileSync(file,'utf8'),bytes);
  results.push({slide,job:old.id,authorization:old.authorization,before:old.stage,after:fresh.stage,provider_calls:fresh.provider_calls});
 }
 const final=await(await fetch(url+'/api/avatar-status?id='+id)).json();assert.equal(final.provider_calls,initial.provider_calls);assert.equal(final.jobs.length,initial.jobs.length);
 for(const [job,bytes] of Object.entries(beforeJobs)){if(!results.some(r=>r.job===job))assert.equal(fs.readFileSync(path.join(dir,'a',job,'job.json'),'utf8'),bytes,'Unrelated/historical job changed');}
 assert.equal(fs.readFileSync(path.join(dir,'avatar-queue.json'),'utf8'),queueBefore);assert.deepEqual(approvals(),beforeApprovals);
 assert.equal(await evaluate("[...document.querySelectorAll('#avatar-jobs article')].filter(r=>r.querySelector('h3').textContent.includes('Avatar Ready')).some(r=>r.textContent.includes('Resume Current Authorization'))"),false);
 assert.ok(requests.every(r=>new URL(r.url).origin===url));assert.ok(!requests.some(r=>r.method==='POST'&&!['/api/thumbnails','/api/avatar-resume-authorization'].includes(new URL(r.url).pathname)));
 const shot=await command('Page.captureScreenshot',{captureBeyondViewport:true});fs.writeFileSync(path.join(out,'authorized.png'),Buffer.from(shot.data,'base64'));
 fs.writeFileSync(path.join(out,'results.json'),JSON.stringify({live,results,approvals_preserved:true,history_preserved:true,provider_calls_before:initial.provider_calls,provider_calls_after:final.provider_calls,requests:requests.map(r=>({method:r.method,url:r.url}))},null,2));console.log(JSON.stringify(results,null,2));console.log('PASS: real UI review/cancel/explicit reconciliation; same jobs and authorizations; duplicate confirmation idempotent; historical files preserved; separate Generate untouched; zero provider requests.');
}finally{if(ws){await command('Browser.close').catch(()=>{});ws.close()}if(edge)edge.kill();if(server){if(boot)await fetch(url+'/api/stop',{method:'POST',headers:{'X-LF-Token':boot.token,'Content-Type':'application/json'},body:'{}'}).catch(()=>{});server.kill()}}})().catch(e=>{console.error(e);process.exitCode=1});
