const $=id=>document.getElementById(id);
const node=(tag,text,cls)=>{const el=document.createElement(tag);el.textContent=text;if(cls)el.className=cls;return el;};
export function createPatientAdmin({api,context,perform,say,onChanged}){
 let editing=null,archiving=null,archivePage=1,generation=0;
 const valid=(ticket,user)=>ticket===generation&&context().account?.user_id===user;
 function reset(){generation++;editing=archiving=null;archivePage=1;for(const id of ['patient-edit-dialog','patient-archive-dialog'])if($(id).open)$(id).close();$('patient-edit-form').reset();$('patient-archive-form').reset();$('archived-patients').replaceChildren();$('patient-archives').hidden=true;}
 function actions(card,row){
  if(!row.is_owner||context().account?.profile_role!=='family')return;
  const edit=node('button','Editar ficha','secondary');edit.type='button';edit.addEventListener('click',()=>perform(async()=>{
   const ticket=generation,user=context().account?.user_id,details=await api.patient(row.patient_id);if(!valid(ticket,user))return;
   editing={id:row.patient_id,version:details.version,user,ticket};const form=$('patient-edit-form');form.elements.full_name.value=details.full_name;form.elements.birth_date.value=details.birth_date;form.elements.notes.value=details.notes||'';$('patient-edit-dialog').showModal();
  }));
  const archive=node('button','Archivar ficha','secondary');archive.type='button';archive.addEventListener('click',()=>{if(context().busy)return;archiving={...row,user:context().account.user_id,ticket:generation};$('patient-archive-form').reset();$('patient-archive-description').textContent=`Archivarás la ficha de ${row.full_name}. Saldrá de los círculos activos y se suspenderá el acceso a sus registros. El historial se conserva y podrás restaurarla.`;$('patient-archive-dialog').showModal();});
  const box=node('div','','record-actions');box.append(edit,archive);card.append(box);
 }
 async function archives(){
  const ticket=generation,user=context().account?.user_id;const data=await api.archivedPatients(archivePage);if(!valid(ticket,user))return;
  if(!data.items.length&&archivePage>1){archivePage--;return archives();}
  $('archived-patients').replaceChildren();$('patient-archives').hidden=false;$('archives-page').textContent='Página '+archivePage;$('archives-previous').disabled=archivePage<=1;$('archives-next').disabled=data.items.length<20;
  for(const row of data.items){const card=node('article','','patient-card');card.append(node('strong',row.full_name),node('p','Archivada · historial conservado'));const button=node('button','Restaurar ficha','secondary');button.type='button';button.addEventListener('click',()=>perform(async()=>{await api.restorePatient(row.patient_id,row.version);await onChanged();await archives();say('Ficha restaurada. Puedes seleccionarla y crear nuevas invitaciones.');}));card.append(button);$('archived-patients').append(card);}
  if(!data.items.length)$('archived-patients').textContent='No tienes fichas archivadas.';
 }
 $('patient-edit-form').addEventListener('submit',event=>{event.preventDefault();perform(async()=>{
  const chosen=editing;if(!chosen||!valid(chosen.ticket,chosen.user))throw new Error('La cuenta cambió. Abre nuevamente la ficha.');
  const body=Object.fromEntries(new FormData(event.target));await api.updatePatient(chosen.id,{...body,version:chosen.version});if(!valid(chosen.ticket,chosen.user))return;
  $('patient-edit-dialog').close();editing=null;event.target.reset();await onChanged();say('Ficha corregida y guardada.');
 },'Guardando corrección de ficha…');});
 $('patient-archive-form').addEventListener('submit',event=>{event.preventDefault();perform(async()=>{
  const chosen=archiving;if(!chosen||!valid(chosen.ticket,chosen.user))throw new Error('La cuenta cambió. Vuelve a abrir la ficha.');
  await api.archivePatient(chosen.patient_id,chosen.version);if(!valid(chosen.ticket,chosen.user))return;
  $('patient-archive-dialog').close();archiving=null;await onChanged({archivedId:chosen.patient_id});say('Ficha archivada. Su historial se conserva en Fichas archivadas.');
 },'Archivando ficha…');});
 for(const id of ['patient-edit','patient-archive'])$(id+'-cancel').addEventListener('click',()=>$(id+'-dialog').close());
 $('show-archives').addEventListener('click',()=>perform(archives,'Consultando fichas archivadas…'));
 for(const [id,delta]of [['archives-previous',-1],['archives-next',1]])$(id).addEventListener('click',()=>perform(async()=>{archivePage=Math.max(1,archivePage+delta);await archives();}));
 return {actions,reset};
}
