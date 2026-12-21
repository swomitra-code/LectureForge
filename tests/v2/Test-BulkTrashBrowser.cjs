'use strict';
// Real browser + isolated offline QA server. Never point at production.
const assert=require('node:assert/strict'),fs=require('node:fs'),path=require('node:path'),os=require('node:os'),{spawn}=require('node:child_process');
const url='http://127.0.0.1:8898/',evidence=process.argv[2];if(!evidence)throw Error('Evidence directory required');
fs.mkdirSync(evidence,{recursive:true});
const profile=fs.mkdtempSync(path.join(os.tmpdir(),'lf-bulk-trash-')),sleep=ms=>new Promise(r=>setTimeout(r,ms));
let edge,ws,seq=0,pending=new Map(),errors=[],writes=[],dialogs=[],checks=[],accept=false;
function command(method,params={}){return new Promise((resolve,reject)=>{const id=++seq,timer=setTimeout(()=>{pending.delete(id);reject(Error('CDP timeout '+method));},15000);pending.set(id,{resolve:v=>{clearTimeout(timer);resolve(v)},reject:e=>{clearTimeout(timer);reject(e)}});ws.send(JSON.stringify({id,method,params}));});}
async function evaluate(expression){const r=await command('Runtime.evaluate',{expression,awaitPromise:true,returnByValue:true});if(r.exceptionDetails)throw Error(JSON.stringify(r.exceptionDetails));return r.result.value;}
async function until(expression){for(let i=0;i<180;i++){try{if(await evaluate(expression))return;}catch{}await sleep(150);}throw Error('Timeout '+expression);}
const pass=(label,test=true)=>{assert.ok(test,label);checks.push(label);console.log('PASS: '+label);};
const click=sel=>evaluate('document.querySelector('+JSON.stringify(sel)+').click()');
const get=async p=>await(await fetch(url+p)).json();
const count=()=>evaluate('document.getElementById("library-selected-count").textContent');
const choose=id=>click('.library-organize-card:has([data-lecture-id="'+id+'"]) input[type=checkbox]');
const shot=async(name)=>{await sleep(250);const data=await command('Page.captureScreenshot',{format:'png'});fs.writeFileSync(path.join(evidence,name+'.png'),Buffer.from(data.data,'base64'));};
(async()=>{try{
 const boot=await get('api/bootstrap');assert.equal(boot.offline_qa,true);assert.equal(boot.projects.length,4);assert.ok(boot.projects.every(p=>/^Bulk QA /.test(p.name)));
 const ids=Object.fromEntries(boot.projects.map(p=>[p.name,p.id])),a=ids['Bulk QA A'],b=ids['Bulk QA B'],c=ids['Bulk QA C'],keep=ids['Bulk QA Keep'];
 edge=spawn('C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe',['--headless=new','--disable-gpu','--no-first-run','--disable-background-networking','--disable-sync','--remote-debugging-port=0','--user-data-dir='+profile,'about:blank'],{stdio:'ignore'});
 let port;for(let i=0;i<100;i++){try{port=Number(fs.readFileSync(path.join(profile,'DevToolsActivePort'),'utf8').split(/\r?\n/)[0]);if(port)break;}catch{}await sleep(100);}assert.ok(port);
 const target=(await(await fetch('http://127.0.0.1:'+port+'/json')).json()).find(t=>t.type==='page');
 ws=new WebSocket(target.webSocketDebuggerUrl);await new Promise((resolve,reject)=>{ws.onopen=resolve;ws.onerror=reject;});
 ws.onmessage=e=>{const m=JSON.parse(e.data);if(m.id&&pending.has(m.id)){const p=pending.get(m.id);pending.delete(m.id);m.error?p.reject(Error(m.error.message)):p.resolve(m.result);}else if(m.method==='Runtime.exceptionThrown')errors.push(m.params.exceptionDetails.text);else if(m.method==='Page.javascriptDialogOpening'){dialogs.push(m.params.message);command('Page.handleJavaScriptDialog',{accept}).catch(e=>errors.push(e.message));}else if(m.method==='Network.requestWillBeSent'&&m.params.request.method==='POST'&&m.params.request.url.startsWith(url))writes.push(m.params.request.url);};
 await command('Runtime.enable');await command('Page.enable');await command('Network.enable');await command('Emulation.setDeviceMetricsOverride',{width:1400,height:1000,deviceScaleFactor:1,mobile:false});await command('Page.navigate',{url});
 await until('document.querySelectorAll("[data-lecture-id]").length===4');
 await click('#library-organize');
 pass('No selection disables Trash',await evaluate('document.getElementById("library-trash-selected").disabled'));
 await choose(a);pass('One selected enables Trash',await evaluate('!document.getElementById("library-trash-selected").disabled'));
 await choose(b);await choose(c);pass('Three selected enables Trash',await evaluate('!document.getElementById("library-trash-selected").disabled'));pass('Three selected count',await count()==='3 selected');await shot('01-bulk-selected');
 accept=false;await click('#library-trash-selected');await until('document.getElementById("library-selected-count").textContent==="3 selected"');pass('One concise confirmation',dialogs.at(-1)==='Move 3 lectures to Trash? You can restore them later.');pass('Cancel leaves all four untouched',(await get('api/bootstrap')).projects.length===4&&writes.length===0);
 accept=true;await click('#library-trash-selected');await until('document.getElementById("library-selected-count").textContent==="1 selected"&&!document.getElementById("library-trash-selected").disabled');
 const active=(await get('api/bootstrap')).projects.map(p=>p.id);const trash=(await get('api/trash')).lectures.map(p=>p.id);
 pass('Two idle lectures moved; busy lecture and unselected lecture remain',active.length===2&&active.includes(b)&&active.includes(keep)&&trash.length===2&&trash.includes(a)&&trash.includes(c));
 pass('Failed lecture remains selected',await evaluate('document.querySelector(".library-organize-card:has([data-lecture-id=\\"'+b+'\\"]) input").checked'));
 pass('Feedback reports partial success and reason',await evaluate('document.getElementById("message").textContent.includes("2 lectures moved to Trash")&&document.getElementById("message").textContent.includes("paid authorization")'));await shot('02-partial-result');
 await click('#library-trash summary');await until('document.querySelectorAll("#library-trash-list button").length===2');await shot('03-trash-list');
 await click('#library-trash-list button');await until('document.querySelectorAll("#library-trash-list button").length===1');await click('#library-trash-list button');await until('document.querySelectorAll("#library-trash-list button").length===0');
 pass('Both lectures restored through actual Trash UI',(await get('api/bootstrap')).projects.length===4&&(await get('api/trash')).lectures.length===0);
 pass('No browser JS exceptions',errors.length===0);pass('Only local Trash mutations',writes.length===5&&writes.every(x=>x===url+'api/trash'));
 fs.writeFileSync(path.join(evidence,'browser-results.json'),JSON.stringify({checks,dialogs,writes,errors},null,2));
 }finally{if(ws)ws.close();if(edge)edge.kill();for(const p of pending.values())p.reject(Error('closing'));}})().catch(e=>{console.error(e.stack);process.exitCode=1;});
