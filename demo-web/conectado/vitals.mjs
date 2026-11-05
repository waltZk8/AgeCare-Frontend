import {createCareContext} from './care-context.mjs';
const $=id=>document.getElementById(id);
const names={heart_rate:'Frecuencia cardíaca',spo2:'Saturación',steps:'Pasos'};
export function createVitalsUI({api,context,perform,say,onError}) {
  const guard=createCareContext(context);let active=false,canSimulate=false,pendingBatch=null;
  function clear(){guard.reset();canSimulate=false;pendingBatch=null;$('vitals-list').replaceChildren();$('vitals-simulate').hidden=true;$('vitals-notice').textContent='';}
  async function load(){
    const ticket=guard.capture(),record=context().record;canSimulate=false;$('vitals-list').replaceChildren();$('vitals-simulate').hidden=true;
    if(!record){$('vitals-notice').textContent='Selecciona una persona.';return;}
    $('vitals-notice').textContent='Consultando lecturas…';
    try{
      const data=await api.latestVitals(record.patient_id);if(!guard.valid(ticket)||!active)return;
      if(!Array.isArray(data.items))throw new Error('No se pudieron leer las mediciones.');
      $('vitals-notice').textContent='Prototipo sin conexión real a Spike. Las muestras simuladas no permiten evaluar el estado de salud ni emitir alertas clínicas.';
      canSimulate=data.can_simulate===true;$('vitals-simulate').hidden=!canSimulate;
      for(const reading of data.items){
        const card=document.createElement('article');card.className='patient-card';
        const title=document.createElement('h3');title.textContent=names[reading.type]||reading.type;
        const value=document.createElement('p');value.textContent=`${reading.value} ${reading.unit}`;
        const source=document.createElement('p');source.textContent=`${reading.source==='simulator'?'SIMULACIÓN':'Origen sin verificar'} / ${new Intl.DateTimeFormat('es-CL',{dateStyle:'medium',timeStyle:'short',timeZone:'America/Santiago'}).format(new Date(reading.measured_at))}`;
        card.append(title,value,source);$('vitals-list').append(card);
      }
      if(!data.items.length)$('vitals-list').textContent='No hay lecturas registradas.';
    }catch(error){if(!guard.valid(ticket))return;if([404,503].includes(error.status))$('vitals-notice').textContent='Este servidor aún no dispone del módulo de lecturas. No hay conexión con una pulsera real.';else onError(error);}
  }
  $('vitals-refresh').addEventListener('click',()=>perform(load));
  $('vitals-simulate').addEventListener('click',()=>perform(async()=>{
    if(!canSimulate||!context().record)throw new Error('El servidor no habilitó la simulación en este círculo.');
    const ticket=guard.capture(),id=context().record.patient_id;
    // Explicit, fixed demonstration samples. A retry keeps the same identifiers.
    pendingBatch ||= {source:'simulator',readings:[['heart_rate',72],['spo2',98],['steps',120]].map(([type,value])=>({client_id:crypto.randomUUID(),type,value,measured_at:new Date().toISOString()}))};
    await api.simulateVitals(id,pendingBatch);if(!guard.valid(ticket))return;pendingBatch=null;await load();say('Muestras de simulación guardadas. No corresponden a una persona medida.');
  },'Guardando muestras simuladas…'));
  return {reset(){active=false;clear();},open(id){clear();active=id==='vitals';if(active)load();},contextChanged(){clear();if(active)load();}};
}
