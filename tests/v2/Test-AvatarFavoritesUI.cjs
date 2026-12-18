'use strict';
const fs=require('fs'),path=require('path'),vm=require('vm'),assert=require('assert/strict');
class El{constructor(){this.children=[];this.attrs={};this.isConnected=true;} append(...n){this.children.push(...n)} replaceChildren(){this.children=[]} setAttribute(k,v){this.attrs[k]=v} }
const elements=new Map(),$=id=>{if(!elements.has(id))elements.set(id,new El());return elements.get(id)};
const selected='a'.repeat(32),other='b'.repeat(32),third='c'.repeat(32);
const looks=[{id:selected,name:'Current',selectable:true},{id:other,name:'Old name',selectable:true},{id:third,name:'Unavailable',selectable:false}];
let prefs={favorites:[],filter:'all'},calls=[];
const ctx=vm.createContext({$,document:{createElement:()=>new El()},setInterval:()=>{},project:{id:'lecture'},offlineQA:false,action:fn=>fn(),request:async(url,body)=>{calls.push(url);assert.equal(url,'/api/avatar-preferences');if(body.operation==='filter')prefs.filter=body.filter;else {prefs.favorites=prefs.favorites.filter(id=>id!==body.look_id);if(body.favorite)prefs.favorites.push(body.look_id)}return JSON.parse(JSON.stringify(prefs))},console});
vm.runInContext(fs.readFileSync(path.resolve(__dirname,'../../studio/web/selections.js'),'utf8'),ctx);
const render=()=>{ctx.data={looks,selected_id:selected,selected_name:'Current',preferences:JSON.parse(JSON.stringify(prefs))};vm.runInContext('avatarPickerProject=project.id;renderAvatarPicker(data)',ctx)};
const ids=()=>$('avatar-look-list').children.map(t=>t.attrs['data-look-id']);
const star=id=>$('avatar-look-list').children.find(t=>t.attrs['data-look-id']===id).children[1];
const filter=async value=>{$('avatar-view-filter').value=value;await $('avatar-view-filter').onchange()};
(async()=>{
 render();assert.deepEqual(ids(),[selected,other,third]);assert.equal($('avatar-view-filter').value,'all');
 await star(other).onclick();assert.equal(star(other).attrs['aria-pressed'],'true');
 await filter('favorites');assert.deepEqual(ids(),[selected,other]);assert.equal(star(selected).attrs['aria-pressed'],'false');
 looks[1].name='New name';render();assert.deepEqual(ids(),[selected,other]);assert.match(star(other).title,/New name/);
 await star(other).onclick();assert.deepEqual(ids(),[selected]);await star(selected).onclick();assert.equal(star(selected).attrs['aria-pressed'],'true');
 await star(selected).onclick();assert.deepEqual(ids(),[selected]);
 await filter('all');assert.deepEqual(ids(),[selected,other,third]);assert.equal(star(third).disabled,false);
 await star(third).onclick();await filter('favorites');assert.deepEqual(ids(),[selected,third]);
 assert.equal($('avatar-look-list').children[1].children[0].disabled,true);
 assert.ok(calls.every(url=>url==='/api/avatar-preferences'));
 console.log('PASS: star/unstar, All/Favorites, selected retained, rename stability, incompatible favorites do not unlock selection, only preference API called');
})().catch(e=>{console.error(e);process.exitCode=1});
