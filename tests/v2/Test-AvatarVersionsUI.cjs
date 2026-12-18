'use strict';
const fs=require('fs'),path=require('path'),vm=require('vm'),assert=require('assert/strict');
class El {constructor(tag='div'){this.tag=tag;this.children=[];this.attrs={};this.isConnected=true;this.open=false;} append(...nodes){this.children.push(...nodes)} replaceChildren(){this.children=[]} setAttribute(k,v){this.attrs[k]=v} remove(){this.isConnected=false}}
const elements=new Map(),$=id=>{if(!elements.has(id))elements.set(id,new El());return elements.get(id)};
const calls=[],messages=[];
const old={id:'old',version:2,preset:{avatar:{id:'aaa',name:'Original'}}};
const newProject={id:'new',version:1};
const looks=[{id:'aaa',name:'Original',group_name:'Renamed identity',type:'digital_twin',selectable:true},{id:'bbb',name:'Original -- 2',group_name:'Renamed New Identity',type:'digital_twin',selectable:true},{id:'ccc',name:'Unavailable',selectable:false}];
const data={locked:true,looks,selected_id:'aaa',selected_name:'Original',group_names_synced:true};
const ctx=vm.createContext({$,document:{createElement:t=>new El(t)},setInterval:()=>{},project:old,offlineQA:false,console,action:fn=>fn(),confirm:t=>{messages.push(t);return true},studioText:(id,text)=>{$(id).textContent=text},save:async()=>{},request:async(url,body)=>{calls.push({url,body});if(url.includes('avatar-version'))return newProject;if(url.includes('avatar-choice'))return {...old,version:3};if(url.includes('avatar-looks'))return {...data,locked:false,selected_id:'bbb'};throw Error(url)},refresh:async()=>{},openProject:async(id)=>{assert.equal(id,'new');ctx.project=newProject},studioNavigate:x=>{assert.equal(x,'avatars')},renderProject:p=>{ctx.project=p},message:t=>messages.push(t)});
vm.runInContext(fs.readFileSync(path.resolve(__dirname,'../../studio/web/selections.js'),'utf8'),ctx);
ctx.current=data;vm.runInContext('avatarPickerProject=project.id;renderAvatarPicker(current)',ctx);
let cards=$('avatar-look-list').children.map(tile=>tile.children[0]);
assert.equal(cards[0].disabled,true);assert.equal(cards[1].disabled,false);assert.equal(cards[2].disabled,true);
assert.equal(cards[1].children[0].textContent,'Renamed New Identity · Original -- 2');
assert.equal($('studio-avatar-name').textContent,'Selected avatar: Renamed identity · Original');
assert.match($('avatar-look-status').textContent,/existing|protected/i);
(async()=>{await cards[1].onclick();assert.equal(calls[0].url,'/api/avatar-version?id=old');assert.equal(calls[0].body.confirm,true);assert.equal(ctx.project.id,'new');assert.ok(messages.some(m=>m.includes('Original lecture preserved')));
 assert.ok(!calls.some(c=>c.url.includes('avatar-authorize')));
 // Refresh while unlocked uses the normal selector, not a fork.
 ctx.project=old;ctx.current={...data,locked:false};calls.length=0;
 vm.runInContext('avatarPickerProject=project.id;renderAvatarPicker(current)',ctx);
 cards=$('avatar-look-list').children.map(tile=>tile.children[0]);await cards[1].onclick();
 assert.equal(calls[0].url,'/api/avatar-choice?id=old');
 console.log('PASS: current group names and old look labels rendered, only incompatible/current cards blocked, authorized lecture forks, unlocked lecture changes directly, no generation submitted');
})().catch(e=>{console.error(e);process.exitCode=1});
