// Run on disposable offline QA with an empty folder catalog; leaves fixture folders for the browser test.
const assert=require('node:assert/strict'),fs=require('node:fs'),path=require('node:path'),crypto=require('node:crypto');
const base='http://127.0.0.1:8871',root=process.env.LOCALAPPDATA+'/LectureForge-UI-QA',checks=[];
const pass=(x)=>{checks.push(x);console.log('PASS '+x)};
function inventory(dir){return Object.fromEntries(fs.readdirSync(dir,{recursive:true,withFileTypes:true}).filter(e=>e.isFile()).map(e=>{const f=path.join(e.parentPath||e.path,e.name);return [path.relative(dir,f),crypto.createHash('sha256').update(fs.readFileSync(f)).digest('hex')]}));}
(async()=>{
 const productionBefore=await(await fetch('http://127.0.0.1:8770/api/health')).json();const boot=await(await fetch(base+'/api/bootstrap')).json();assert.equal(boot.offline_qa,true);assert.equal(boot.library.version,0);assert.equal(boot.library.folders.length,0);const before=inventory(root+'/Projects');let s=boot.library;
 async function send(op,version=s.version){const r=await fetch(base+'/api/library-folders',{method:'POST',headers:{'X-LF-Token':boot.token,'Content-Type':'application/json'},body:JSON.stringify({...op,version})});const d=await r.json();return {r,d};}
 async function ok(op){const {r,d}=await send(op);assert.ok(r.ok,JSON.stringify(d));assert.equal(d.version,s.version+1);s=d;return d;}
 async function reject(op,version=s.version){const old=JSON.stringify(s);const {r,d}=await send(op,version);assert.equal(r.ok,false,JSON.stringify(d));const live=(await(await fetch(base+'/api/bootstrap')).json()).library;assert.equal(JSON.stringify(live),old);}
 const id=boot.projects[0].id,id2=boot.projects[1].id;
 await ok({operation:'create',parent:'',name:'Hydrogen H2Skills'});const course=s.folders[0].id;pass('create root folder');
 await reject({operation:'create',parent:'',name:'hydrogen h2skills'});pass('case-insensitive duplicate rejected');
 await reject({operation:'create',parent:'',name:'a/b'});await reject({operation:'create',parent:'notreal',name:'Other'});pass('invalid labels and parent rejected');
 await ok({operation:'create',parent:course,name:'Module 1'});const child=s.folders.find(f=>f.parent===course).id;pass('nested module created');
 await ok({operation:'move',project_ids:[id,id2],folder_id:child});assert.equal(s.assignments.length,2);pass('bulk move saved');
 await reject({operation:'move',project_ids:[id,'deadbeefdead'],folder_id:course});pass('invalid project causes atomic rejection');
 await reject({operation:'delete',id:course});await reject({operation:'delete',id:child});pass('nonempty and parent deletion blocked');
 await reject({operation:'rename',id:course,name:'Bad stale'},s.version-1);pass('stale update blocked');
 await ok({operation:'rename',id:child,name:'Module 1 — Safety'});assert.equal(s.assignments.length,2);pass('rename preserves assignments');
 await ok({operation:'move',project_ids:[id2],folder_id:''});assert.equal(s.assignments.length,1);pass('move to Unfiled');
 await ok({operation:'create',parent:course,name:'Unused'});const empty=s.folders.find(f=>f.name==='Unused').id;
 await ok({operation:'delete',id:empty});assert.ok(!s.folders.some(f=>f.id===empty));pass('empty folder deletion');
 const fresh=(await(await fetch(base+'/api/bootstrap')).json()).library;assert.deepEqual(fresh,s);pass('catalog persisted via fresh session');
 assert.deepEqual(inventory(root+'/Projects'),before);pass('all '+Object.keys(before).length+' QA project files byte-identical');
 const p=await(await fetch('http://127.0.0.1:8770/api/health')).json();assert.equal(p.instance,productionBefore.instance);pass('production instance unchanged');
 fs.writeFileSync('C:/LF-Folders-QA-API.json',JSON.stringify({checks,state:s},null,2));
})().catch(e=>{console.error(e.stack);process.exitCode=1});
