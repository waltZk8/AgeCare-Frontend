const $=id=>document.getElementById(id);
function today(){const parts=new Intl.DateTimeFormat('en-CA',{timeZone:'America/Santiago',year:'numeric',month:'2-digit',day:'2-digit'}).formatToParts(new Date());const get=type=>parts.find(p=>p.type===type).value;return `${get('year')}-${get('month')}-${get('day')}`;}
const element=(tag,text,className)=>{const node=document.createElement(tag);node.textContent=text;if(className)node.className=className;return node;};

export function createRoutineUI({api,context,perform,say,onError}){
  let active=false,epoch=0,requestVersion=0,page=1,timer=null,editing=null,retry=null,chosen=null,canEdit=false,lastSnapshot='';
  const identity=()=>`${context().account?.user_id||''}/${context().record?.patient_id||''}`;
  const valid=(ticket,key)=>active && ticket===epoch && key===identity();
  const failed=error=>{if(error.status===404)say('La rutina todavía no está disponible en el servidor o la actividad dejó de existir.',true);else onError(error);};
  function clear(){
    epoch++;requestVersion++;page=1;editing=null;retry=null;chosen=null;canEdit=false;lastSnapshot='';
    $('routine-form').reset();$('routine-list').replaceChildren();$('routine-add').hidden=true;$('routine-page').textContent='';
    for(const id of ['routine-editor','routine-delete'])if($(id).open)$(id).close();
    $('routine-previous').disabled=true;$('routine-next').disabled=true;
  }
  function reset(){clear();active=false;clearInterval(timer);timer=null;$('routine-date').value=today();}
  async function load(){
    const record=context().record,ticket=epoch,key=identity(),request=++requestVersion;
    if(!record){$('routine-list').replaceChildren();$('routine-empty').textContent='Selecciona una persona o acepta una invitación para consultar su rutina.';$('routine-add').hidden=true;return;}
    if(!$('routine-date').value || !$('routine-date').checkValidity()){say('Selecciona una fecha válida entre 2000 y 2100.',true);return;}
    try{
      const data=await api.activities(record.patient_id,$('routine-date').value,page);if(!valid(ticket,key)||request!==requestVersion)return;
      if(!Array.isArray(data.items))throw new Error('No se pudo leer la rutina.');
      $('routine-sync').textContent='Consultado a las '+new Date().toLocaleTimeString('es-CL',{timeZone:'America/Santiago'})+' · Fecha '+$('routine-date').value;
      if(!data.items.length && page>1){page--;return load();}
      const snapshot=JSON.stringify([key,page,data]);if(snapshot===lastSnapshot)return;lastSnapshot=snapshot;
      canEdit=data.can_edit===true;$('routine-add').hidden=!canEdit;$('routine-list').replaceChildren();$('routine-empty').textContent=data.items.length?'':'No hay actividades registradas en este día y página.';
      $('routine-page').textContent=`Página ${page}`;$('routine-previous').disabled=page===1;$('routine-next').disabled=!data.has_more;
      $('routine-day-previous').disabled=$('routine-date').value<='2000-01-01';$('routine-day-next').disabled=$('routine-date').value>='2100-12-31';
      for(const row of data.items){
        const card=element('article','','card routine-activity'),heading=element('h3',row.title),clock=element('time',row.activity_time+' · Hora de Santiago');clock.dateTime=row.scheduled_at;
        card.append(clock,heading,element('p',row.notes),element('p',row.status==='done'?'Realizada':'Pendiente','badge'));
        if(row.completed_at)card.append(element('p','Marcada como realizada: '+new Date(row.completed_at).toLocaleString('es-CL',{timeZone:'America/Santiago'}),'field-note'));
        const actions=element('div','','record-actions');
        function button(text,callback,className='secondary'){const node=element('button',text,className);node.type='button';node.addEventListener('click',()=>{if(!context().busy)callback();});actions.append(node);}
        if(row.can_change_status)button(row.status==='done'?'Volver a pendiente':'Marcar realizada',()=>perform(async()=>{
          await api.activityStatus(record.patient_id,row.activity_id,{status:row.status==='done'?'pending':'done',version:row.version});if(!valid(ticket,key))return;await load();say('Estado de la actividad actualizado para el círculo.');
        }),row.status==='done'?'secondary':'primary');
        if(row.can_edit && row.status==='pending')button('Editar',()=>showEditor(row));
        if(row.can_edit)button('Eliminar',()=>{chosen={row,ticket:epoch,key:identity(),patient:record.patient_id};$('routine-delete').showModal();});
        card.append(actions);$('routine-list').append(card);
      }
    }catch(error){if(valid(ticket,key))failed(error);}
  }
  function open(view){active=view==='routine';epoch++;lastSnapshot='';clearInterval(timer);timer=null;if(!active)return;load();timer=setInterval(()=>{if(!document.hidden&&!context().busy&&!$('routine-editor').open&&!$('routine-delete').open)load();},15000);}
  function contextChanged(){clear();if(active)load();}
  function showEditor(row=null){
    if(!canEdit)return;editing=row;retry=null;$('routine-form').reset();
    $('routine-form').elements.activity_date.value=row?.activity_date||$('routine-date').value;
    if(row)for(const key of ['title','notes','activity_time'])$('routine-form').elements[key].value=row[key];
    $('routine-editor-title').textContent=row?'Editar actividad':'Añadir actividad';$('routine-editor').showModal();
  }
  $('routine-add').addEventListener('click',()=>{if(!context().busy)showEditor();});
  $('routine-cancel').addEventListener('click',()=>{$('routine-editor').close();editing=null;retry=null;$('routine-form').reset();});
  $('routine-refresh').addEventListener('click',load);
  document.addEventListener('visibilitychange',()=>{if(active && !document.hidden && !context().busy)load();});
  window.addEventListener('focus',()=>{if(active && !document.hidden && !context().busy)load();});
  window.addEventListener('online',()=>{if(active && !context().busy)load();});
  $('routine-date').value=today();
  $('routine-date').addEventListener('change',()=>{page=1;load();});
  $('routine-today').addEventListener('click',()=>{$('routine-date').value=today();page=1;load();});
  for(const [id,delta] of [['routine-day-previous',-1],['routine-day-next',1]])$(id).addEventListener('click',()=>{const day=new Date($('routine-date').value+'T12:00:00Z');if(Number.isNaN(day.getTime()))return;day.setUTCDate(day.getUTCDate()+delta);$('routine-date').value=day.toISOString().slice(0,10);page=1;load();});
  for(const [id,delta] of [['routine-previous',-1],['routine-next',1]])$(id).addEventListener('click',()=>{page=Math.max(1,page+delta);load();});
  $('routine-form').addEventListener('submit',event=>{event.preventDefault();perform(async()=>{
    const record=context().record,ticket=epoch,key=identity(),row=editing,data=Object.fromEntries(new FormData(event.target));if(!record)return;
    if(row)await api.editActivity(record.patient_id,row.activity_id,{...data,version:row.version});
    else{const fingerprint=JSON.stringify(data);if(retry?.fingerprint!==fingerprint)retry={fingerprint,client_id:crypto.randomUUID()};await api.createActivity(record.patient_id,{...data,client_id:retry.client_id});}
    if(!valid(ticket,key))return;$('routine-editor').close();event.target.reset();editing=null;retry=null;$('routine-date').value=data.activity_date;page=1;await load();say('Actividad guardada y compartida con el círculo.');
  },'Guardando actividad…');});
  $('routine-delete-cancel').addEventListener('click',()=>{$('routine-delete').close();chosen=null;});
  $('routine-delete-confirm').addEventListener('click',()=>{const action=chosen;chosen=null;$('routine-delete').close();if(!action||!valid(action.ticket,action.key))return;perform(async()=>{
    await api.deleteActivity(action.patient,action.row.activity_id,action.row.version);if(!valid(action.ticket,action.key))return;await load();say('Actividad eliminada.');
  },'Eliminando actividad…');});
  return {open,reset,contextChanged};
}
