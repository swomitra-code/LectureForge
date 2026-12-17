// Real isolated QA HTTP + Edge. Only folder metadata is mutated.
const assert=require('node:assert/strict'),fs=require('node:fs'),path=require('node:path'),os=require('node:os'),{spawn}=require('node:child_process');
const url='http://127.0.0.1:8871/',evidence=process.argv[2]||'C:/LF-Folders-Visual-QA';fs.mkdirSync(evidence,{recursive:true});
const profile=fs.mkdtempSync(path.join(os.tmpdir(),'lf-folders-qa-')),sleep=ms=>new Promise(r=>setTimeout(r,ms));
let edge,ws,seq=0,pending=new Map(),errors=[],writes=[],checks=[];
function command(method,params={}){return new Promise((resolve,reject)=>{const id=++seq,timer=setTimeout(()=>{pending.delete(id);reject(Error('CDP timeout '+method));},10000);pending.set(id,{resolve:v=>{clearTimeout(timer);resolve(v)},reject:e=>{clearTimeout(timer);reject(e)}});ws.send(JSON.stringify({id,method,params}));});}
async function evaluate(expression){const r=await command('Runtime.evaluate',{expression,awaitPromise:true,returnByValue:true});if(r.exceptionDetails)throw Error(JSON.stringify(r.exceptionDetails));return r.result.value;}
async function until(expression){for(let i=0;i<180;i++){try{if(await evaluate(expression))return;}catch{}await sleep(150);}throw Error('Timeout '+expression);}
const pass=(label,test=true)=>{assert.ok(test,label);checks.push(label);console.log('PASS: '+label);};
const click=sel=>evaluate('document.querySelector('+JSON.stringify(sel)+').click()');
const fill=(sel,value)=>evaluate('(()=>{let el=document.querySelector('+JSON.stringify(sel)+');el.value='+JSON.stringify(value)+';el.dispatchEvent(new Event("input",{bubbles:true}));el.dispatchEvent(new Event("change",{bubbles:true}));})()');
(async()=>{try{
 const boot=await(await fetch(url+'api/bootstrap')).json();assert.equal(boot.offline_qa,true);
 const first=boot.projects[0].id,second=boot.projects[1].id;
 const startFolder=boot.library.folders.find(f=>f.name==='Hydrogen H2Skills'),module=boot.library.folders.find(f=>f.parent===startFolder.id);
 edge=spawn('C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe',['--headless=new','--disable-gpu','--no-first-run','--disable-background-networking','--disable-sync','--remote-debugging-port=0','--user-data-dir='+profile,'about:blank'],{stdio:'ignore'});
 let port;for(let i=0;i<80;i++){try{port=Number(fs.readFileSync(path.join(profile,'DevToolsActivePort'),'utf8').split(/\r?\n/)[0]);if(port)break;}catch{}await sleep(100);}assert.ok(port);
 const target=(await(await fetch('http://127.0.0.1:'+port+'/json')).json()).find(t=>t.type==='page');
 ws=new WebSocket(target.webSocketDebuggerUrl);await new Promise((resolve,reject)=>{ws.onopen=resolve;ws.onerror=reject;});
 ws.onmessage=e=>{const m=JSON.parse(e.data);if(m.id&&pending.has(m.id)){const p=pending.get(m.id);pending.delete(m.id);m.error?p.reject(Error(m.error.message)):p.resolve(m.result);}else if(m.method==='Runtime.exceptionThrown')errors.push(m.params.exceptionDetails.text);else if(m.method==='Network.requestWillBeSent'&&m.params.request.method!=='GET'&&m.params.request.url.startsWith(url))writes.push(m.params.request.url);};
 await command('Runtime.enable');await command('Page.enable');await command('Network.enable');await command('Emulation.setDeviceMetricsOverride',{width:1400,height:1000,deviceScaleFactor:1,mobile:false});await command('Page.navigate',{url});
 const shot=async(name)=>{await sleep(250);const data=await command('Page.captureScreenshot',{format:'png'});fs.writeFileSync(path.join(evidence,name+'.png'),Buffer.from(data.data,'base64'));};
 await until('document.querySelectorAll(".library-folder-card").length>=1&&document.getElementById("library-count").textContent==="2 of 3 lectures"');
 pass('Root shows course folders and unfiled lectures');await shot('01-root');
 await click('[data-folder-id="'+startFolder.id+'"]');await until('document.querySelectorAll(".library-folder-card").length===1');pass('Course opens module subfolders');
 await click('[data-folder-id="'+module.id+'"]');await until('document.querySelectorAll("[data-lecture-id]").length===1');pass('Module opens correct saved lecture',await evaluate('document.querySelector("[data-lecture-id]").dataset.lectureId==='+JSON.stringify(first)));await shot('02-module');
 await click('#new');pass('New lecture defaults to the current module',await evaluate('document.getElementById("new-lecture-folder").value==='+JSON.stringify(module.id)));await click('#cancel-new');
 await click('#library-rename-folder');await fill('#library-folder-name','Module 1 - Safety and Design');await click('#library-dialog-save');await until('!document.getElementById("library-dialog").open&&document.getElementById("library-list-title").textContent.includes("Safety and Design")');pass('Rename via visible folder dialog');
 await click('#library-all');await until('document.querySelectorAll("[data-lecture-id]").length===3');pass('All lectures is independent of folder');
 await click('#library-unfiled');await until('document.querySelectorAll("[data-lecture-id]").length===2');pass('Unfiled shows only unassigned projects');
 await click('#library-organize');await click('#library-select-all');pass('Select all visible unfiled lectures',await evaluate('document.getElementById("library-selected-count").textContent==="2 selected"'));
 await click('#library-move-selected');await fill('#library-destination',module.id);await shot('03-bulk-move');await click('#library-dialog-save');await until('!document.getElementById("library-dialog").open&&document.querySelectorAll("[data-lecture-id]").length===0');pass('Bulk move through browser persisted');
 await click('#library-all');await fill('#lecture-search',boot.projects[1].name);await until('document.querySelectorAll("[data-lecture-id]").length===1');pass('Search reaches lecture in a subfolder',await evaluate('document.querySelector("[data-lecture-id]").dataset.lectureId==='+JSON.stringify(second)));
 await fill('#lecture-search','');await click('#library-breadcrumb button');await click('#library-new-folder');await fill('#library-folder-name','QA Empty');await click('#library-dialog-save');await until('!document.getElementById("library-dialog").open&&document.querySelectorAll(".library-folder-card").length===2');
 const catalog=(await(await fetch(url+'api/bootstrap')).json()).library;const empty=catalog.folders.find(f=>f.name==='QA Empty');assert.ok(empty);pass('Create folder through UI');
 await click('[data-folder-id="'+empty.id+'"]');await click('#library-delete-folder');await click('#library-dialog-save');await until('!document.getElementById("library-dialog").open&&document.querySelectorAll(".library-folder-card").length===1');pass('Remove empty folder returns to root');
 await click('[data-folder-id="'+startFolder.id+'"]');await click('[data-folder-id="'+module.id+'"]');await until('document.querySelectorAll("[data-lecture-id]").length===3');pass('All moved lectures remain accessible');
 await command('Emulation.setDeviceMetricsOverride',{width:390,height:844,deviceScaleFactor:1,mobile:true});await shot('04-module-narrow');pass('Narrow layout has no horizontal overflow',await evaluate('document.documentElement.scrollWidth<=window.innerWidth+1'));
 await command('Page.reload');await until('document.querySelectorAll(".library-folder-card").length===1');await click('[data-folder-id="'+startFolder.id+'"]');await click('[data-folder-id="'+module.id+'"]');await until('document.querySelectorAll("[data-lecture-id]").length===3');pass('Folders and moves persist after reload');
 assert.deepEqual(errors,[]);assert.ok(writes.every(x=>x===url+'api/library-folders'),JSON.stringify(writes));pass('Only folder metadata writes and no JS exceptions');
 fs.writeFileSync(path.join(evidence,'results.json'),JSON.stringify({checks,writes,errors},null,2));
 }finally{if(ws)ws.close();if(edge)edge.kill();for(const p of pending.values())p.reject(Error('closing'));}})().catch(e=>{console.error(e.stack);process.exitCode=1;});
