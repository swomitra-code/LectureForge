const {spawn}=require('node:child_process'),fs=require('node:fs'),path=require('node:path'),os=require('node:os'),assert=require('node:assert/strict');
const args=process.argv.slice(2),url=args[0],profile=fs.mkdtempSync(path.join(os.tmpdir(),'lf-auto-cal-browser-'));
const sleep=ms=>new Promise(r=>setTimeout(r,ms));
let edge,ws,seq=0,pending=new Map(),errors=[];
function command(method,params={}){return new Promise((resolve,reject)=>{const id=++seq,timer=setTimeout(()=>{pending.delete(id);reject(Error('CDP timeout '+method))},15000);pending.set(id,{resolve:v=>{clearTimeout(timer);resolve(v)},reject:e=>{clearTimeout(timer);reject(e)}});ws.send(JSON.stringify({id,method,params}));})}
async function evaluate(expression){const r=await command('Runtime.evaluate',{expression,awaitPromise:true,returnByValue:true});if(r.exceptionDetails)throw Error(JSON.stringify(r.exceptionDetails));return r.result.value;}
async function until(expression){for(let i=0;i<100;i++){try{if(await evaluate(expression))return}catch{}await sleep(200)}throw Error('Timeout '+expression)}
(async()=>{try{
 edge=spawn('C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe',['--headless=new','--disable-gpu','--no-first-run','--disable-background-networking','--disable-sync','--remote-debugging-port=0','--user-data-dir='+profile,'about:blank'],{stdio:'ignore'});
 let port;for(let i=0;i<80;i++){try{port=Number(fs.readFileSync(path.join(profile,'DevToolsActivePort'),'utf8').split(/\r?\n/)[0]);if(port)break}catch{}await sleep(100)}assert.ok(port);
 const target=(await(await fetch('http://127.0.0.1:'+port+'/json')).json()).find(t=>t.type==='page');ws=new WebSocket(target.webSocketDebuggerUrl);await new Promise((r,j)=>{ws.onopen=r;ws.onerror=j});
 ws.onmessage=e=>{const m=JSON.parse(e.data);if(m.id&&pending.has(m.id)){const p=pending.get(m.id);pending.delete(m.id);m.error?p.reject(Error(m.error.message)):p.resolve(m.result)}else if(m.method==='Runtime.exceptionThrown')errors.push(m.params.exceptionDetails.text)};
 await command('Runtime.enable');await command('Page.enable');await command('Emulation.setDeviceMetricsOverride',{width:1400,height:1000,deviceScaleFactor:1,mobile:false});
 await command('Page.navigate',{url});await until('document.getElementById("open")!==null');
 await evaluate("localStorage.setItem('lectureforge-project',"+JSON.stringify(args[1])+ ")");await command('Page.reload');
 await until("typeof project!=='undefined'&&project?.id===" + JSON.stringify(args[1]));
 await evaluate("studioNavigate('avatars')");
 await until("document.querySelectorAll('#framing-rows .calibration-row').length===1 && !document.getElementById('avatar-framing').hidden");
 assert.ok(await evaluate("document.querySelector('#framing-rows').innerText.includes('Review needed') && document.querySelector('#framing-rows').innerText.includes('Avatar VI Turbo')"));
 assert.equal(await evaluate("document.getElementById('engine-picker').open"),false);
 console.log('PASS: one relevant engine and actionable framing status visible without advanced settings');
 await evaluate("document.querySelector('#framing-rows button').click()");
 await until("document.querySelector('#framing-rows video')?.readyState>=1");
 const meta=await evaluate("(()=>{const v=document.querySelector('#framing-rows video');return {width:v.videoWidth,height:v.videoHeight,duration:v.duration}})()");
 assert.equal(meta.width,640);assert.equal(meta.height,560);assert.ok(meta.duration>0);
 await sleep(5500);assert.ok(await evaluate("document.querySelector('#framing-rows video') && !document.querySelector('#framing-rows .framing-viewer').hidden"));
 console.log('PASS: real preview decodes and remains open through background refresh');
 const shot=await command('Page.captureScreenshot',{format:'png'});fs.writeFileSync(args[2],Buffer.from(shot.data,'base64'));
 await evaluate("[...document.querySelectorAll('#framing-rows button')].find(b=>b.textContent==='Approve framing').click()");
 await until("document.querySelector('#framing-rows').innerText.includes('Ready to use')");
 console.log('PASS: one explicit approval updates the live framing state; no paid submission');
 assert.deepEqual(errors,[]);console.log('PASS: zero browser JavaScript exceptions');
 }finally{if(ws)ws.close();if(edge)edge.kill()}})().catch(e=>{console.error(e);process.exitCode=1});
