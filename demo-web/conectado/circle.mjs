import {createChatMedia} from './chat-media.mjs';
export const roleLabels = {family:'Familia',caregiver:'Cuidador',doctor:'Médico',elder:'Adulto mayor'};
const $ = id => document.getElementById(id);
export function createCircleUI({api,context,say,perform,onJoined,onVerified,onError}) {
  let invitationPage=1,preview=null,textDraft=null;
  const media=createChatMedia({api,context,perform,say,onSent:async()=>{chatPage=1;lastChatSnapshot='';await loadChat();}});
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
    $('chat-attachment-form').hidden=!record || record.role==='doctor';$('chat-emojis').hidden=!record || record.role==='doctor';
    $('chat-form').hidden=!record || record.role==='doctor'; $('chat-older').disabled=!record; $('chat-latest').disabled=!record || chatPage === 1;
    if (!record || loading || document.hidden) return;
    loading=true; const key=signature();
    try {
      const data=await api.messages(record.patient_id,chatPage);
      if(key!==signature() || view!=='chat') return;
      if(!Array.isArray(data.items)) throw new Error('Los mensajes no pudieron leerse.');
      $('chat-form').hidden=data.can_send===false || record.role==='doctor';
      $('chat-attachment-form').hidden=data.can_send===false || record.role==='doctor';
      const snapshot=key+JSON.stringify(data.items);if(snapshot===lastChatSnapshot)return;lastChatSnapshot=snapshot;
      const list=$('chat-list'), nearEnd=list.scrollHeight-list.scrollTop-list.clientHeight<80;
      media.revoke();list.replaceChildren();
      for(const item of data.items){
        const message=document.createElement('article');message.className='circle-message';message.classList.toggle('mine',item.is_mine===true);
        const author=document.createElement('strong');author.textContent=`${item.author} · ${roleLabels[item.author_role] || 'Integrante'}`;
        const text=document.createElement('p');text.textContent=item.text;
        const time=document.createElement('small');const date=new Date(item.created_at);time.textContent=Number.isNaN(date.getTime()) ? '' : date.toLocaleString('es-CL',{timeZone:'America/Santiago',dateStyle:'short',timeStyle:'short'});
        const listen=document.createElement('button');listen.type='button';listen.className='secondary';listen.dataset.readMessage='';listen.textContent='Escuchar mensaje';
        message.append(author,text,time,listen);media.render(message,item);list.append(message);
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
  async function loadInvitations(){
    const record=context().record,key=circleSignature();$('invitation-history').replaceChildren();if(!record?.is_owner)return;
    try{const data=await api.invitations(record.patient_id,invitationPage);if(key!==circleSignature()||view!=='circle')return;
      const list=$('invitation-history');for(const item of data.items){const card=document.createElement('article');card.className='invitation-card';const label=document.createElement('p');const state=({pending:'Pendiente de aceptación',accepted:'Aceptada',expired:'Vencida o reemplazada'})[item.status];const delivery=({sent:'Envío aceptado por el servicio de correo',failed:'Falló el envío',not_configured:'Correo sin configurar',unknown:'Sin registro de envío'})[item.delivery_status]||'Sin registro de envío';label.textContent=`${item.email} · ${roleLabels[item.role]} · ${state}. ${delivery}. Vencimiento: ${new Date(item.expires_at).toLocaleString('es-CL')}.`;card.append(label);
        if(item.status!=='accepted'){const resend=document.createElement('button');resend.type='button';resend.className='secondary';resend.textContent='Preparar nuevo envío';resend.addEventListener('click',()=>{const form=$('invite-member');form.elements.email.value=item.email;form.elements.role.value=item.role;form.scrollIntoView({block:'center'});form.elements.email.focus();say('Revisa destinatario y rol y pulsa Crear invitación. El enlace anterior dejará de servir.');});card.append(resend);}list.append(card);}
      if(!data.items.length)list.textContent='Aún no se han creado invitaciones.';$('invitations-previous').disabled=invitationPage<=1;$('invitations-next').disabled=data.items.length<20;
    }catch(error){if(key===circleSignature()&&view==='circle'&&!error.cancelled)onError(error);}
  }
  for(const [id,delta] of [['invitations-previous',-1],['invitations-next',1]])$(id).addEventListener('click',()=>perform(async()=>{invitationPage=Math.max(1,invitationPage+delta);await loadInvitations();}));
  function open(id){
    if(id!==view){media.leave();textDraft=null;}view=id;stop();updateVerification();
    if(id==='chat'){chatMembers();loadChat();timer=setInterval(()=>{if(chatPage===1)loadChat();},5000);}
    if(id==='circle'){loadMembers();loadInvitations();}
  }
  function contextChanged(){
    const id=context().record?.patient_id || null;
    if(id!==previousPatient){media.reset();textDraft=null;previousPatient=id;chatPage=1;lastChatSnapshot='';$('chat-list').replaceChildren();$('chat-form').reset();$('invitation-code').value='';$('invitation-result').hidden=true;}
    if(view==='chat'){chatMembers();loadChat();}if(view==='circle'){invitationPage=1;loadMembers();loadInvitations();}
  }
  function reset(){
    media.reset();textDraft=null;preview=null;$('confirm-invitation').hidden=true;$('invitation-preview').textContent='';$('invitation-history').replaceChildren();invitationPage=1;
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
    if(!textDraft||textDraft.text!==text||textDraft.patient!==record.patient_id)textDraft={text,patient:record.patient_id,id:crypto.randomUUID()};
    await api.sendMessage(record.patient_id,text,textDraft.id);
    if(record.patient_id!==context().record?.patient_id)return;
    textDraft=null;event.target.reset();chatPage=1;await loadChat();say('Mensaje guardado en el círculo.');
  },'Enviando mensaje…');});
  $('invite-member').addEventListener('submit',event=>{event.preventDefault();perform(async()=>{
    const record=context().record;if(!record?.is_owner)throw new Error('Solo el familiar responsable puede invitar.');
    $('invitation-result').hidden=true;$('invitation-code').value='';$('invitation-feedback').textContent='Creando una invitación para el destinatario indicado…';
    const data=await api.invite(record.patient_id,Object.fromEntries(new FormData(event.target)));
    if(record.patient_id!==context().record?.patient_id)return;
    $('invitation-code').value=data.invitation_url || (location.origin+'/conectado/#invitacion='+data.token);
    $('invitation-result').hidden=false;
    const feedback=({sent:'Invitación creada. El servicio de correo aceptó el envío; la persona debe revisar su bandeja y spam.',failed:'Invitación creada, pero falló el envío. Puedes copiar el enlace y compartirlo únicamente con la persona invitada.',not_configured:'Invitación creada. El correo de invitaciones no está configurado; comparte el enlace de forma privada.'})[data.delivery_status] || 'Invitación creada. Comparte el enlace únicamente con la persona invitada.';
    $('invitation-feedback').textContent=feedback;say(feedback);invitationPage=1;await loadInvitations();
  },'Creando invitación…');});
  $('invite-member').addEventListener('input',()=>{$('invitation-result').hidden=true;$('invitation-code').value='';$('invitation-feedback').textContent='';});
  $('accept-invitation').addEventListener('submit',event=>{event.preventDefault();perform(async()=>{
    let token=new FormData(event.target).get('token').trim();
    if(token.startsWith('https://')){try{token=new URLSearchParams(new URL(token).hash.slice(1)).get('invitacion') || '';}catch{token='';}}
    if(!/^[A-Za-z0-9_-]{32,128}$/.test(token))throw new Error('Pega un enlace de invitación de AgeCare o su código completo.');
    const user=context().account?.user_id;const data=await api.previewInvitation(token);if(user!==context().account?.user_id)return;
    preview={token,patientId:data.patient_id,user};$('invitation-preview').textContent=`Círculo de ${data.patient_name}. Responsable: ${data.responsible_name}. Tu cuenta: ${data.account_name} (${data.account_email}). Rol: ${roleLabels[data.role]}.`;
    $('confirm-invitation').reset();$('confirm-invitation').hidden=false;$('confirm-invitation').scrollIntoView({block:'center'});
  },'Revisando invitación…');});
  $('accept-invitation').elements.token.addEventListener('input',()=>{preview=null;$('confirm-invitation').hidden=true;});
  $('cancel-invitation-preview').addEventListener('click',()=>{preview=null;$('confirm-invitation').hidden=true;});
  $('confirm-invitation').addEventListener('submit',event=>{event.preventDefault();perform(async()=>{const chosen=preview;if(!chosen||chosen.user!==context().account?.user_id)throw new Error('Vuelve a revisar la invitación.');const joined=await api.acceptInvitation(chosen.token,chosen.patientId);preview=null;$('confirm-invitation').hidden=true;$('accept-invitation').reset();await onJoined(joined.patient_id);say('Te incorporaste al círculo que confirmaste.');},'Confirmando incorporación…');});
  $('resend-email').addEventListener('click',()=>perform(async()=>{
    const result=await api.resendConfirmation();
    say(({sent:'Correo enviado. Revisa tu bandeja y la carpeta de spam.',verified:'Tu correo ya está confirmado.',cooldown:'Espera un minuto antes de pedir otro correo.',failed:'El envío falló. Tu cuenta se conserva; solicita otro correo más tarde.',not_configured:'El envío de correos todavía no está habilitado.'})[result.confirmation_status] || 'No pudimos determinar el estado del correo.');
    if(result.confirmation_status==='verified')await onVerified();
  },'Solicitando correo…'));
  $('confirm-email').addEventListener('click',()=>perform(async()=>{
    if(!confirmationToken)throw new Error('Abre el enlace de confirmación recibido por correo.');
    const confirmed=await api.confirmEmail(confirmationToken);confirmationToken=null;$('email-confirmation').hidden=true;$('access').hidden=Boolean(api.token);
    if(api.token){const current=context().account?.user_id;await onVerified();say(confirmed.user_id&&confirmed.user_id!==current?'El correo del enlace quedó confirmado para otra cuenta. Tu sesión actual se conserva.':'Correo confirmado. Tu cuenta está lista.');}else say('Correo confirmado. Puedes iniciar sesión e incorporarte a tu círculo.');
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
