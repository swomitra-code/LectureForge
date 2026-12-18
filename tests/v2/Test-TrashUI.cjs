'use strict';
const fs=require('fs'),path=require('path'),vm=require('vm'),assert=require('assert/strict');
class El {
 constructor(){this.children=[];this.dataset={};this.style={};this.attrs={};this.value='';this.open=false;}
 append(...nodes){this.children.push(...nodes)} replaceChildren(...nodes){this.children=nodes} setAttribute(k,v){this.attrs[k]=v}
 addEventListener(){} querySelectorAll(){return []} contains(){return false}
}
const elements=new Map(),$=id=>{if(!elements.has(id))elements.set(id,new El());return elements.get(id)};
let confirm=true,calls=[],j={id:'b'.repeat(16),slide:1,stage:'Avatar Ready',output_path:'local',provider_terminal:true,submission_intent:true,row:{},history:[]},p={id:'a'.repeat(12),name:'Test lecture',slides:1};
const ctx=vm.createContext({$,document:{createElement:()=>new El(),activeElement:null},project:p,projects:[p],stopped:false,offlineQA:false,setInterval(){},action:fn=>fn(),window:{confirm:()=>confirm},message(){},refresh:async()=>{},studioText:(id,t)=>{$(id).textContent=t},request:async(url,body)=>{
 calls.push({url,body});if(url.startsWith('/api/video-trash')){j.stage=body.operation==='trash'?'In Trash':'Avatar Ready';return {};}
 if(url==='/api/trash'&&!body)return {lectures:[p]};
 if(url==='/api/trash')return {};
 throw Error(url);
}});
const run=x=>vm.runInContext(x,ctx);
for(const f of ['avatars.js','library.js'])run(fs.readFileSync(path.resolve(__dirname,'../../studio/web',f),'utf8'));
ctx.j=j;
run('loadAvatarStatus=async()=>{};libraryUpdateActions=()=>{};librarySelected.add(project.id)');
(async()=>{
 let b=run('videoTrashButton(project.id,j)');assert.equal(b.textContent,'Move video to Trash');
 confirm=false;await b.onclick();assert.equal(calls.length,0);
 confirm=true;await b.onclick();assert.equal(calls[0].url,'/api/video-trash?id='+p.id);assert.equal(calls[0].body.operation,'trash');assert.equal(j.stage,'In Trash');
 b=run('videoTrashButton(project.id,j)');assert.equal(b.textContent,'Restore video');await b.onclick();assert.equal(calls[1].body.operation,'restore');
 confirm=false;await $('library-trash-selected').onclick();assert.equal(calls.length,2);
 confirm=true;await $('library-trash-selected').onclick();assert.equal(calls[2].body.operation,'trash');assert.equal(calls[2].body.id,p.id);
 await run('libraryLoadTrash()');assert.equal($('library-trash-list').children.length,1);
 const restore=$('library-trash-list').children[0].children[1];assert.equal(restore.textContent,'Restore');await restore.onclick();assert.equal(calls.filter(c=>c.body?.operation==='restore').length,2);
 console.log('PASS: video and lecture trash/restore buttons, cancellation, exact local API requests, no generation calls');
})().catch(e=>{console.error(e);process.exitCode=1});
