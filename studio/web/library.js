'use strict';
// Folders are a logical, versioned library catalog. The media/project directories never move.
let lectureLibrary={version:0,folders:[],assignments:[]},libraryView='',libraryOrganizing=false,librarySelected=new Set(),libraryBusy=false,libraryDialogAction=null;
function studioSetLibrary(state){
 lectureLibrary=state&&Array.isArray(state.folders)&&Array.isArray(state.assignments)?state:{version:0,folders:[],assignments:[]};
 if(libraryView!=='all'&&libraryView!=='unfiled'&&libraryView&&!lectureLibrary.folders.some(f=>f.id===libraryView))libraryView='';
}
function libraryFolder(id){return lectureLibrary.folders.find(f=>f.id===id);}
function libraryAssignment(id){return lectureLibrary.assignments.find(a=>a.project_id===id)?.folder_id||'';}
function libraryAncestors(id){const out=[],seen=new Set();while(id&&!seen.has(id)){seen.add(id);const f=libraryFolder(id);if(!f)break;out.unshift(f);id=f.parent;}return out;}
function libraryPath(id){return libraryAncestors(id).map(f=>f.name).join(' / ');}
function libraryProjectGroup(p){return libraryPath(libraryAssignment(p.id))||studioRead('lectureforge-group:'+p.id)||'';}
function libraryChildFolders(parent){return lectureLibrary.folders.filter(f=>f.parent===parent).sort((a,b)=>a.name.localeCompare(b.name));}
function libraryCount(id){return projects.filter(p=>libraryAncestors(libraryAssignment(p.id)).some(f=>f.id===id)).length;}
function libraryButton(label,fn,cls='secondary'){const b=document.createElement('button');b.type='button';b.className=cls;b.textContent=label;b.onclick=fn;return b;}
function libraryGo(id){libraryView=id;libraryOrganizing=false;librarySelected.clear();$('lecture-search').value='';studioRenderLibrary();}
function libraryOptions(select,selected=''){
 select.replaceChildren();const add=(label,value)=>{const o=document.createElement('option');o.value=value;o.textContent=label;select.append(o);};
 add('Unfiled','');function walk(parent,depth){for(const f of libraryChildFolders(parent)){add('  '.repeat(depth)+libraryPath(f.id),f.id);walk(f.id,depth+1);}}walk('',0);
 select.value=libraryFolder(selected)?selected:'';
}
function libraryUpdateActions(){const n=librarySelected.size;$('library-selected-count').textContent=n+' selected';$('library-move-selected').disabled=!n||libraryBusy;}
function studioRenderLibrary(){
 const term=$('lecture-search').value.trim().toLowerCase(),format=$('lecture-format-filter').value,sort=$('lecture-sort').value;
 const global=!!term||libraryView==='all',current=libraryFolder(libraryView),root=libraryView==='';
 const items=projects.filter(p=>{
  const match=[p.name,libraryProjectGroup(p)].join(' ').toLowerCase().includes(term)&&(format==='all'||(p.output_mode||studioCache(p.id).mode||'avatar')===format);
  return match&&(global||libraryAssignment(p.id)===(current?.id||''));
 });
 const sortGroup=p=>libraryProjectGroup(p)||'Unfiled';
 items.sort((a,b)=>sort==='course'?sortGroup(a).localeCompare(sortGroup(b))||a.name.localeCompare(b.name):sort==='name'?a.name.localeCompare(b.name):sort==='modified'?(Date.parse(b.modified_utc)||0)-(Date.parse(a.modified_utc)||0)||a.name.localeCompare(b.name):(Number(studioRead('lectureforge-recent:'+b.id))||0)-(Number(studioRead('lectureforge-recent:'+a.id))||0)||a.name.localeCompare(b.name));
 const crumbs=$('library-breadcrumb');crumbs.replaceChildren(libraryButton('Library',()=>libraryGo(''),'secondary quiet'));
 for(const f of libraryAncestors(current?.id||'')){const sep=document.createElement('span');sep.textContent='/';crumbs.append(sep,libraryButton(f.name,()=>libraryGo(f.id),'secondary quiet'));}
 if(!root&&!current){const sep=document.createElement('span');sep.textContent='/';crumbs.append(sep,document.createTextNode(libraryView==='all'?'All lectures':'Unfiled'));}
 $('library-all').setAttribute('aria-pressed',String(libraryView==='all'));$('library-unfiled').setAttribute('aria-pressed',String(libraryView==='unfiled'));
 $('library-new-folder').hidden=global||(!root&&!current);$('library-rename-folder').hidden=global||!current;
 $('library-delete-folder').hidden=global||!current; $('library-delete-folder').disabled=!!current&&(libraryChildFolders(current.id).length>0||lectureLibrary.assignments.some(a=>a.folder_id===current.id));
 $('library-delete-folder').title=$('library-delete-folder').disabled?'Only empty folders can be deleted':'Delete this empty folder';
 const folders=$('library-folders');folders.replaceChildren();if(!global&&(root||current)){
  for(const f of libraryChildFolders(current?.id||'')){const b=libraryButton('',()=>libraryGo(f.id),'secondary library-folder-card');b.dataset.folderId=f.id;const icon=document.createElement('span');icon.className='folder-icon';icon.setAttribute('aria-hidden','true');const title=document.createElement('strong');title.textContent=f.name;const meta=document.createElement('small');const count=libraryCount(f.id);meta.textContent=count+' '+(count===1?'lecture':'lectures');const text=document.createElement('div');text.append(title,meta);b.append(icon,text);folders.append(b);}
 }
 $('library-folder-section').hidden=!folders.children.length;
 studioText('library-list-title',term?'Search results — all lectures':libraryView==='all'?'All lectures':current?current.name+' · Lectures':lectureLibrary.folders.length?'Unfiled lectures':'Saved lectures');
 studioText('library-count',items.length+' of '+projects.length+' lectures');
 const valid=new Set(items.map(p=>p.id));for(const id of librarySelected)if(!valid.has(id))librarySelected.delete(id);
 $('library-organize').textContent=libraryOrganizing?'Done':'Organize lectures';$('library-organize').disabled=!items.length&&!libraryOrganizing;
 $('library-selection').hidden=!libraryOrganizing;libraryUpdateActions();
 const list=$('project-list');list.replaceChildren();
 let lastGroup=null;for(const p of items){
  if(sort==='course'&&(global||!lectureLibrary.folders.length)&&sortGroup(p)!==lastGroup){lastGroup=sortGroup(p);const heading=document.createElement('h3');heading.className='library-group-heading';heading.textContent=lastGroup;list.append(heading);}
  const b=document.createElement('button');b.type='button';b.className='secondary library-card';b.dataset.lectureId=p.id;studioDecorateProjectCard(b,p);b.onclick=()=>action(async()=>{const cache=studioCache(p.id);if(studioSteps.includes(cache.next))studioStore(studioStageKey(p.id),cache.next);studioProjectId=null;await openProject(p.id);});
  if(libraryOrganizing){const wrap=document.createElement('div');wrap.className='library-organize-card';const label=document.createElement('label');const input=document.createElement('input');input.type='checkbox';input.checked=librarySelected.has(p.id);input.setAttribute('aria-label','Select '+p.name);input.onchange=()=>{if(input.checked)librarySelected.add(p.id);else librarySelected.delete(p.id);libraryUpdateActions();};const text=document.createTextNode(' Select lecture');label.append(input,text);wrap.append(label,b);list.append(wrap);}else list.append(b);
 }
 if(!items.length){const empty=document.createElement('p');empty.className='muted';empty.textContent=term||format!=='all'?'No lectures match your search.':current?'No lectures directly in this folder.':projects.length?'No unfiled lectures.':'No saved lectures yet. Create a lecture from a PowerPoint.';list.append(empty);}
}
async function librarySave(operation){
 const state=await request('/api/library-folders',{...operation,version:lectureLibrary.version});
 studioSetLibrary(state);return state;
}
function libraryDialog(title,desc,actionSpec){
 if(libraryBusy)return;libraryDialogAction=actionSpec;studioText('library-dialog-title',title);studioText('library-dialog-description',desc);studioText('library-dialog-error','');
 $('library-name-label').hidden=!['create','rename'].includes(actionSpec.operation);
 $('library-destination-label').hidden=actionSpec.operation!=='move';
 $('library-folder-name').required=!$('library-name-label').hidden;$('library-folder-name').value=actionSpec.name||'';
 libraryOptions($('library-destination'),actionSpec.current||'');
 $('library-dialog-save').textContent={create:'Create folder',rename:'Rename folder',delete:'Delete empty folder',move:'Move lectures'}[actionSpec.operation];$('library-dialog').showModal();
 (actionSpec.operation==='move'?$('library-destination'):actionSpec.operation==='delete'?$('library-dialog-cancel'):$('library-folder-name')).focus();
}
$('library-dialog-cancel').onclick=()=>{if(!libraryBusy)$('library-dialog').close();};
$('library-dialog').addEventListener('cancel',e=>{if(libraryBusy)e.preventDefault();});
$('library-dialog-form').onsubmit=async e=>{
 e.preventDefault();if(libraryBusy||!libraryDialogAction)return;
 const op={...libraryDialogAction};if(op.operation==='create'||op.operation==='rename')op.name=$('library-folder-name').value;else if(op.operation==='move')op.folder_id=$('library-destination').value;
 delete op.current;libraryBusy=true;$('library-dialog-save').disabled=$('library-dialog-cancel').disabled=true;
 try{await librarySave(op);$('library-dialog').close();librarySelected.clear();libraryOrganizing=false;studioRenderLibrary();message(op.operation==='move'?'Lecture folder updated. Project files and media are unchanged.':'Folder saved.');}
 catch(e){studioText('library-dialog-error',e.message);}
 finally{libraryBusy=false;$('library-dialog-save').disabled=$('library-dialog-cancel').disabled=false;libraryUpdateActions();}
};
$('library-all').onclick=()=>libraryGo('all');$('library-unfiled').onclick=()=>libraryGo('unfiled');
$('library-new-folder').onclick=()=>libraryDialog('New folder','Create a folder inside '+(libraryPath(libraryView)||'your lecture library')+'.',{operation:'create',parent:libraryFolder(libraryView)?.id||''});
$('library-rename-folder').onclick=()=>{const f=libraryFolder(libraryView);if(f)libraryDialog('Rename folder','The lectures inside stay unchanged.',{operation:'rename',id:f.id,name:f.name});};
$('library-delete-folder').onclick=()=>{const f=libraryFolder(libraryView);if(f)libraryDialog('Delete empty folder','Only the empty folder will be removed.',{operation:'delete',id:f.id});};
$('library-organize').onclick=()=>{libraryOrganizing=!libraryOrganizing;librarySelected.clear();studioRenderLibrary();};
$('library-select-all').onclick=()=>{const ids=[...$('project-list').querySelectorAll('[data-lecture-id]')].map(b=>b.dataset.lectureId);const all=ids.every(id=>librarySelected.has(id));librarySelected=new Set(all?[]:ids);studioRenderLibrary();};
$('library-move-selected').onclick=()=>{if(librarySelected.size)libraryDialog('Move '+librarySelected.size+' '+(librarySelected.size===1?'lecture':'lectures'),'Choose a destination. Only the library organization changes.',{operation:'move',project_ids:[...librarySelected],current:libraryFolder(libraryView)?.id||''});};
for(const id of ['lecture-search','lecture-sort','lecture-format-filter'])$(id).addEventListener(id==='lecture-search'?'input':'change',studioRenderLibrary);
$('lecture-group').onclick=()=>{if(project)libraryDialog('Move lecture to folder','Choose a destination for '+project.name+'. Project files and approved media are unchanged.',{operation:'move',project_ids:[project.id],current:libraryAssignment(project.id)});};
function studioPrepareNewFolder(){libraryOptions($('new-lecture-folder'),libraryFolder(libraryView)?.id||'');}
async function studioAssignNewLecture(p){const folder_id=$('new-lecture-folder').value;if(folder_id)await librarySave({operation:'move',project_ids:[p.id],folder_id});}
