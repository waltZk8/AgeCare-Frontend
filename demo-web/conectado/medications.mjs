import {createCareContext,santiagoDate,medicationPayload} from './care-context.mjs';
const $=id=>document.getElementById(id);
const el=(tag,text,cls)=>{const node=document.createElement(tag);node.textContent=text;if(cls)node.className=cls;return node;};
const status={pending:'Pendiente',taken:'Administrada',omitted:'Omitida',cancelled:'Cancelada'};
export function createMedicationsUI({api,context,perform,say,onError}) {
  const guard=createCareContext(context);
  let active=false,editing=null,canEdit=false,page=1,dosePage=1,creatingId=null,pending=null;
  function cancel(){editing=null;creatingId=null;$('medication-form').reset();$('medication-form').elements.start_date.value=santiagoDate();$('medication-save').textContent='Guardar plan';$('medication-cancel').hidden=true;}
  function clear(){guard.reset();canEdit=false;page=dosePage=1;pending=null;cancel();$('medication-form').hidden=true;$('medication-list').replaceChildren();$('dose-list').replaceChildren();$('medication-notice').textContent='';if($('medication-confirm').open)$('medication-confirm').close();}
  function reset(){active=false;clear();}
  function fail(error,ticket){if(!guard.valid(ticket))return;if([404,503].includes(error.status))$('medication-notice').textContent='Este servidor todavía no dispone del módulo de medicación. No se han guardado cambios.';else onError(error);}
  function button(text,action){const node=el('button',text,'secondary'),ticket=guard.capture();node.type='button';node.addEventListener('click',()=>{if(!context().busy&&guard.valid(ticket))action();});return node;}
  async function load(){
    if(!active)return;const record=context().record,ticket=guard.capture();
    $('medication-list').replaceChildren();$('dose-list').replaceChildren();$('medication-form').hidden=true;canEdit=false;
    if(!record){$('medication-notice').textContent='Selecciona una persona del círculo.';return;}
    $('medication-notice').textContent='Consultando planes y tomas…';
    try{
      const [plans,doses]=await Promise.all([api.medications(record.patient_id,page),api.doses(record.patient_id,$('dose-date').value,dosePage)]);
      if(!guard.valid(ticket)||!active)return;
      if(!Array.isArray(plans.items)||!Array.isArray(doses.items))throw new Error('No se pudo leer la medicación.');
      canEdit=plans.can_edit===true;$('medication-form').hidden=!canEdit;
      $('medication-notice').textContent='Transcribe únicamente el tratamiento indicado por el profesional. AgeCare no calcula dosis ni sustituye indicaciones médicas. Horarios de Santiago.';
      $('medication-previous').disabled=page===1;$('medication-next').disabled=!plans.has_more;
      $('doses-previous').disabled=dosePage===1;$('doses-next').disabled=!doses.has_more;
      $('medication-page').textContent=`Planes: página ${page}`;$('doses-page').textContent=`Tomas: página ${dosePage}`;
      for(const plan of plans.items){
        const card=el('article','','patient-card');card.append(el('h3',plan.name),el('p',`${plan.dose} / ${plan.times.join(', ')}${plan.discontinued?' / Suspendido':''}`),el('p',plan.instructions));
        if(canEdit&&!plan.discontinued){
          card.append(button('Editar',()=>{editing=plan;creatingId=null;const form=$('medication-form');for(const key of ['name','dose','instructions','start_date'])form.elements[key].value=plan[key];form.elements.end_date.value=plan.end_date||'';form.elements.times.value=plan.times.join(', ');form.querySelectorAll('[name=days]').forEach(input=>input.checked=plan.days_of_week.includes(Number(input.value)));$('medication-save').textContent='Guardar cambios';$('medication-cancel').hidden=false;form.elements.name.focus();}));
          card.append(button('Suspender',()=>{pending={plan,ticket:guard.capture()};$('medication-confirm-name').textContent=`¿Suspender ${plan.name}? Se conservan las tomas registradas. Confirma que corresponde a la indicación profesional.`;$('medication-confirm').showModal();}));
        }
        $('medication-list').append(card);
      }
      if(!plans.items.length)$('medication-list').textContent='Sin planes en esta página.';
      for(const dose of doses.items){
        const card=el('article','','patient-card');card.append(el('h3',`${dose.time} / ${dose.name}`),el('p',dose.dose),el('p',`${status[dose.status]||dose.status}${dose.reason?' / '+dose.reason:''}`));
        if(doses.can_record_doses===true && dose.can_log && new Date(dose.scheduled_at)<=new Date()){
          const form=document.createElement('form');
          const select=document.createElement('select');select.name='status';select.append(new Option('Seleccionar estado',''),new Option('Administrada','taken'),new Option('Omitida','omitted'));select.required=true;
          const label=el('label','Estado de la toma');label.append(select);
          const reason=document.createElement('input');reason.name='reason';reason.maxLength=500;const reasonLabel=el('label','Motivo, obligatorio si se omitió');reasonLabel.append(reason);
          select.addEventListener('change',()=>reason.required=select.value==='omitted');
          const save=el('button','Confirmar registro','primary');save.type='submit';form.append(label,reasonLabel,save);
          form.addEventListener('submit',event=>{event.preventDefault();const body={version:dose.version,status:select.value,reason:reason.value.trim()};perform(async()=>{if(!guard.valid(ticket))return;await api.logDose(dose.dose_id,body);if(!guard.valid(ticket))return;await load();say('Toma registrada. Su historial se conserva.');},'Registrando toma…');});card.append(form);
        }
        $('dose-list').append(card);
      }
      if(!doses.items.length)$('dose-list').textContent='Sin tomas programadas para este día. El horizonte del piloto es de 14 días.';
    }catch(error){fail(error,ticket);}
  }
  $('medication-form').addEventListener('submit',event=>{event.preventDefault();perform(async()=>{
    if(!canEdit||!context().record)throw new Error('No puedes editar este plan en el contexto actual.');
    const ticket=guard.capture(),id=context().record.patient_id,body=medicationPayload(event.target),plan=editing;
    if(plan)await api.editMedication(id,plan.medication_id,{...body,version:plan.version});
    else{creatingId ||= crypto.randomUUID();await api.createMedication(id,{...body,client_id:creatingId});}
    if(!guard.valid(ticket))return;cancel();await load();say('Plan guardado. Revisa los horarios y las instrucciones.');
  },'Guardando plan…');});
  $('medication-cancel').addEventListener('click',cancel);
  $('medication-confirm-cancel').addEventListener('click',()=>{pending=null;$('medication-confirm').close();});
  $('medication-confirm-save').addEventListener('click',()=>{const chosen=pending;pending=null;$('medication-confirm').close();if(!chosen||!guard.valid(chosen.ticket))return;perform(async()=>{await api.discontinueMedication(context().record.patient_id,chosen.plan.medication_id,chosen.plan.version);if(!guard.valid(chosen.ticket))return;cancel();await load();say('Plan suspendido. Historial conservado.');},'Suspendiendo plan…');});
  $('medication-refresh').addEventListener('click',()=>perform(load,'Actualizando medicación…'));
  $('dose-date').value=santiagoDate();$('dose-date').addEventListener('change',()=>{dosePage=1;guard.reset();perform(load);});
  for(const [id,delta,kind] of [['medication-previous',-1,'plan'],['medication-next',1,'plan'],['doses-previous',-1,'dose'],['doses-next',1,'dose']])$(id).addEventListener('click',()=>{if(context().busy)return;if(kind==='plan')page=Math.max(1,page+delta);else dosePage=Math.max(1,dosePage+delta);guard.reset();perform(load);});
  return {reset,open(id){guard.reset();active=id==='medications';if(active)load();else clear();},contextChanged(){clear();if(active)load();}};
}
