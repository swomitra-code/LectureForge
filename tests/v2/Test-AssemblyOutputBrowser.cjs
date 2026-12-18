// Test the real isolated server, not the instructor's active lecture.
const assert=require('node:assert/strict'),fs=require('node:fs'),path=require('node:path'),os=require('node:os');
const {spawn}=require('node:child_process');
const url=process.argv[2]||'http://127.0.0.1:8893/',root=process.argv[3],id=process.argv[4];
const profile=fs.mkdtempSync(path.join(os.tmpdir(),'lf-output-ui-'));
const sleep=ms=>new Promise(r=>setTimeout(r,ms)),checks=[],errors=[];
let edge,ws,seq=0,pending=new Map();
function command(method,params={}){return new Promise((resolve,reject)=>{const n=++seq,timer=setTimeout(()=>{pending.delete(n);reject(Error('CDP timeout '+method));},15000);pending.set(n,{resolve:v=>{clearTimeout(timer);resolve(v)},reject:e=>{clearTimeout(timer);reject(e)}});ws.send(JSON.stringify({id:n,method,params}));});}
async function evaluate(expression){const r=await command('Runtime.evaluate',{expression,awaitPromise:true,returnByValue:true});if(r.exceptionDetails)throw Error(JSON.stringify(r.exceptionDetails));return r.result.value;}
async function until(expression){for(let i=0;i<100;i++){try{if(await evaluate(expression))return;}catch{}await sleep(200);}throw Error('Timeout '+expression);}
function pass(x){checks.push(x);console.log('PASS: '+x);}
(async()=>{try{
 const boot=await(await fetch(url+'api/bootstrap')).json();assert.equal(boot.offline_qa,true);assert.ok(boot.projects.some(p=>p.id===id));
 const before=await(await fetch(url+'api/health')).json();const original=await(await fetch(url+'api/assembly-status?id='+id)).json();
 edge=spawn('C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe',['--headless=new','--disable-gpu','--no-first-run','--disable-background-networking','--disable-sync','--remote-debugging-port=0','--user-data-dir='+profile,'about:blank'],{stdio:'ignore'});
 let port;for(let i=0;i<80;i++){try{port=Number(fs.readFileSync(path.join(profile,'DevToolsActivePort'),'utf8').split(/\r?\n/)[0]);if(port)break;}catch{}await sleep(100);}assert.ok(port);
 const target=(await(await fetch('http://127.0.0.1:'+port+'/json')).json()).find(t=>t.type==='page');
 ws=new WebSocket(target.webSocketDebuggerUrl);await new Promise((resolve,reject)=>{ws.onopen=resolve;ws.onerror=reject});
 ws.onmessage=e=>{const m=JSON.parse(e.data);if(m.id&&pending.has(m.id)){const p=pending.get(m.id);pending.delete(m.id);m.error?p.reject(Error(m.error.message)):p.resolve(m.result);}else if(m.method==='Runtime.exceptionThrown')errors.push(m.params.exceptionDetails.text);};
 await command('Runtime.enable');await command('Page.enable');await command('Emulation.setDeviceMetricsOverride',{width:1400,height:1000,deviceScaleFactor:1,mobile:false});await command('Page.navigate',{url});
 await until('document.getElementById("output-filename")');
 await evaluate('localStorage.setItem("lectureforge-project",'+JSON.stringify(id)+');localStorage.setItem("lectureforge-workspace-stage:"+ '+JSON.stringify(id)+',"assemble")');await command('Page.reload');
 await until('typeof destinationProject!=="undefined"&&destinationProject==='+JSON.stringify(id)+'&&!document.getElementById("output-filename").disabled');
 assert.equal(await evaluate('document.getElementById("output-filename").value'),original.current.filename);pass('filename is editable and restores prior name');
 const saved=path.join(root,'Browser Default'),override=path.join(root,'Browser Override');
 async function setField(field,value){await evaluate('(()=>{const f=document.getElementById('+JSON.stringify(field)+');f.value='+JSON.stringify(value)+';f.dispatchEvent(new Event("input",{bubbles:true}));})()');}
 await setField('output-folder',saved);
 await evaluate('document.getElementById("output-make-default").click()');
 await until('document.getElementById("output-default-status").textContent.includes('+JSON.stringify(saved)+')');
 assert.equal((await(await fetch(url+'api/output-preferences')).json()).default_folder,saved);pass('Set as default persists through actual API');
 await setField('output-filename','Renamed presentation (final)');
 await setField('output-folder',override);await sleep(2500);
 assert.equal(await evaluate('document.getElementById("output-filename").value'),'Renamed presentation (final)');
 assert.equal(await evaluate('document.getElementById("output-folder").value'),override);pass('polling never overwrites filename or one-off folder edits');
 await evaluate('document.getElementById("output-use-default").click()');
 assert.equal(await evaluate('document.getElementById("output-folder").value'),saved);pass('Use default restores folder');
 await command('Page.reload');
 await until('typeof destinationProject!=="undefined"&&destinationProject==='+JSON.stringify(id)+'&&document.getElementById("output-folder").value==='+JSON.stringify(saved));
 pass('saved folder restored after page reload');
 await evaluate('document.getElementById("assembly-panel").scrollIntoView()');
 const shot=await command('Page.captureScreenshot',{format:'png'});fs.writeFileSync(path.join(root,'output-ui.png'),Buffer.from(shot.data,'base64'));
 await evaluate('document.getElementById("output-clear-default").click()');
 await until('document.getElementById("output-default-status").textContent==="Default: project output folder"');
 assert.equal((await(await fetch(url+'api/output-preferences')).json()).default_folder,'');pass('Clear default restores fallback');
 const invalid=await fetch(url+'api/output-preferences',{method:'POST',headers:{'Content-Type':'application/json','X-LF-Token':boot.token},body:JSON.stringify({default_folder:'relative'})});assert.equal(invalid.ok,false);
 const unauth=await fetch(url+'api/output-preferences',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({default_folder:saved})});assert.equal(unauth.ok,false);pass('invalid and unauthenticated preference changes blocked');
 const after=await(await fetch(url+'api/assembly-status?id='+id)).json();assert.equal(after.current.id,original.current.id);assert.equal(after.current.output,original.current.output);assert.deepEqual(errors,[]);pass('existing assembly untouched; no uncaught browser errors');
 fs.writeFileSync(path.join(root,'output-ui-results.json'),JSON.stringify({checks,passed:checks.length,provider_calls:0},null,2));
 }finally{if(ws)ws.close();if(edge)edge.kill();for(const p of pending.values())p.reject(Error('closing'));}})().catch(e=>{console.error(e.stack);process.exitCode=1;});
