const $=id=>document.getElementById(id);
const labels={pending:'Pendiente',responded:'Respondida',accepted:'Aceptada',discarded:'Descartada'};
const node=(tag,text,className)=>{const el=document.createElement(tag);el.textContent=text;if(className)el.className=className;return el;};

export function createMarketplaceUI({api,context,perform,say,onError}){
  let active=false,epoch=0,timer=null,profileVersion=0,catalogPage=1,inboxPage=1,historyPage=1,threadOpen=false,mode='';
  let inquiry=null,target=null,startId=null,retry=null,decision=null,inboxSnapshot='';
  const generations={catalog:0,inbox:0,history:0,profile:0};
  const valid=ticket=>active && epoch===ticket && context().account;
  const fail=error=>{if(error.status===404)say('Este módulo aún no está disponible en el servidor o el registro dejó de estar disponible.',true);else onError(error);};
  function reset(){
    active=false;epoch++;clearInterval(timer);timer=null;inquiry=null;target=null;retry=null;decision=null;profileVersion=0;catalogPage=inboxPage=historyPage=1;threadOpen=false;inboxSnapshot='';
    for(const id of ['market-profile','market-search','market-start','market-message'])$(id).reset();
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
        const button=node('button','Consultar','primary');button.type='button';button.addEventListener('click',()=>{
          if(context().busy)return;target=row;startId=crypto.randomUUID();$('market-start').reset();$('market-recipient').textContent=row.display_name;$('market-compose').showModal();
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
      const box=$('market-messages'),oldScroll=box.scrollTop,atBottom=box.scrollHeight-box.scrollTop-box.clientHeight<48;
      inquiry={...inquiry,...data};box.replaceChildren();
      for(const row of data.items){const card=node('article','','circle-message'+(row.is_mine?' mine':''));card.append(node('strong',row.is_mine?'Tú':'Otra persona'),node('p',row.text),node('small',new Date(row.created_at).toLocaleString('es-CL')));box.append(card);}
      box.scrollTop=focus||atBottom?box.scrollHeight:oldScroll;
      $('market-state').textContent=labels[data.status]||data.status;
      const closed=['accepted','discarded'].includes(data.status);$('market-message').hidden=closed;$('market-closed').hidden=!closed;
      $('market-accept').hidden=!data.can_accept;$('market-discard').hidden=closed;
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
  $('market-search').addEventListener('submit',event=>{event.preventDefault();catalogPage=1;loadCatalog();});
  for(const [id,delta] of [['market-previous',-1],['market-next',1]])$(id).addEventListener('click',()=>{catalogPage=Math.max(1,catalogPage+delta);loadCatalog();});
  for(const [id,delta] of [['market-inbox-previous',-1],['market-inbox-next',1]])$(id).addEventListener('click',()=>{inboxPage=Math.max(1,inboxPage+delta);loadInbox();});
  for(const [id,delta] of [['market-history-previous',-1],['market-history-next',1]])$(id).addEventListener('click',()=>{historyPage=Math.max(1,historyPage+delta);loadHistory();});
  $('market-inbox-refresh').addEventListener('click',loadInbox);$('market-thread-refresh').addEventListener('click',()=>loadHistory());
  $('market-compose-cancel').addEventListener('click',()=>{$('market-compose').close();target=null;});
  $('market-start').addEventListener('submit',event=>{event.preventDefault();perform(async()=>{
    if(!target)return;const ticket=epoch,name=target.display_name,data=await api.startInquiry({caregiver_id:target.caregiver_id,text:event.target.elements.text.value.trim(),client_id:startId});
    if(!valid(ticket))return;$('market-compose').close();target=null;inquiry=data;historyPage=1;showThread(name);
    await loadInbox();await loadHistory(true);say(data.existing?'Ya tenías una consulta con esta persona. Se abrió su historial; no se repitió el mensaje.':'Consulta enviada. La respuesta aparecerá aquí.');
  },'Enviando consulta…');});
  $('market-message').addEventListener('submit',event=>{event.preventDefault();perform(async()=>{
    if(!inquiry)return;const ticket=epoch,id=inquiry.inquiry_id,text=event.target.elements.text.value.trim();
    if(!retry||retry.inquiry!==id||retry.text!==text)retry={inquiry:id,text,client_id:crypto.randomUUID()};
    await api.sendInquiryMessage(id,{text,client_id:retry.client_id});if(!valid(ticket))return;retry=null;event.target.reset();historyPage=1;await loadHistory();await loadInbox();say('Mensaje enviado.');
  },'Enviando mensaje…');});
  for(const [id,status] of [['market-accept','accepted'],['market-discard','discarded']])$(id).addEventListener('click',()=>{
    if(context().busy||!inquiry)return;decision={id:inquiry.inquiry_id,status,version:inquiry.version,epoch};
    $('market-state-description').textContent=status==='accepted'?'¿Aceptar esta disponibilidad y cerrar la consulta? Esto no realiza un pago ni incorpora a la persona al círculo.':'¿Descartar y cerrar esta consulta? Conservarás su historial.';$('market-state-dialog').showModal();
  });
  $('market-state-cancel').addEventListener('click',()=>{$('market-state-dialog').close();decision=null;});
  $('market-back').addEventListener('click',()=>{if(context().busy)return;threadOpen=false;inquiry=null;retry=null;$('market-message').reset();$('market-messages').replaceChildren();panels();loadInbox();document.querySelector('.shell-content').scrollTo({top:0,behavior:'instant'});});
  $('market-state-confirm').addEventListener('click',()=>{
    const chosen=decision;$('market-state-dialog').close();decision=null;if(!chosen||!valid(chosen.epoch))return;
    perform(async()=>{await api.changeInquiry(chosen.id,{status:chosen.status,version:chosen.version});if(!valid(chosen.epoch))return;await loadHistory();await loadInbox();say('Consulta '+labels[chosen.status].toLowerCase()+'.');});
  });
  return {open,reset};
}
