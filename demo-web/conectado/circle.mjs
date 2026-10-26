export const roleLabels = {family:'Familia',caregiver:'Cuidador',doctor:'Médico',elder:'Adulto mayor'};
const $ = id => document.getElementById(id);
export function createCircleUI({api,context,say,perform,onJoined,onVerified,onError}) {
  let view = '', timer = null, chatPage = 1, loading = false, previousPatient = null, confirmationToken = null, lastChatSnapshot='', memberVersion=0;
  const signature = () => `${context().account?.user_id || ''}/${context().record?.patient_id || ''}/${chatPage}`;
  const circleSignature = () => `${context().account?.user_id || ''}/${context().record?.patient_id || ''}`;
  function stop() {clearInterval(timer);timer=null;}
  function updateVerification() {
    const account=context().account;
    $('email-banner').hidden=!account || account.email_verified;
    $('email-banner').textContent='Tu correo está pendiente de confirmación. Abre Mi cuenta para solicitar el mensaje.';
    $('account-verification').textContent=account?.email_verified ? 'Correo confirmado.' : 'Correo pendiente de confirmación.';
    $('resend-email').hidden=Boolean(account?.email_verified);
  }
  async function loadChat() {
    const record=context().record;
    $('chat-context').textContent=record ? `Círculo de ${record.full_name}` : 'Selecciona una persona o acepta una invitación desde Mi cuenta.';
    $('chat-form').hidden=!record || record.role==='doctor'; $('chat-older').disabled=!record; $('chat-latest').disabled=!record || chatPage === 1;
    if (!record || loading || document.hidden) return;
    loading=true; const key=signature();
    try {
      const data=await api.messages(record.patient_id,chatPage);
      if(key!==signature() || view!=='chat') return;
      if(!Array.isArray(data.items)) throw new Error('Los mensajes no pudieron leerse.');
      $('chat-form').hidden=data.can_send===false || record.role==='doctor';
      const snapshot=key+JSON.stringify(data.items);if(snapshot===lastChatSnapshot)return;lastChatSnapshot=snapshot;
      const list=$('chat-list'), nearEnd=list.scrollHeight-list.scrollTop-list.clientHeight<80;
      list.replaceChildren();
      for(const item of data.items){
        const message=document.createElement('article');message.className='circle-message';message.classList.toggle('mine',item.is_mine===true);
        const author=document.createElement('strong');author.textContent=`${item.author} · ${roleLabels[item.author_role] || 'Integrante'}`;
        const text=document.createElement('p');text.textContent=item.text;
        const time=document.createElement('small');const date=new Date(item.created_at);time.textContent=Number.isNaN(date.getTime()) ? '' : date.toLocaleString('es-CL',{timeZone:'America/Santiago',dateStyle:'short',timeStyle:'short'});
        const listen=document.createElement('button');listen.type='button';listen.className='secondary';listen.dataset.readMessage='';listen.textContent='Escuchar mensaje';
        message.append(author,text,time,listen);list.append(message);
      }
      if(!data.items.length) list.textContent='Aún no hay mensajes. Escribe el primero; quedará guardado en este círculo.';
      if(nearEnd) list.scrollTop=list.scrollHeight;
      $('chat-older').disabled=data.items.length<30;
    }catch(error){if(key===signature() && view==='chat' && (!error.cancelled || error.status===401)) onError(error);}
    finally{loading=false;}
  }
  async function chatMembers(){
    const record=context().record,key=circleSignature(),version=++memberVersion;
    $('chat-invite').hidden=!record?.is_owner;
    $('chat-members-summary').textContent=record?'Consultando integrantes…':'Para conversar, selecciona una persona. Si aún no perteneces a su círculo, acepta una invitación desde Mi cuenta.';
    if(!record)return;
    try{
      const data=await api.members(record.patient_id);
      if(version!==memberVersion || key!==circleSignature() || view!=='chat')return;
      if(!Array.isArray(data.items))throw new Error('Los integrantes no pudieron consultarse.');
      $('chat-members-summary').textContent=data.items.length===1
        ? record.is_owner?'Por ahora solo estás tú. Invita a un familiar o cuidador para conversar entre cuentas.':'Por ahora hay un integrante en este círculo.'
        : `${data.items.length} integrantes pueden participar. Los mensajes se comparten solo con este círculo.`;
    }catch(error){
      if(version===memberVersion && key===circleSignature() && view==='chat' && (!error.cancelled || error.status===401)){
        if(error.status===401){onError(error);return;}
        $('chat-members-summary').textContent='No pudimos actualizar los integrantes. Puedes reintentarlo con Actualizar.';
      }
    }
  }
  async function loadMembers(){
    const record=context().record,key=signature(); $('members-list').replaceChildren();$('invite-card').hidden=!record?.is_owner;
    if(!record){$('members-list').textContent='Selecciona una persona para consultar su círculo.';return;}
    try{
      const data=await api.members(record.patient_id);if(key!==signature() || view!=='circle')return;
      if(!Array.isArray(data.items))throw new Error('Los integrantes no pudieron leerse.');
      for(const item of data.items){const row=document.createElement('p');row.textContent=`${item.full_name} · ${roleLabels[item.role] || 'Integrante'}${item.is_owner?' · Responsable':''}`;$('members-list').append(row);}
    }catch(error){if(key===signature() && view==='circle' && (!error.cancelled || error.status===401))onError(error);}
  }
  function open(id){
    view=id;stop();updateVerification();
    if(id==='chat'){chatMembers();loadChat();timer=setInterval(()=>{if(chatPage===1)loadChat();},5000);}
    if(id==='circle')loadMembers();
  }
  function contextChanged(){
    const id=context().record?.patient_id || null;
    if(id!==previousPatient){previousPatient=id;chatPage=1;lastChatSnapshot='';$('chat-list').replaceChildren();$('chat-form').reset();$('invitation-code').value='';$('invitation-result').hidden=true;}
    if(view==='chat'){chatMembers();loadChat();}if(view==='circle')loadMembers();
  }
  function reset(){
    stop();view='';previousPatient=null;chatPage=1;lastChatSnapshot='';memberVersion++;
    for(const id of ['chat-list','members-list'])$(id).replaceChildren();
    for(const id of ['chat-form','invite-member','accept-invitation'])$(id).reset();
    $('invitation-code').value='';$('invitation-result').hidden=true;$('email-banner').hidden=true;
    $('chat-members-summary').textContent='';$('chat-invite').hidden=true;
  }
  $('chat-refresh').addEventListener('click',()=>{chatPage=1;chatMembers();loadChat();});
  $('chat-older').addEventListener('click',()=>{chatPage++;loadChat();});
  $('chat-latest').addEventListener('click',()=>{chatPage=Math.max(1,chatPage-1);loadChat();});
  $('chat-form').addEventListener('submit',event=>{event.preventDefault();perform(async()=>{
    const record=context().record;if(!record)throw new Error('Selecciona una persona.');
    const text=new FormData(event.target).get('text').trim();if(!text)throw new Error('Escribe un mensaje.');
    await api.sendMessage(record.patient_id,text);
    if(record.patient_id!==context().record?.patient_id)return;
    event.target.reset();chatPage=1;await loadChat();say('Mensaje guardado en el círculo.');
  },'Enviando mensaje…');});
  $('invite-member').addEventListener('submit',event=>{event.preventDefault();perform(async()=>{
    const record=context().record;if(!record?.is_owner)throw new Error('Solo el familiar responsable puede invitar.');
    const data=await api.invite(record.patient_id,Object.fromEntries(new FormData(event.target)));
    if(record.patient_id!==context().record?.patient_id)return;
    $('invitation-code').value=data.invitation_url || (location.origin+'/conectado/#invitacion='+data.token);
    $('invitation-result').hidden=false;
    const feedback=({sent:'Invitación creada. El servicio de correo aceptó el envío; la persona debe revisar su bandeja y spam.',failed:'Invitación creada, pero falló el envío. Puedes copiar el enlace y compartirlo únicamente con la persona invitada.',not_configured:'Invitación creada. El correo de invitaciones no está configurado; comparte el enlace de forma privada.'})[data.delivery_status] || 'Invitación creada. Comparte el enlace únicamente con la persona invitada.';
    $('invitation-feedback').textContent=feedback;say(feedback);
  },'Creando invitación…');});
  $('accept-invitation').addEventListener('submit',event=>{event.preventDefault();perform(async()=>{
    let token=new FormData(event.target).get('token').trim();
    if(token.startsWith('https://')){try{token=new URLSearchParams(new URL(token).hash.slice(1)).get('invitacion') || '';}catch{token='';}}
    if(!/^[A-Za-z0-9_-]{32,128}$/.test(token))throw new Error('Pega un enlace de invitación de AgeCare o su código completo.');
    await api.acceptInvitation(token);event.target.reset();await onJoined();say('Te incorporaste al círculo. El rol asignado aparece al seleccionar su ficha.');
  },'Aceptando invitación…');});
  $('resend-email').addEventListener('click',()=>perform(async()=>{
    const result=await api.resendConfirmation();
    say(({sent:'Correo enviado. Revisa tu bandeja y la carpeta de spam.',verified:'Tu correo ya está confirmado.',cooldown:'Espera un minuto antes de pedir otro correo.',failed:'El envío falló. Tu cuenta se conserva; solicita otro correo más tarde.',not_configured:'El envío de correos todavía no está habilitado.'})[result.confirmation_status] || 'No pudimos determinar el estado del correo.');
    if(result.confirmation_status==='verified')await onVerified();
  },'Solicitando correo…'));
  $('confirm-email').addEventListener('click',()=>perform(async()=>{
    if(!confirmationToken)throw new Error('Abre el enlace de confirmación recibido por correo.');
    await api.confirmEmail(confirmationToken);confirmationToken=null;$('email-confirmation').hidden=true;$('access').hidden=Boolean(api.token);
    if(api.token){await onVerified();say('Correo confirmado. Tu cuenta está lista.');}else say('Correo confirmado. Puedes iniciar sesión e incorporarte a tu círculo.');
  },'Confirmando correo…'));
  $('back-to-login').addEventListener('click',()=>{confirmationToken=null;$('email-confirmation').hidden=true;$('access').hidden=Boolean(api.token);});
  function readConfirmationLink(){
    const params=new URLSearchParams(location.hash.slice(1)),invitation=params.get('invitacion');
    if(invitation){
      history.replaceState(null,'',location.pathname+location.search);
      if(!/^[A-Za-z0-9_-]{32,128}$/.test(invitation)){say('El enlace de invitación no es válido.',true);return;}
      $('accept-invitation').elements.token.value=invitation;
      say('Invitación lista. Inicia sesión o crea tu cuenta con el correo y perfil invitados; después confírmalo y acepta desde Mi cuenta.');
      window.dispatchEvent(new Event('agecare-invitation-ready'));
      return;
    }
    const token=params.get('confirmar');
    if(!token)return;
    history.replaceState(null,'',location.pathname+location.search);
    if(token.length<32 || token.length>128){say('El enlace de confirmación no es válido.',true);return;}
    confirmationToken=token;$('access').hidden=true;$('email-confirmation').hidden=false;
  }
  window.addEventListener('hashchange',readConfirmationLink);
  $('copy-invitation').addEventListener('click',async()=>{
    const link=$('invitation-code').value;if(!link)return;
    try{await navigator.clipboard.writeText(link);$('invitation-feedback').textContent='Enlace copiado. Compártelo solo con la persona invitada.';}
    catch{$('invitation-code').focus();$('invitation-code').select();$('invitation-feedback').textContent='Seleccionamos el enlace. Usa Copiar en tu dispositivo.';}
  });
  return {open,reset,contextChanged,updateVerification,readConfirmationLink};
}
