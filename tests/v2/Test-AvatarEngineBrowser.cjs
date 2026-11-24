// Isolated real Edge regression: shipped scripts, mocked local API, no provider transport.
const assert=require('node:assert/strict'),fs=require('node:fs'),path=require('node:path'),http=require('node:http'),{spawn}=require('node:child_process');
const repo=path.resolve(__dirname,'../..'),web=path.join(repo,'studio/web');
fs.mkdirSync(path.join(repo,'work'),{recursive:true});
const profile=fs.mkdtempSync(path.join(repo,'work/engine-browser-'));
const cost={minimum_usd:.1,maximum_usd:.165};
const stages=['Queued','HeyGen Processing','Avatar Ready','Exception','Authorized'];
const jobs=stages.map((stage,i)=>({id:String(i+1),slide:i+1,stage,engine:i===2?null:{type:'avatar_iv'},cost_estimate:i===2?{minimum_usd:0,maximum_usd:0}:cost,row:{narration:{},reusable_avatar:i===2?{id:'verified'}:null},history:[],provider_status:i===3?'failed':null}));
const original=JSON.stringify(jobs),calls=[];
const ids=['avatar-jobs','avatar-dashboard','avatar-summary','pause-avatars','selection-summary','review-panel','confirm-replacement','replacement-summary','replacement-purpose','replacement-confirmation','cancel-replacement','review-selections','review-production','authorize-preview','confirm-avatars','cancel-confirmation'];
const html=`<html><body>${ids.map(id=>`<${id.includes('confirm')||id==='pause-avatars'?'button':'div'} id="${id}" ${id==='replacement-confirmation'?'hidden':''}></${id.includes('confirm')||id==='pause-avatars'?'button':'div'}>`).join('')}<script>
let project={id:'fixture'},stopped=false;const $=id=>document.getElementById(id);const action=fn=>fn();function message(m){window.lastMessage=m;}
async function request(url,body){const r=await fetch(url,{method:body?'POST':'GET',headers:{'Content-Type':'application/json'},body:body?JSON.stringify(body):undefined});return r.json();}
</script><script src="/selections.js"></script><script src="/avatars.js"></script></body></html>`;
const server=http.createServer((req,res)=>{calls.push({url:req.url,method:req.method});res.setHeader('Content-Type',req.url.endsWith('.js')?'text/javascript':'application/json');if(req.url==='/'){res.setHeader('Content-Type','text/html');res.end(html);}else if(req.url.endsWith('.js'))res.end(fs.readFileSync(path.join(web,req.url.slice(1))));else if(req.url.startsWith('/api/avatar-status'))res.end(JSON.stringify({authorized:5,authorization:'fixture',jobs,ready:1,queued:1,exceptions:1,provider_processing:1}));else if(req.url.startsWith('/api/avatar-replacement'))res.end(JSON.stringify({job:'4',slide:4,title:'Four',selected_take:1,engine:{type:'avatar_iii'},cost_estimate:cost,expected_new_provider_jobs:1,reusable_avatars:0,selection_binding:'fixture'}));else{res.statusCode=500;res.end('{}');}});
let edge,ws,seq=0;const pending=new Map(),network=[];const sleep=ms=>new Promise(r=>setTimeout(r,ms));
function command(method,params={}){return new Promise((resolve,reject)=>{const id=++seq;const timer=setTimeout(()=>reject(Error(method+' timeout')),10000);pending.set(id,{resolve:r=>{clearTimeout(timer);resolve(r)},reject});ws.send(JSON.stringify({id,method,params}));});}
async function evaluate(expression){const r=await command('Runtime.evaluate',{expression,awaitPromise:true,returnByValue:true});if(r.exceptionDetails)throw Error(JSON.stringify(r.exceptionDetails));return r.result.value;}
(async()=>{try{
 await new Promise(r=>server.listen(0,'127.0.0.1',r));const port=server.address().port,debug=19387;
 edge=spawn('C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe',['--headless=new','--no-first-run','--disable-background-networking','--disable-sync','--remote-debugging-port='+debug,'--user-data-dir='+profile,'about:blank'],{windowsHide:true,stdio:['ignore','ignore','pipe']});
 let edgeError='';edge.stderr.on('data',d=>edgeError+=d);
 let target;for(let i=0;i<60;i++){try{target=(await(await fetch(`http://127.0.0.1:${debug}/json`)).json()).find(t=>t.type==='page');if(target)break;}catch{}await sleep(150);}assert.ok(target,'Edge startup: '+edgeError);
 ws=new WebSocket(target.webSocketDebuggerUrl);await new Promise((r,j)=>{ws.onopen=r;ws.onerror=j;});ws.onmessage=e=>{const r=JSON.parse(e.data);if(r.id&&pending.has(r.id)){const p=pending.get(r.id);pending.delete(r.id);r.error?p.reject(Error(r.error.message)):p.resolve(r.result);}if(r.method==='Network.requestWillBeSent')network.push(r.params.request);};
 await command('Network.enable');await command('Network.setBlockedURLs',{urls:['*://*.heygen.com/*','*://*.elevenlabs.io/*']});
 await command('Page.navigate',{url:`http://127.0.0.1:${port}/`});
 for(let i=0;i<60;i++){if(await evaluate("typeof loadAvatarStatus==='function'"))break;await sleep(100);}
 await evaluate('loadAvatarStatus()');
 const cards=await evaluate("[...document.querySelectorAll('#avatar-jobs article')].map(x=>({text:x.textContent,engine:x.querySelector('.avatar-engine').textContent,visible:x.querySelector('.avatar-engine').getBoundingClientRect().height>0,open:x.querySelector('details').open,cost:x.querySelector('.avatar-cost').textContent}))");
 assert.equal(cards.length,5);cards.forEach((c,i)=>{assert.ok(c.visible&&!c.open);assert.ok(c.text.includes(stages[i]));assert.match(c.engine,i===0?/Intended selection engine: Avatar IV/:i===3?/Intended replacement engine: Avatar III/:/Intended selection engine: Avatar III/);});
 assert.match(cards[1].engine,/Recorded job engine: Avatar IV/);assert.match(cards[2].engine,/Recorded job engine: Unknown/);assert.match(cards[2].cost,/\$0.0000.*verified reusable asset/);assert.match(cards[0].cost,/\$0.1000 to \$0.1650/);
 await evaluate("[...document.querySelectorAll('#avatar-jobs button')].find(b=>b.textContent==='Authorize Replacement Generation').onclick()");
 assert.equal(await evaluate("$('replacement-confirmation').hidden"),false);
 const preview=await evaluate("$('replacement-summary').textContent");assert.match(preview,/Recorded job engine: Avatar IV.*Replacement engine: Avatar III.*\$0.1000 to \$0.1650/);
 assert.equal(calls.filter(c=>c.method==='POST').length,0);
 await evaluate("$('cancel-replacement').onclick()");assert.equal(calls.filter(c=>c.method==='POST').length,0);
 await evaluate("[...document.querySelectorAll('#avatar-jobs button')].find(b=>b.textContent==='Authorize Replacement Generation').onclick()");
 await evaluate("Promise.all([$('confirm-replacement').onclick(),$('confirm-replacement').onclick()])");assert.equal(calls.filter(c=>c.method==='POST').length,1);
 await evaluate('loadAvatarStatus()');assert.match(await evaluate("document.querySelectorAll('.avatar-engine')[3].textContent"),/Recorded job engine: Avatar IV/);
 assert.equal(JSON.stringify(jobs),original);assert.ok(network.every(r=>!r.url.includes('heygen.com')&&!r.url.includes('elevenlabs.io')));
 console.log('PASS: real Edge five status panels; persistent actual/intended engines; unknown history; zero-cost reuse; priced replacement preview/cancel/explicit double-click-safe confirmation; unchanged jobs; no provider requests');
 }finally{if(ws){await command('Browser.close').catch(()=>{});ws.close();}if(edge)edge.kill();server.close();}})().catch(e=>{console.error(e);process.exitCode=1;});
