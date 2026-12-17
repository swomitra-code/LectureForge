// Read-only smoke test against the running isolated real-file QA server.
// Do not open or mutate a user's projects. Each run uses a clean browser profile.
const assert=require('node:assert/strict'),fs=require('node:fs'),path=require('node:path'),os=require('node:os');
const {spawn}=require('node:child_process');
const url='http://127.0.0.1:8871/';
const profile=fs.mkdtempSync(path.join(os.tmpdir(),'lf-theme-live-'));
const sleep=ms=>new Promise(r=>setTimeout(r,ms));
let edge,ws,seq=0,pending=new Map(),errors=[],writes=[];
function command(method,params={}){return new Promise((resolve,reject)=>{const id=++seq,timer=setTimeout(()=>{pending.delete(id);reject(Error('CDP timeout '+method));},10000);pending.set(id,{resolve:v=>{clearTimeout(timer);resolve(v)},reject:e=>{clearTimeout(timer);reject(e)}});ws.send(JSON.stringify({id,method,params}));});}
async function evaluate(expression){const r=await command('Runtime.evaluate',{expression,awaitPromise:true,returnByValue:true});if(r.exceptionDetails)throw Error(JSON.stringify(r.exceptionDetails));return r.result.value;}
async function until(expression){for(let i=0;i<80;i++){try{if(await evaluate(expression))return;}catch{}await sleep(150);}throw Error('Timeout '+expression);}
(async()=>{try{
 const before=await(await fetch(url+'api/health')).json();assert.equal(before.ready,true);
 edge=spawn('C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe',['--headless=new','--disable-gpu','--no-first-run','--disable-background-networking','--disable-sync','--remote-debugging-port=0','--user-data-dir='+profile,'about:blank'],{stdio:'ignore'});
 let port;for(let i=0;i<80;i++){try{port=Number(fs.readFileSync(path.join(profile,'DevToolsActivePort'),'utf8').split(/\r?\n/)[0]);if(port)break;}catch{}await sleep(100);}assert.ok(port);
 const target=(await(await fetch('http://127.0.0.1:'+port+'/json')).json()).find(t=>t.type==='page');
 ws=new WebSocket(target.webSocketDebuggerUrl);await new Promise((resolve,reject)=>{ws.onopen=resolve;ws.onerror=reject;});
 ws.onmessage=e=>{const m=JSON.parse(e.data);if(m.id&&pending.has(m.id)){const p=pending.get(m.id);pending.delete(m.id);m.error?p.reject(Error(m.error.message)):p.resolve(m.result);}else if(m.method==='Runtime.exceptionThrown')errors.push(m.params.exceptionDetails.text);else if(m.method==='Network.requestWillBeSent'&&m.params.request.url.startsWith(url+'api/')&&m.params.request.method!=='GET')writes.push(m.params.request.url);};
 await command('Runtime.enable');await command('Page.enable');await command('Network.enable');await command('Emulation.setDeviceMetricsOverride',{width:1400,height:1000,deviceScaleFactor:1,mobile:false});await command('Page.navigate',{url});
 await until('document.getElementById("studio-mode-banner")&&!document.getElementById("studio-mode-banner").hidden&&document.documentElement.dataset.theme==="forge-mist"');
 console.log('PASS: real-file QA banner and Forge Mist default');
 for(const [theme,background] of Object.entries({'quiet-harbor':'rgb(237, 243, 247)','warm-stone':'rgb(245, 242, 237)','midnight-studio':'rgb(25, 37, 47)','forge-mist':'rgb(243, 246, 247)'})){
  await evaluate('(()=>{const s=document.getElementById("studio-theme");s.value='+JSON.stringify(theme)+';s.dispatchEvent(new Event("change",{bubbles:true}));})()');
  await until('document.documentElement.dataset.theme==='+JSON.stringify(theme)+'&&getComputedStyle(document.documentElement).backgroundColor==='+JSON.stringify(background));
  console.log('PASS: actual QA applied '+theme);
 }
 await evaluate('(()=>{const s=document.getElementById("studio-theme");s.value="midnight-studio";s.dispatchEvent(new Event("change",{bubbles:true}));})()');const origin=await evaluate('performance.timeOrigin');await command('Page.reload');
 await until('performance.timeOrigin!=='+origin+'&&document.readyState==="complete"&&document.documentElement.dataset.theme==="midnight-studio"&&!document.getElementById("studio-mode-banner").hidden');
 assert.equal(await evaluate('document.getElementById("studio-theme").value'),"midnight-studio");
 console.log('PASS: appearance persisted with actual QA server after reload');
 assert.deepEqual(errors,[]);assert.deepEqual(writes,[]);
 const after=await(await fetch(url+'api/health')).json();assert.equal(after.instance,before.instance);assert.equal(after.backend_revision,before.backend_revision);
 console.log('PASS: no errors, project/API writes, provider requests or server restart');
 }finally{if(ws)ws.close();if(edge)edge.kill();for(const p of pending.values())p.reject(Error('closing'));}})().catch(e=>{console.error(e.stack);process.exitCode=1;});
