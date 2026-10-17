const $=id=>document.getElementById(id);
const make=(tag,text,className)=>{const node=document.createElement(tag);node.textContent=text;if(className)node.className=className;return node;};
function today(){return new Intl.DateTimeFormat('en-CA',{timeZone:'America/Santiago',year:'numeric',month:'2-digit',day:'2-digit'}).format(new Date());}
const modeLabels={disabled:'Pulsera desactivada',simulated:'Simulación · Datos ficticios',spike:'Lecturas importadas desde Spike'};

export function createWearableUI({api,context,perform,say,onError}){
  let active=false,epoch=0,request=0,page=1,snapshot=null,retry=null;
  const identity=()=>`${context().account?.user_id||''}/${context().record?.patient_id||''}`;
  const valid=(ticket,key)=>active && ticket===epoch && key===identity();
  function clear(){
    epoch++;request++;page=1;snapshot=null;retry=null;
    $('wearable-list').replaceChildren();$('wearable-page').textContent='';$('wearable-last-sync').textContent='';
    $('wearable-mode').textContent='Sin configurar';$('wearable-settings').hidden=true;$('wearable-sync').hidden=true;
    $('wearable-consent').checked=false;$('wearable-enable-simulation').disabled=true;
    $('wearable-previous').disabled=true;$('wearable-next').disabled=true;
  }
  function reset(){clear();active=false;$('wearable-date').value=today();}
  async function load(){
    const record=context().record,ticket=epoch,key=identity(),version=++request;
    if(!record){$('wearable-empty').textContent='Selecciona una persona o acepta una invitación para consultar la pulsera.';return;}
    const day=$('wearable-date').value;
    if(!day || !$('wearable-date').checkValidity()){say('Selecciona una fecha válida hasta hoy.',true);return;}
    try{
      const data=await api.wearable(record.patient_id,day,page);
      if(!valid(ticket,key)||version!==request)return;
      if(!Array.isArray(data.items)||!Object.hasOwn(modeLabels,data.mode))throw new Error('No se pudieron leer las lecturas de la pulsera.');
      snapshot=data;$('wearable-mode').textContent=modeLabels[data.mode];
      $('wearable-explanation').textContent=data.mode==='simulated'?'Datos ficticios generados en AgeCare. No proceden de Spike ni de una pulsera física.':data.mode==='spike'?'Datos consultados en Spike. La disponibilidad depende del dispositivo y del proveedor conectado.':'El responsable puede activar una simulación para probar este apartado.';
      const manage=data.can_manage===true,modes=data.allowed_modes||[];
      $('wearable-settings').hidden=!manage;
      $('wearable-enable-simulation').hidden=!modes.includes('simulated')||data.mode==='simulated';
      $('wearable-consent-label').hidden=$('wearable-enable-simulation').hidden;
      $('wearable-enable-spike').hidden=!modes.includes('spike')||data.mode==='spike';
      $('wearable-disable').hidden=data.mode==='disabled';
      $('wearable-sync').hidden=!manage||data.mode==='disabled'||!modes.includes(data.mode);
      $('wearable-sync').textContent=data.mode==='simulated'?'Generar lecturas simuladas':'Consultar e importar desde Spike';
      $('wearable-last-sync').textContent=data.last_sync_at?'Última importación de este día: '+new Date(data.last_sync_at).toLocaleString('es-CL',{timeZone:'America/Santiago'}):'Sin importaciones para este día.';
      $('wearable-list').replaceChildren();$('wearable-empty').textContent=data.items.length?'':'No hay lecturas para este día y página.';
      for(const item of data.items){
        const card=make('article','','card wearable-reading');
        card.append(make('h3',item.label),make('p',`${item.value} ${item.unit}`,'wearable-value'),
          make('p',new Date(item.measured_at).toLocaleString('es-CL',{timeZone:'America/Santiago'})),
          make('p',item.is_simulated?'Dato simulado':'Importado desde Spike','badge'));
        if(item.duration_ms)card.append(make('p',`Duración del intervalo: ${item.duration_ms/1000} segundos`,'field-note'));
        $('wearable-list').append(card);
      }
      $('wearable-page').textContent=`Página ${page}`;$('wearable-previous').disabled=page===1;$('wearable-next').disabled=!data.has_more;
    }catch(error){if(valid(ticket,key)&&version===request){clear();$('wearable-empty').textContent='No se pudieron cargar las lecturas.';if(error.status===404)say('La función Pulsera todavía no está disponible en este servidor.',true);else onError(error);}}
  }
  function open(view){if(view==='wearable'){active=true;clear();if(!$('wearable-date').value)$('wearable-date').value=today();load();}else{active=false;clear();}}
  function contextChanged(){clear();if(active)load();}
  async function configure(mode){
    const record=context().record,ticket=epoch,key=identity(),version=snapshot?.version;
    if(!record||!snapshot?.can_manage)return;
    await api.configureWearable(record.patient_id,{mode,version,acknowledge_simulation:mode==='simulated'&&$('wearable-consent').checked});
    if(!valid(ticket,key))return;retry=null;page=1;$('wearable-consent').checked=false;$('wearable-enable-simulation').disabled=true;await load();say(mode==='simulated'?'Simulación activada. Puedes generar lecturas ficticias.':mode==='disabled'?'Pulsera desactivada.':'Conexión Spike seleccionada.');
  }
  $('wearable-consent').addEventListener('change',()=>{$('wearable-enable-simulation').disabled=!$('wearable-consent').checked;});
  for(const [id,mode] of [['wearable-enable-simulation','simulated'],['wearable-enable-spike','spike'],['wearable-disable','disabled']])$(id).addEventListener('click',()=>{if(!context().busy)perform(()=>configure(mode));});
  $('wearable-refresh').addEventListener('click',()=>{if(!context().busy)load();});
  $('wearable-date').addEventListener('change',()=>{clear();if(active)load();});
  for(const [id,delta] of [['wearable-previous',-1],['wearable-next',1]])$(id).addEventListener('click',()=>{if(!context().busy){page=Math.max(1,page+delta);load();}});
  $('wearable-sync').addEventListener('click',()=>{if(context().busy||!snapshot?.can_manage)return;const record=context().record,ticket=epoch,key=identity(),day=$('wearable-date').value;
    if(!record||!day||!$('wearable-date').checkValidity())return;
    if(!retry||retry.day!==day||retry.version!==snapshot.version)retry={day,version:snapshot.version,client_id:crypto.randomUUID()};
    const payload={...retry};perform(async()=>{const result=await api.syncWearable(record.patient_id,payload);if(!valid(ticket,key))return;retry=null;page=1;await load();say(`${result.imported} lecturas nuevas guardadas${result.source==='simulated'?' · Datos ficticios':''}.`);},'Importando lecturas…');
  });
  $('wearable-date').max=today();reset();
  return {open,reset,contextChanged};
}
