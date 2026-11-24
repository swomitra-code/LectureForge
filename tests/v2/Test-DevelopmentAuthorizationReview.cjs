// Review-only check against the REAL Development server. Never confirms or generates.
const fs=require('node:fs'),path=require('node:path'),assert=require('node:assert/strict');
const {spawn}=require('node:child_process');
const repo=path.resolve(__dirname,'../..'),root=path.join(repo,'work','development-auth-review');
fs.mkdirSync(root,{recursive:true});
const url='http://127.0.0.1:8770',id='ce5cda47e686',debug=19285;
const dir=path.join(process.env.LOCALAPPDATA,'LectureForge','Projects',id);
function inventory(){const q=JSON.parse(fs.readFileSync(path.join(dir,'avatar-queue.json')));return [fs.readFileSync(path.join(dir,'avatar-queue.json'),'utf8'),...q.jobs.map(j=>fs.readFileSync(path.join(dir,'a',j,'job.json'),'utf8')),...fs.readdirSync(path.join(dir,'approvals')).sort().map(f=>[f,fs.readFileSync(path.join(dir,'approvals',f),'utf8')])];}
const before=inventory(),requests=[],results=[];let edge,ws,seq=0;const pending=new Map();
const sleep=ms=>new Promise(r=>setTimeout(r,ms));
function command(method,params={}){return new Promise((resolve,reject)=>{const n=++seq;const timer=setTimeout(()=>reject(Error('CDP timeout '+method)),15000);pending.set(n,{resolve:r=>{clearTimeout(timer);resolve(r)},reject});ws.send(JSON.stringify({id:n,method,params}));});}
async function evaluate(expression){const r=await command('Runtime.evaluate',{expression,awaitPromise:true,returnByValue:true});if(r.exceptionDetails)throw Error(JSON.stringify(r.exceptionDetails));return r.result.value;}
async function until(expression){for(let n=0;n<80;n++){if(await evaluate(expression))return;await sleep(150)}throw Error('UI timeout: '+expression+'; '+await evaluate("document.getElementById('message').textContent"));}
async function screenshot(name){const r=await command('Page.captureScreenshot',{captureBeyondViewport:true});fs.writeFileSync(path.join(root,name+'.png'),Buffer.from(r.data,'base64'));}
(async()=>{try{
 const health=await (await fetch(url+'/api/health')).json();assert.ok(health.backend_revision,'Development must load version-aware backend');
 edge=spawn('C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe',['--headless=new','--no-first-run','--disable-background-networking','--disable-sync','--remote-debugging-port='+debug,'--user-data-dir='+path.join(root,'edge-'+Date.now()),'about:blank'],{windowsHide:true,stdio:'ignore'});
 let target;for(let n=0;n<60;n++){try{target=(await (await fetch(`http://127.0.0.1:${debug}/json`)).json()).find(t=>t.type==='page');if(target)break}catch{}await sleep(150)}assert.ok(target);
 ws=new WebSocket(target.webSocketDebuggerUrl);await new Promise((r,j)=>{ws.onopen=r;ws.onerror=j});
 ws.onmessage=e=>{const r=JSON.parse(e.data);if(r.id&&pending.has(r.id)){const p=pending.get(r.id);pending.delete(r.id);r.error?p.reject(Error(r.error.message)):p.resolve(r.result)}if(r.method==='Network.requestWillBeSent')requests.push(r.params.request);if(r.method==='Fetch.requestPaused'){const p=r.params;const allowed=p.request.method==='GET'||['/api/thumbnails','/api/selection-review'].includes(new URL(p.request.url).pathname);command(allowed?'Fetch.continueRequest':'Fetch.failRequest',allowed?{requestId:p.requestId}:{requestId:p.requestId,errorReason:'BlockedByClient'}).catch(()=>{});}};
 await command('Network.enable');await command('Fetch.enable',{patterns:[{urlPattern:'*',requestStage:'Request'}]});
 await command('Network.setBlockedURLs',{urls:['*://*.heygen.com/*','*://*.elevenlabs.io/*']});
 await command('Page.navigate',{url});await until("typeof token!=='undefined'&&!!token");
 await evaluate("document.getElementById('open').click()");await until("!document.getElementById('projects').hidden");
 await evaluate("[...document.querySelectorAll('#project-list button')].find(b=>b.textContent.startsWith('PV Sizing ')).click()");
 await until("document.querySelectorAll('#avatar-jobs article').length===13");
 await evaluate("document.getElementById('review-production').onclick()");await until("!document.getElementById('selection-summary').hidden");
 await evaluate("document.getElementById('cancel-confirmation').onclick()");
 assert.deepEqual(inventory(),before);results.push('Opening/leaving Review Selections did not authorize.');
 for(const slide of [1,3,11]){
  await evaluate("document.getElementById('message').textContent=''");
  const label=await evaluate(`(()=>{const row=[...document.querySelectorAll('#avatar-jobs article')].find(r=>r.querySelector('h3').textContent.startsWith('Slide ${slide} '));const b=[...row.querySelectorAll('button')].find(b=>/Reauthorize Current Selection|Authorize Replacement Generation/.test(b.textContent));if(!b)throw Error('No authorization action');const label=b.textContent;b.click();return label})()`);
  await until("!document.getElementById('replacement-confirmation').hidden || !!document.getElementById('message').textContent");
  const guard=await evaluate("document.getElementById('message').textContent");
  if(guard){assert.equal(guard,'Current authorization is still valid.');results.push(`Slide ${slide}: ${label} reaches backend; confirmation unavailable because current authorization is still valid.`);}
  else{assert.equal(await evaluate('replacementSummary.slide'),slide);assert.equal(await evaluate("document.getElementById('confirm-replacement').disabled"),false);results.push(`Slide ${slide}: ${label} opens explicit confirmation.`);}
  assert.ok(!(await evaluate("document.getElementById('message').textContent")).includes('This action is not available'));
  await screenshot('slide-'+slide);results.push(`Slide ${slide}: no Milestone E error.`);
  await evaluate("document.getElementById('cancel-replacement').click()");assert.deepEqual(inventory(),before);
 }
 assert.equal(await evaluate("[...document.querySelectorAll('#avatar-jobs article')].filter(r=>r.querySelector('h3').textContent.includes('Avatar Ready')).some(r=>/Reauthorize Current Selection|Authorize Replacement Generation/.test(r.textContent))"),false);
 results.push('Completed slides show no authorization actions; all job, queue and approval bytes unchanged.');
 assert.ok(!requests.some(r=>r.method==='POST'&&!['/api/thumbnails','/api/selection-review'].includes(new URL(r.url).pathname)));
 results.push('No authorization confirmation, generation, recovery or provider request was issued.');
 fs.writeFileSync(path.join(root,'results.json'),JSON.stringify({health,results,requests:requests.map(r=>({method:r.method,url:r.url}))},null,2));
 console.log(results.join('\n'));
}finally{if(ws){await command('Browser.close').catch(()=>{});ws.close()}if(edge)edge.kill();}})().catch(e=>{console.error(e);process.exitCode=1});
