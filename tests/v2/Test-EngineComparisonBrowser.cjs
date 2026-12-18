const assert=require('node:assert/strict'),fs=require('node:fs'),path=require('node:path'),os=require('node:os');
const {spawn}=require('node:child_process');
const url=process.argv[2]||'http://127.0.0.1:8895/',root=process.argv[3],id=process.argv[4];
const profile=fs.mkdtempSync(path.join(os.tmpdir(),'lf-engine-ui-'));
const sleep=ms=>new Promise(r=>setTimeout(r,ms));let edge,ws,seq=0,pending=new Map(),errors=[],checks=[],writes=[];
function pass(x){checks.push(x);console.log('PASS: '+x)}
function command(method,params={}){return new Promise((resolve,reject)=>{const n=++seq,t=setTimeout(()=>{pending.delete(n);reject(Error('CDP timeout '+method));},15000);pending.set(n,{resolve:v=>{clearTimeout(t);resolve(v)},reject:e=>{clearTimeout(t);reject(e)}});ws.send(JSON.stringify({id:n,method,params}));});}
async function evaluate(expression){const r=await command('Runtime.evaluate',{expression,awaitPromise:true,returnByValue:true});if(r.exceptionDetails)throw Error(JSON.stringify(r.exceptionDetails));return r.result.value;}
async function until(expression){for(let i=0;i<120;i++){try{if(await evaluate(expression))return;}catch{}await sleep(200);}throw Error('Timeout '+expression);}
(async()=>{try{
 const boot=await(await fetch(url+'api/bootstrap')).json();assert.equal(boot.offline_qa,true);assert.ok(boot.projects.some(p=>p.id===id));
 const original=await(await fetch(url+'api/project?id='+id)).json();const assembly=await(await fetch(url+'api/assembly-status?id='+id)).json();
 edge=spawn('C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe',['--headless=new','--disable-gpu','--no-first-run','--disable-background-networking','--disable-sync','--remote-debugging-port=0','--user-data-dir='+profile,'about:blank'],{stdio:'ignore'});
 let port;for(let i=0;i<80;i++){try{port=Number(fs.readFileSync(path.join(profile,'DevToolsActivePort'),'utf8').split(/\r?\n/)[0]);if(port)break;}catch{}await sleep(100);}assert.ok(port);
 const target=(await(await fetch('http://127.0.0.1:'+port+'/json')).json()).find(t=>t.type==='page');
 ws=new WebSocket(target.webSocketDebuggerUrl);await new Promise((resolve,reject)=>{ws.onopen=resolve;ws.onerror=reject});
 ws.onmessage=e=>{const m=JSON.parse(e.data);if(m.id&&pending.has(m.id)){const p=pending.get(m.id);pending.delete(m.id);m.error?p.reject(Error(m.error.message)):p.resolve(m.result);}else if(m.method==='Runtime.exceptionThrown')errors.push(m.params.exceptionDetails.text);else if(m.method==='Network.requestWillBeSent'&&m.params.request.url.startsWith(url+'api/')&&m.params.request.method==='POST')writes.push(m.params.request.url)};
 await command('Runtime.enable');await command('Page.enable');await command('Network.enable');await command('Emulation.setDeviceMetricsOverride',{width:1400,height:1000,deviceScaleFactor:1,mobile:false});await command('Page.navigate',{url});await until('document.getElementById("engine-comparison-select")');
 await evaluate('localStorage.setItem("lectureforge-project",'+JSON.stringify(id)+');localStorage.setItem("lectureforge-workspace-stage:"+ '+JSON.stringify(id)+',"avatars")');await command('Page.reload');
 await until('typeof project!=="undefined"&&project?.id==='+JSON.stringify(id));await evaluate('document.getElementById("engine-picker").open=true');
 await until('!document.getElementById("engine-comparison").hidden&&document.getElementById("engine-comparison-select").value==="avatar_iv"');
 assert.equal(await evaluate('document.getElementById("engine-intro").disabled'),true);pass('protected original shows Avatar IV comparison, keeps original engine disabled');
 await evaluate('document.getElementById("engine-comparison").scrollIntoView({block:"center"})');const shot=await command('Page.captureScreenshot',{format:'png'});fs.writeFileSync(path.join(root,'engine-comparison-ui.png'),Buffer.from(shot.data,'base64'));
 await evaluate('window.confirm=()=>true;document.getElementById("engine-comparison-create").click()');
 await until('project?.id!=='+JSON.stringify(id)+'&&project?.engine_comparison_of==='+JSON.stringify(id)+'&&engineProject===project.id');
 const newId=await evaluate('project.id');assert.equal(await evaluate('document.getElementById("engine-intro").value'),'avatar_iv');assert.equal(await evaluate('document.getElementById("engine-body").value'),'avatar_iv');assert.equal(await evaluate('document.getElementById("engine-intro").disabled'),false);pass('button creates and opens editable comparison version');
 const p=await(await fetch(url+'api/project?id='+newId)).json();assert.deepEqual(p.preset.avatar,original.preset.avatar);assert.deepEqual(p.slides,original.slides);pass('same avatar and slide scope');
 const after=await(await fetch(url+'api/assembly-status?id='+id)).json();assert.deepEqual(after,assembly);assert.deepEqual(await(await fetch(url+'api/project?id='+id)).json(),original);pass('original assembly and project metadata intact');
 const status=await(await fetch(url+'api/avatar-status?id='+newId)).json();assert.equal(status.authorized,0);assert.equal(status.provider_calls||0,0);assert.ok(!writes.some(x=>x.includes('/api/avatar-authorize')));assert.deepEqual(errors,[]);pass('no authorized generation, provider calls or browser errors');
 fs.writeFileSync(path.join(root,'engine-comparison-ui-results.json'),JSON.stringify({checks,passed:checks.length,newId},null,2));
 }finally{if(ws)ws.close();if(edge)edge.kill();for(const q of pending.values())q.reject(Error('closing'));}})().catch(e=>{console.error(e.stack);process.exitCode=1});
