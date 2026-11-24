// Real Edge + real HTTP handlers; isolated fixture only, no worker, providers disabled.
const fs=require('node:fs'),path=require('node:path'),assert=require('node:assert/strict');
const {spawn}=require('node:child_process');
const root=path.resolve(process.argv[2]||''),repo=path.resolve(__dirname,'../..'),id='abcdef123456';
assert.ok(root.startsWith(path.join(repo,'work','reauth-')),'Use only the isolated reauthorization fixture');
assert.equal(JSON.parse(fs.readFileSync(path.join(root,'avatar-policy.json'))).provider_calls_enabled,false);
const port=18983,debug=19283,url=`http://127.0.0.1:${port}`,profile=path.join(root,'edge-'+Date.now());
const server=spawn('powershell.exe',['-NoProfile','-ExecutionPolicy','Bypass','-File',path.join(repo,'studio/Server.ps1'),'-RuntimeRoot',root,'-Port',String(port),'-Instance','reauth-test','-WorkerPid','0'],{windowsHide:true,stdio:'ignore'});
let edge,ws,seq=0,boot;const pending=new Map(),requests=[];const sleep=ms=>new Promise(r=>setTimeout(r,ms));
function command(method,params={}){return new Promise((resolve,reject)=>{const n=++seq,timer=setTimeout(()=>reject(Error('CDP timeout '+method)),15000);pending.set(n,{resolve:r=>{clearTimeout(timer);resolve(r)},reject});ws.send(JSON.stringify({id:n,method,params}));});}
async function evaluate(expression){const r=await command('Runtime.evaluate',{expression:expression.includes('await ')?'(async()=>{'+expression+'})()':expression,awaitPromise:true,returnByValue:true});if(r.exceptionDetails)throw Error(JSON.stringify(r.exceptionDetails));return r.result.value;}
async function until(expression){for(let n=0;n<60;n++){if(await evaluate(expression))return;await sleep(150)}throw Error('UI timeout '+expression);}
async function click(label){await evaluate(`(()=>{const b=[...document.querySelectorAll('#avatar-jobs button')].find(b=>b.textContent===${JSON.stringify(label)});if(!b)throw Error('Missing button');b.click();})()`);}
function inventory(){const dir=path.join(root,'Projects',id,'approvals');return fs.readdirSync(dir).filter(f=>f.endsWith('.authorization.json')).map(f=>[f,fs.readFileSync(path.join(dir,f),'utf8')]);}
(async()=>{try{
 for(let n=0;n<60;n++){try{boot=await (await fetch(url+'/api/bootstrap')).json();break}catch{}await sleep(150)}assert.ok(boot);
 edge=spawn('C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe',['--headless=new','--no-first-run','--disable-background-networking','--disable-sync','--remote-debugging-port='+debug,'--user-data-dir='+profile,'about:blank'],{windowsHide:true,stdio:'ignore'});
 let target;for(let n=0;n<60;n++){try{target=(await (await fetch(`http://127.0.0.1:${debug}/json`)).json()).find(t=>t.type==='page');if(target)break}catch{}await sleep(150)}assert.ok(target);
 ws=new WebSocket(target.webSocketDebuggerUrl);await new Promise((r,j)=>{ws.onopen=r;ws.onerror=j});
 ws.onmessage=e=>{const r=JSON.parse(e.data);if(r.id&&pending.has(r.id)){const p=pending.get(r.id);pending.delete(r.id);r.error?p.reject(Error(r.error.message)):p.resolve(r.result)}if(r.method==='Network.requestWillBeSent')requests.push(r.params.request);};
 await command('Network.enable');await command('Network.setBlockedURLs',{urls:['*://*.heygen.com/*','*://*.elevenlabs.io/*']});
 await command('Page.navigate',{url});await until("typeof token!=='undefined'&&!!token");
 await evaluate(`project=await request('/api/project?id=${id}');$('home').hidden=true;$('project').hidden=false;await loadSelectionReview();await loadAvatarStatus();`);
 const before=inventory();await evaluate("await $('review-production').onclick();await $('cancel-confirmation').onclick();");assert.deepEqual(inventory(),before);
 console.log('PASS: real browser opening/leaving Review Selections never refreshes authorization');
 await click('Reauthorize Current Selection');await until("!$('replacement-confirmation').hidden");assert.deepEqual(inventory(),before);
 assert.equal(await evaluate("$('confirm-replacement').textContent"),'Reauthorize Current Selection');
 await evaluate("$('confirm-replacement').click();$('confirm-replacement').click();");await until("$('replacement-confirmation').hidden&&!resolutionBusy");
 assert.equal(inventory().length,before.length+1);
 let state=await (await fetch(url+`/api/avatar-status?id=${id}`)).json();let job=state.jobs.find(j=>j.slide===2);assert.equal(job.stage,'Authorized');assert.equal(job.video_id,null);assert.equal(job.provider_calls,0);
 console.log('PASS: stale action explicitly authorizes current selection once without submission');
 await click('Generate Authorized Selection');await until("document.getElementById('avatar-jobs').textContent.includes('Slide 2 — Queued')");
 state=await (await fetch(url+`/api/avatar-status?id=${id}`)).json();assert.equal(state.jobs.find(j=>j.slide===2).stage,'Queued');
 await click('Authorize Replacement Generation');await until("!$('replacement-confirmation').hidden");
 await evaluate("$('confirm-replacement').click();$('confirm-replacement').click();");await until("$('replacement-confirmation').hidden&&!resolutionBusy");
 state=await (await fetch(url+`/api/avatar-status?id=${id}`)).json();job=state.jobs.find(j=>j.slide===3);assert.equal(job.stage,'Authorized');assert.equal(job.video_id,null);
 // Repeat the HTTP confirmation independently of the UI click guard.
 const auth=JSON.parse(fs.readFileSync(path.join(root,'Projects',id,'approvals',job.authorization+'.authorization.json')));
 const body={job:auth.snapshot.resolution_of,confirm:true,expected:auth.snapshot.selection_binding};
 for(let n=0;n<2;n++){const r=await (await fetch(url+`/api/avatar-replacement?id=${id}`,{method:'POST',headers:{'Content-Type':'application/json','X-LF-Token':boot.token},body:JSON.stringify(body)})).json();assert.equal(r.job,job.id);}
 await evaluate('await loadAvatarStatus()');await click('Generate Authorized Selection');await until("document.getElementById('avatar-jobs').textContent.includes('Slide 3 — Queued')");
 console.log('PASS: failed-job replacement requires explicit authorization then generation; repeated HTTP confirmation is idempotent');
 assert.ok(requests.every(r=>!r.url.includes('heygen.com')&&!r.url.includes('elevenlabs.io')));
 state=await (await fetch(url+`/api/avatar-status?id=${id}`)).json();assert.equal(state.provider_calls,0);
 assert.equal(requests.filter(r=>r.method==='POST'&&r.url.includes('/api/avatar-reauthorize')).length,1);
 console.log('PASS: zero live provider requests; browser double-click submits one authorization');
}finally{
 if(ws){await command('Browser.close').catch(()=>{});ws.close();}if(edge)edge.kill();
 if(boot)await fetch(url+'/api/stop',{method:'POST',headers:{'X-LF-Token':boot.token,'Content-Type':'application/json'},body:'{}'}).catch(()=>{});
 server.kill();
}})().catch(e=>{console.error(e);process.exitCode=1;});
