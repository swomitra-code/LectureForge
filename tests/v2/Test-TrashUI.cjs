'use strict';
const fs=require('fs'),path=require('path'),vm=require('vm'),assert=require('assert/strict');
class El {
 constructor(){this.children=[];this.dataset={};this.style={};this.attrs={};this.value='';this.open=false;this.disabled=false;}
 append(...nodes){this.children.push(...nodes)} replaceChildren(...nodes){this.children=nodes} setAttribute(k,v){this.attrs[k]=v}
 addEventListener(){} querySelectorAll(){return []} contains(){return false}
}
const elements=new Map(),$=id=>{if(!elements.has(id))elements.set(id,new El());return elements.get(id)};
let confirm=true,confirmations=[],calls=[],messages=[],blocked=null,refreshFailure=false;
let j={id:'b'.repeat(16),slide:1,stage:'Avatar Ready',output_path:'local',provider_terminal:true,submission_intent:true,row:{},history:[]};
const a={id:'a'.repeat(12),name:'Test lecture A',slides:1},b={id:'b'.repeat(12),name:'Test lecture B',slides:1},c={id:'c'.repeat(12),name:'Test lecture C',slides:1};
const active=new Map([a,b,c].map(p=>[p.id,p])),trash=new Map();
const ctx=vm.createContext({$,document:{createElement:()=>new El(),activeElement:null},project:a,projects:[a,b,c],stopped:false,offlineQA:false,setInterval(){},action:fn=>fn(),window:{confirm:t=>{confirmations.push(t);return confirm}},message:(text,error=false)=>messages.push({text,error}),refresh:async()=>{if(refreshFailure)throw Error('offline');ctx.projects=[...active.values()]},studioText:(id,t)=>{$(id).textContent=t},request:async(url,body)=>{
 calls.push({url,body});if(url.startsWith('/api/video-trash')){j.stage=body.operation==='trash'?'In Trash':'Avatar Ready';return {};}
 if(url==='/api/trash'&&!body)return {lectures:[...trash.values()]};
 if(url==='/api/trash'&&body.operation==='trash'){
  assert.equal(body.confirm,true);if(body.id===blocked)throw Error('Assembly is active.');
  trash.set(body.id,active.get(body.id));active.delete(body.id);return {trashed:true,id:body.id};
 }
 if(url==='/api/trash'&&body.operation==='restore'){active.set(body.id,trash.get(body.id));trash.delete(body.id);return {restored:true};}
 throw Error(url);
}});
const run=x=>vm.runInContext(x,ctx);
for(const f of ['avatars.js','library.js'])run(fs.readFileSync(path.resolve(__dirname,'../../studio/web',f),'utf8'));
ctx.j=j;
run('loadAvatarStatus=async()=>{};libraryUpdateActions()');
const click=()=> $('library-trash-selected').onclick();
const selection=(ids)=>{ctx.ids=ids;run('librarySelected=new Set(ids);libraryUpdateActions()');};
const selected=()=>Array.from(run('[...librarySelected]'));
(async()=>{
 assert.equal($('library-trash-selected').disabled,true);
 let video=run('videoTrashButton(project.id,j)');assert.equal(video.textContent,'Move video to Trash');
 confirm=false;await video.onclick();assert.equal(calls.length,0);
 confirm=true;await video.onclick();assert.equal(calls[0].url,'/api/video-trash?id='+a.id);assert.equal(j.stage,'In Trash');
 video=run('videoTrashButton(project.id,j)');assert.equal(video.textContent,'Restore video');await video.onclick();assert.equal(calls[1].body.operation,'restore');
 selection([a.id]);assert.equal($('library-trash-selected').disabled,false);
 confirm=false;await click();assert.equal(calls.length,2);assert.match(confirmations.at(-1),/restore it later/);
 selection([a.id,b.id,c.id]);assert.equal($('library-trash-selected').disabled,false);
 confirm=false;await click();assert.equal(calls.length,2);assert.equal(confirmations.at(-1),'Move 3 lectures to Trash? You can restore them later.');
 confirm=true;blocked=b.id;await click();
 assert.deepEqual(calls.slice(2).map(x=>x.body.id),[a.id,b.id,c.id]);
 assert.deepEqual([...trash.keys()],[a.id,c.id]);assert.deepEqual([...active.keys()],[b.id]);
 assert.deepEqual(selected(),[b.id]);assert.equal($('library-trash-selected').disabled,false);
 assert.equal(messages.at(-1).error,true);assert.match(messages.at(-1).text,/2 lectures moved to Trash.*1 lecture not confirmed moved.*Test lecture B.*Assembly is active/);
 blocked=null;await click();assert.equal(trash.size,3);assert.equal(selected().length,0);assert.equal($('library-trash-selected').disabled,true);assert.equal(messages.at(-1).text,'1 lecture moved to Trash.');
 await run('libraryLoadTrash()');assert.equal($('library-trash-list').children.length,3);
 for(const row of [...$('library-trash-list').children])await row.children[1].onclick();
 assert.equal(trash.size,0);assert.equal(active.size,3);assert.equal(calls.filter(x=>x.body?.operation==='restore').length,4);
 selection([a.id,b.id]);refreshFailure=true;await click();assert.equal(trash.size,2);assert.match(messages.at(-1).text,/2 lectures moved to Trash.*Refresh failed/);assert.equal(run('libraryBusy'),false);
 selection([c.id]);refreshFailure=false;run('libraryBusy=true;libraryUpdateActions()');assert.equal($('library-trash-selected').disabled,true);const prior=calls.length;await click();assert.equal(calls.length,prior);
 console.log('PASS: zero/single/multi selection, cancel, exact request IDs, partial failure and retry, restoration, refresh failure, busy guard, video regression');
})().catch(e=>{console.error(e);process.exitCode=1});
