const $=id=>document.getElementById(id);
const labels={pending:'Pendiente',responded:'Respondida',accepted:'Aceptada',discarded:'Descartada'};
const node=(tag,text,className)=>{const el=document.createElement(tag);el.textContent=text;if(className)el.className=className;return el;};

export function createMarketplaceUI({api,context,perform,say,onError,onAvatarUpdated=()=>{}}){
  let active=false,epoch=0,timer=null,profileVersion=0,catalogPage=1,inboxPage=1,historyPage=1,threadOpen=false,mode='';
  let inquiry=null,target=null,startId=null,retry=null,decision=null,inboxSnapshot='';
  const generations={catalog:0,inbox:0,history:0,profile:0};
  const valid=ticket=>active && epoch===ticket && context().account;
  const fail=error=>{if(error.status===404)say('Este módulo aún no está disponible en el servidor o el registro dejó de estar disponible.',true);else onError(error);};
  function reset(){
    active=false;epoch++;clearInterval(timer);timer=null;inquiry=null;target=null;retry=null;decision=null;profileVersion=0;catalogPage=inboxPage=historyPage=1;threadOpen=false;inboxSnapshot='';
    for(const id of ['market-profile','market-search','market-start','market-message'])$(id).reset();
    for(const id of ['professional-avatar-form','professional-certificate-form'])$(id).reset();
    $('professional-avatar-preview').removeAttribute('src');$('professional-avatar-preview').hidden=true;$('professional-feedback').textContent='';
    for(const id of ['market-catalog','market-inbox','market-messages'])$(id).replaceChildren();
    for(const id of ['market-thread','market-profile-card','market-catalog-card'])$(id).hidden=true;
    for(const id of ['market-compose','market-state-dialog'])if($(id).open)$(id).close();
    for(const id of ['market-recipient','market-publication','market-thread-title','market-state'])$(id).textContent='';
  }
  function panels(){
    const role=context().account?.profile_role;
    $('market-catalog-card').hidden=threadOpen||role!=='family';$('market-profile-card').hidden=threadOpen||role!=='caregiver'||mode!=='caregiver-profile';
    $('market-inbox-card').hidden=threadOpen||mode==='caregiver-profile';$('market-thread').hidden=!threadOpen;
    $('market-information').hidden=threadOpen;
  }
  function showThread(name){
    threadOpen=true;panels();$('market-thread-title').textContent='Consulta con '+name;
    document.querySelector('.shell-content').scrollTo({top:0,behavior:'instant'});
  }
  async function loadProfile(){
    const ticket=epoch,request=++generations.profile;
    $('market-profile').hidden=true;$('market-publication').textContent='Cargando perfil…';
    try{
      const {profile}=await api.marketProfile();if(!valid(ticket)||request!==generations.profile)return;
      const form=$('market-profile');form.reset();profileVersion=profile?.version||0;
      if(profile)for(const [name,value] of Object.entries(profile)){const field=form.elements.namedItem(name);if(field){if(field.type==='checkbox')field.checked=value;else field.value=value;}}
      $('market-publication').textContent=profile?.published?'Tu perfil está visible para Familia.':'Tu perfil no está publicado.';
      form.hidden=false;
      if(context().account?.email_verified)loadAssets();
      else $('professional-feedback').textContent='Confirma tu correo en Mi cuenta antes de subir archivos profesionales.';
    }catch(error){if(valid(ticket))fail(error);}
  }
  async function loadCatalog(){
    const ticket=epoch,request=++generations.catalog;
    try{
      const data=await api.caregivers(catalogPage,$('market-search').elements.q.value.trim());if(!valid(ticket)||request!==generations.catalog)return;
      if(!Array.isArray(data.items))throw new Error('No se pudo leer el catálogo.');
      $('market-catalog').replaceChildren();$('market-empty').textContent=data.items.length?'':'Todavía no hay perfiles publicados para esta búsqueda.';
      $('market-page').textContent=`Página ${catalogPage}`;$('market-previous').disabled=catalogPage===1;$('market-next').disabled=!data.has_more;
      for(const row of data.items){
        const card=node('article','','caregiver-listing');
        card.append(node('span',row.display_name.slice(0,1).toUpperCase(),'avatar'),node('h3',row.display_name),node('p',row.commune,'field-note'),node('p',row.introduction),node('p','Servicios: '+row.services),node('p','Disponibilidad: '+row.availability),node('p',row.years_experience+' años de experiencia declarados.','field-note'));
        if(row.has_avatar)api.professionalAsset(row.caregiver_id,'avatar').then(asset=>{if(valid(ticket)&&request===generations.catalog&&asset.media_type==='image/jpeg'){const image=node('img','','professional-avatar');image.alt='Foto profesional de '+row.display_name;image.classList.add('avatar-photo');image.onload=()=>{if(valid(ticket)&&request===generations.catalog)card.querySelector('.avatar')?.replaceWith(image);};image.src='data:image/jpeg;base64,'+asset.content_base64;}}).catch(()=>{});
        if(row.has_certificate){
          card.append(node('p','Documentación adjunta por el cuidador. No verificada por AgeCare.','field-note'));
          const documentButton=node('button','Ver documento compartido','secondary');documentButton.type='button';documentButton.addEventListener('click',()=>perform(async()=>downloadAsset(await api.professionalAsset(row.caregiver_id,'certificate'))));card.append(documentButton);
        }
        const button=node('button',row.existing_inquiry?['accepted','discarded'].includes(row.existing_inquiry.status)?'Ver conversación cerrada':'Continuar conversación':'Consultar','primary');button.type='button';button.addEventListener('click',()=>{
          if(context().busy)return;if(row.existing_inquiry){inquiry=row.existing_inquiry;historyPage=1;retry=null;$('market-message').reset();showThread(row.display_name);loadHistory(true);return;}target=row;startId=crypto.randomUUID();$('market-start').reset();$('market-recipient').textContent=row.display_name;$('market-compose').showModal();
        });card.append(button);$('market-catalog').append(card);
      }
    }catch(error){if(valid(ticket))fail(error);}
  }
  async function loadInbox(){
    const ticket=epoch,request=++generations.inbox;
    try{
      const data=await api.inquiries(inboxPage);if(!valid(ticket)||request!==generations.inbox)return;
      if(!Array.isArray(data.items))throw new Error('No se pudieron leer las consultas.');
      const snapshot=JSON.stringify([inboxPage,data]);if(snapshot===inboxSnapshot)return;inboxSnapshot=snapshot;
      $('market-inbox').replaceChildren();$('market-inbox-empty').textContent=data.items.length?'':'Aún no tienes consultas. Las nuevas conversaciones aparecerán aquí.';
      $('market-inbox-page').textContent=`Página ${inboxPage}`;$('market-inbox-previous').disabled=inboxPage===1;$('market-inbox-next').disabled=!data.has_more;
      for(const row of data.items){
        const button=node('button',row.other_name+' · '+(labels[row.status]||row.status),'item');button.type='button';
        button.addEventListener('click',()=>{if(context().busy)return;inquiry=row;historyPage=1;retry=null;$('market-message').reset();showThread(row.other_name);loadHistory(true);});
        if(row.inquiry_id===inquiry?.inquiry_id)button.setAttribute('aria-current','true');$('market-inbox').append(button);
      }
    }catch(error){if(valid(ticket))fail(error);}
  }
  async function loadHistory(focus=false){
    if(!inquiry)return;const id=inquiry.inquiry_id,ticket=epoch,request=++generations.history;
    try{
      const data=await api.inquiryMessages(id,historyPage);if(!valid(ticket)||request!==generations.history||inquiry?.inquiry_id!==id)return;
      if(data.viewer_user_id!==context().account?.user_id || ![data.family_id,data.caregiver_id].includes(context().account?.user_id))throw new Error('La identidad de la conversación no coincide. Vuelve a iniciar sesión.');
      const box=$('market-messages'),oldScroll=box.scrollTop,atBottom=box.scrollHeight-box.scrollTop-box.clientHeight<48;
      inquiry={...inquiry,...data};box.replaceChildren();
      for(const row of data.items){const card=node('article','','circle-message'+(row.is_mine?' mine':''));card.append(node('strong',row.is_mine?'Tú · '+row.author_name:row.author_name||'Integrante'),node('p',row.text),node('small',new Date(row.created_at).toLocaleString('es-CL')));box.append(card);}
      box.scrollTop=focus||atBottom?box.scrollHeight:oldScroll;
      $('market-state').textContent=labels[data.status]||data.status;
      const closed=['accepted','discarded'].includes(data.status);$('market-message').hidden=closed;$('market-closed').hidden=!closed;
      $('market-reopen').hidden=!data.can_reopen;$('market-accept').hidden=!data.can_accept;$('market-discard').hidden=closed;
      $('market-history-previous').disabled=historyPage===1;$('market-history-next').disabled=!data.has_more;$('market-history-page').textContent=`Página ${historyPage}`;
      if(focus)$('market-thread-title').focus({preventScroll:true});
    }catch(error){if(valid(ticket))fail(error);}
  }
  function open(view){
    active=['marketplace','caregiver-profile'].includes(view);mode=view;epoch++;clearInterval(timer);timer=null;
    if(!active)return;
    const role=context().account?.profile_role;
    if(!['family','caregiver'].includes(role)){say('Esta sección está disponible para cuentas Familia y Cuidador.',true);return;}
    if(view==='caregiver-profile'){threadOpen=false;inquiry=null;panels();loadProfile();return;}
    panels();
    if(role==='family')loadCatalog();
    loadInbox();if(inquiry)loadHistory();
    timer=setInterval(()=>{if(active&&!document.hidden&&!context().busy){loadInbox();if(inquiry)loadHistory();}},10000);
  }
  $('market-profile').addEventListener('submit',event=>{event.preventDefault();perform(async()=>{
    const ticket=epoch,form=event.target,body=Object.fromEntries(new FormData(form));body.published=form.elements.published.checked;body.years_experience=Number(body.years_experience);body.version=profileVersion;
    const data=await api.saveMarketProfile(body);if(!valid(ticket))return;profileVersion=data.profile.version;$('market-publication').textContent=data.profile.published?'Tu perfil está visible para Familia.':'Tu perfil no está publicado.';say('Perfil guardado.');
  });});
  $('market-profile-refresh').addEventListener('click',()=>{if(!context().busy)loadProfile();});
  async function loadAssets(){
    const ticket=epoch;
    try{
      const data=await api.professionalAssets();if(!valid(ticket))return;
      const avatar=data.items.find(item=>item.kind==='avatar'),certificate=data.items.find(item=>item.kind==='certificate');
      $('professional-feedback').textContent=certificate?'Documento adjunto, sin verificación. '+(certificate.share_with_families?'Decidiste compartirlo con cuentas Familia.':'Solo tú puedes consultarlo.'):'Puedes adjuntar un certificado; no se acredita automáticamente su autenticidad.';
      $('professional-avatar-delete').hidden=!avatar;$('professional-certificate-view').hidden=!certificate;$('professional-certificate-delete').hidden=!certificate;
      $('professional-certificate-share').checked=certificate?.share_with_families===true;
      $('professional-avatar-preview').hidden=!avatar;
      if(avatar){const image=await api.ownProfessionalAsset('avatar');if(valid(ticket)){$('professional-avatar-preview').src='data:image/jpeg;base64,'+image.content_base64;onAvatarUpdated(image);}}else onAvatarUpdated(null);
    }catch(error){if(valid(ticket))fail(error);}
  }
  async function fileData(file){
    if(!file || file.size>2*1024*1024)throw new Error('Selecciona un archivo de hasta 2 MB.');
    return new Promise((resolve,reject)=>{const reader=new FileReader();reader.onerror=()=>reject(new Error('No se pudo leer el archivo.'));reader.onload=()=>resolve(String(reader.result).split(',')[1]);reader.readAsDataURL(file);});
  }
  function downloadAsset(asset){
    if(!['application/pdf','image/jpeg'].includes(asset.media_type))throw new Error('Formato de documento no válido.');
    const content=Uint8Array.from(atob(asset.content_base64),c=>c.charCodeAt(0));
    const url=URL.createObjectURL(new Blob([content],{type:asset.media_type}));const link=node('a','');link.href=url;link.download='documento-agecare.'+(asset.media_type==='application/pdf'?'pdf':'jpg');document.body.append(link);link.click();link.remove();setTimeout(()=>URL.revokeObjectURL(url),30000);
  }
  for(const kind of ['avatar','certificate']){
    $('professional-'+kind+'-form').addEventListener('submit',event=>{event.preventDefault();perform(async()=>{
      const file=event.target.elements.file.files[0],ticket=epoch;
      await api.saveProfessionalAsset(kind,{media_type:file?.type,content_base64:await fileData(file),share_with_families:kind==='certificate'&&$('professional-certificate-share').checked});
      if(!valid(ticket))return;event.target.reset();await loadAssets();say(kind==='avatar'?'Foto profesional guardada.':'Documento guardado como no verificado.');
    },'Guardando archivo…');});
    $('professional-'+kind+'-delete').addEventListener('click',()=>perform(async()=>{await api.deleteProfessionalAsset(kind);await loadAssets();say('Archivo profesional eliminado.');}));
  }
  $('professional-certificate-view').addEventListener('click',()=>perform(async()=>downloadAsset(await api.ownProfessionalAsset('certificate'))));
  $('market-search').addEventListener('submit',event=>{event.preventDefault();catalogPage=1;loadCatalog();});
  for(const [id,delta] of [['market-previous',-1],['market-next',1]])$(id).addEventListener('click',()=>{catalogPage=Math.max(1,catalogPage+delta);loadCatalog();});
  for(const [id,delta] of [['market-inbox-previous',-1],['market-inbox-next',1]])$(id).addEventListener('click',()=>{inboxPage=Math.max(1,inboxPage+delta);loadInbox();});
  for(const [id,delta] of [['market-history-previous',-1],['market-history-next',1]])$(id).addEventListener('click',()=>{historyPage=Math.max(1,historyPage+delta);loadHistory();});
  $('market-inbox-refresh').addEventListener('click',loadInbox);$('market-thread-refresh').addEventListener('click',()=>loadHistory());
  $('market-compose-cancel').addEventListener('click',()=>{$('market-compose').close();target=null;});
  $('market-start').addEventListener('submit',event=>{event.preventDefault();perform(async()=>{
    if(!target)return;const ticket=epoch,name=target.display_name,text=event.target.elements.text.value.trim();
    const data=await api.startInquiry({caregiver_id:target.caregiver_id,text,client_id:startId});if(!valid(ticket))return;
    if(data.existing&&!data.message_saved){
      if(['accepted','discarded'].includes(data.status)){$('market-compose').close();target=null;$('market-message').elements.text.value=text;inquiry=data;historyPage=1;showThread(name);await loadHistory(true);say('La conversación está cerrada. Conservamos tu texto; puedes reabrirla desde el historial.',true);return;}
      await api.sendInquiryMessage(data.inquiry_id,{text,client_id:startId});if(!valid(ticket))return;
    }
    $('market-compose').close();target=null;event.target.reset();inquiry=data;historyPage=1;showThread(name);
    await loadInbox();await loadHistory(true);say('Consulta enviada y guardada en la conversación.');
  },'Enviando consulta…');});
  $('market-message').addEventListener('submit',event=>{event.preventDefault();perform(async()=>{
    if(!inquiry)return;const ticket=epoch,id=inquiry.inquiry_id,text=event.target.elements.text.value.trim();
    if(!retry||retry.inquiry!==id||retry.text!==text)retry={inquiry:id,text,client_id:crypto.randomUUID()};
    await api.sendInquiryMessage(id,{text,client_id:retry.client_id});if(!valid(ticket))return;retry=null;event.target.reset();historyPage=1;await loadHistory();await loadInbox();say('Mensaje enviado.');
  },'Enviando mensaje…');});
  for(const [id,status] of [['market-accept','accepted'],['market-discard','discarded'],['market-reopen','pending']])$(id).addEventListener('click',()=>{
    if(context().busy||!inquiry)return;decision={id:inquiry.inquiry_id,status,version:inquiry.version,epoch};
    $('market-state-description').textContent=status==='pending'?'¿Reabrir la conversación? Se conservará el historial anterior.':status==='accepted'?'¿Aceptar esta disponibilidad y cerrar la consulta? Esto no realiza un pago ni incorpora a la persona al círculo.':'¿Descartar y cerrar esta consulta? Conservarás su historial.';$('market-state-dialog').showModal();
  });
  $('market-state-cancel').addEventListener('click',()=>{$('market-state-dialog').close();decision=null;});
  $('market-back').addEventListener('click',()=>{if(context().busy)return;threadOpen=false;inquiry=null;retry=null;$('market-message').reset();$('market-messages').replaceChildren();panels();loadInbox();document.querySelector('.shell-content').scrollTo({top:0,behavior:'instant'});});
  $('market-state-confirm').addEventListener('click',()=>{
    const chosen=decision;$('market-state-dialog').close();decision=null;if(!chosen||!valid(chosen.epoch))return;
    perform(async()=>{await api.changeInquiry(chosen.id,{status:chosen.status,version:chosen.version});if(!valid(chosen.epoch))return;await loadHistory();await loadInbox();say('Consulta '+labels[chosen.status].toLowerCase()+'.');});
  });
  return {open,reset};
}
