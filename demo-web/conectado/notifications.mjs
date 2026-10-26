const $=id=>document.getElementById(id);
const textNode=(tag,text)=>{const node=document.createElement(tag);node.textContent=text;return node;};

export async function registerPushWorker(serviceWorker=navigator.serviceWorker,timeout=15000){
  let timer;
  const registration=(async()=>{
    const worker=await serviceWorker.register('/conectado/sw.js',{scope:'/conectado'});
    await serviceWorker.ready;return worker;
  })();
  try{return await Promise.race([registration,new Promise((_,reject)=>{timer=setTimeout(()=>reject(new Error('Los avisos no pudieron iniciarse. Actualiza la app y vuelve a intentarlo.')),timeout);})]);}
  finally{clearTimeout(timer);}
}

export function createNotifications({api,context,perform,onNavigate,onError}){
  let active=false,epoch=0,timer=null,known=null,sound=false,audio=null,view='';
  try{sound=localStorage.getItem('agecare-notification-sound')==='true';}catch{}
  $('notification-sound').checked=sound;
  const bell=document.querySelector('.shell-topbar [data-page=notifications]');
  const badge=textNode('span','');badge.id='notification-badge';badge.className='notification-badge';bell.append(badge);
  function reset(){active=false;epoch++;clearInterval(timer);timer=null;known=null;$('notification-list').replaceChildren();$('notification-empty').textContent='';badge.textContent='';$('push-feedback').textContent='';}
  function beep(){if(!sound || !audio || audio.state!=='running')return;const oscillator=audio.createOscillator(),gain=audio.createGain();oscillator.connect(gain);gain.connect(audio.destination);gain.gain.value=.08;oscillator.frequency.value=650;oscillator.start();oscillator.stop(audio.currentTime+.15);}
  async function load(){
    if(!active)return;const ticket=epoch,id=context().account?.user_id;
    try{
      const data=await api.notifications();if(!active || ticket!==epoch || id!==context().account?.user_id)return;
      if(!Array.isArray(data.items))throw new Error('No se pudieron consultar los avisos.');
      const keys=new Set(data.items.filter(row=>!row.read).map(row=>row.key));
      if(known && [...keys].some(key=>!known.has(key)) && !document.hidden)beep();known=keys;
      badge.textContent=data.unread?String(data.unread):'';bell.setAttribute('aria-label','Notificaciones: '+data.unread+' sin leer');
      $('notification-list').replaceChildren();$('notification-empty').textContent=data.items.length?'':'No hay avisos registrados para tu cuenta.';
      $('notification-scope').textContent=data.scope || '';
      for(const item of data.items){
        const card=textNode('article','');card.className='card notification-item'+(item.read?' read':'');
        card.append(textNode('strong',item.title));
        if(item.patient_context)card.append(textNode('p',item.patient_context.full_name));
        card.append(textNode('p',new Date(item.created_at).toLocaleString('es-CL',{timeZone:'America/Santiago'})));
        const open=textNode('button',item.read?'Abrir registro':'Abrir y marcar leído');open.type='button';open.className='secondary';
        open.addEventListener('click',()=>perform(async()=>{await api.readNotification(item.key);await onNavigate(item);await load();}));
        card.append(open);$('notification-list').append(card);
      }
    }catch(error){if(active && ticket===epoch){$('notification-empty').textContent='No pudimos actualizar los avisos. Puedes reintentar.';if(error.status===401)onError(error);}}
  }
  function start(){active=true;epoch++;known=null;clearInterval(timer);load();timer=setInterval(()=>{if(!document.hidden&&!context().busy)load();},30000);configurePush();}
  function open(id){view=id;if(id==='notifications')load();}
  async function configurePush(){
    const ticket=epoch;$('activate-push').disabled=true;
    if(!('serviceWorker' in navigator) || !('PushManager' in window) || !('Notification' in window)){
      $('push-feedback').textContent='Este navegador no ofrece avisos del dispositivo. Puedes consultar la bandeja de AgeCare.';return;
    }
    try{const data=await api.pushConfig();if(ticket!==epoch||!active)return;
      $('activate-push').disabled=!data.enabled;$('push-feedback').textContent=data.enabled?'Los avisos se activan solo si tú lo decides. Algunos dispositivos requieren añadir AgeCare a la pantalla de inicio.':'La bandeja está disponible; los avisos del dispositivo todavía no están configurados.';
    }catch{if(ticket===epoch)$('push-feedback').textContent='No se pudo comprobar la configuración de avisos del dispositivo.';}
  }
  function applicationKey(value){const padded=value+'='.repeat((4-value.length%4)%4);return Uint8Array.from(atob(padded.replace(/-/g,'+').replace(/_/g,'/')),c=>c.charCodeAt(0));}
  $('activate-push').addEventListener('click',()=>perform(async()=>{
    const permission=await Notification.requestPermission();
    if(permission!=='granted'){$('push-feedback').textContent='No se activaron avisos del dispositivo. La bandeja sigue disponible.';return;}
    const config=await api.pushConfig();if(!config.enabled)throw new Error('Los avisos del dispositivo no están configurados.');
    const registration=await registerPushWorker();
    const subscription=await registration.pushManager.getSubscription() || await registration.pushManager.subscribe({userVisibleOnly:true,applicationServerKey:applicationKey(config.public_key)});
    await api.subscribePush(subscription.toJSON());$('push-feedback').textContent='Avisos del dispositivo activados para esta sesión. No incluyen datos del paciente en la pantalla bloqueada.';
  }));
  $('deactivate-push').addEventListener('click',()=>perform(async()=>{
    await api.unsubscribePush();const registration=await navigator.serviceWorker.getRegistration('/conectado');
    const subscription=await registration?.pushManager.getSubscription();if(subscription)await subscription.unsubscribe();
    $('push-feedback').textContent='Avisos del dispositivo desactivados.';
  }));
  $('notification-refresh').addEventListener('click',load);
  $('notification-sound').addEventListener('change',async()=>{
    sound=$('notification-sound').checked;try{localStorage.setItem('agecare-notification-sound',String(sound));}catch{}
    if(sound){try{const Audio=window.AudioContext||window.webkitAudioContext;audio=audio||new Audio();await audio.resume();beep();}catch{$('push-feedback').textContent='El navegador no permitió reproducir el sonido.';}}
  });
  document.addEventListener('visibilitychange',()=>{if(active&&!document.hidden&&!context().busy)load();});
  if('serviceWorker' in navigator)navigator.serviceWorker.addEventListener('message',event=>{if(event.data?.type==='agecare-notifications'&&active){load();window.dispatchEvent(new Event('agecare-open-notifications'));}});
  return {start,open,reset,load};
}
