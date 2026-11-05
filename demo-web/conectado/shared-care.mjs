const $=id=>document.getElementById(id);

async function encodePhoto(file){
  if(!file || !['image/jpeg','image/png','image/webp'].includes(file.type))throw new Error('Selecciona una foto JPEG, PNG o WebP.');
  if(file.size>10*1024*1024)throw new Error('Selecciona una foto de hasta 10 MB.');
  const url=URL.createObjectURL(file),image=new Image();
  try{
    await new Promise((resolve,reject)=>{image.onload=resolve;image.onerror=()=>reject(new Error('No se pudo abrir la foto.'));image.src=url;});
    const scale=Math.min(1,1200/Math.max(image.naturalWidth,image.naturalHeight));
    const canvas=document.createElement('canvas');canvas.width=Math.max(1,Math.round(image.naturalWidth*scale));canvas.height=Math.max(1,Math.round(image.naturalHeight*scale));
    const ctx=canvas.getContext('2d');ctx.fillStyle='#fff';ctx.fillRect(0,0,canvas.width,canvas.height);ctx.drawImage(image,0,0,canvas.width,canvas.height);
    return canvas.toDataURL('image/jpeg',.78).split(',')[1];
  }finally{URL.revokeObjectURL(url);}
}

export function createSharedCareUI({api,context,perform,say,onError}){
  let view='',epoch=0,photos=[],photoIndex=0,controls=[],controlPage=1,editing=null,pendingDelete=null,loading=null,timer=null;
  const key=()=>`${context().account?.user_id||''}/${context().record?.patient_id||''}`;
  const valid=(ticket,identity,id)=>ticket===epoch && identity===key() && view===id;
  function clearPhoto(){ $('family-photo').removeAttribute('src');$('family-photo').hidden=true;$('photo-caption').textContent='';$('photo-delete').hidden=true; }
  function reset(){
    epoch++;view='';clearInterval(timer);timer=null;photos=[];controls=[];photoIndex=0;controlPage=1;editing=null;pendingDelete=null;
    $('control-form').reset();$('control-form').hidden=true;$('control-list').replaceChildren();$('control-save').textContent='Guardar control';$('control-cancel').hidden=true;
    $('photo-form').reset();$('photo-form').hidden=true;clearPhoto();$('photo-position').textContent='';$('photo-empty').hidden=false;
    for(const id of ['control-previous','control-next','photo-previous','photo-next'])$(id).disabled=true;
    if($('delete-record').open)$('delete-record').close();
  }
  function failure(error){if(error.status===401 || !error.cancelled)onError(error);}
  async function showPhoto(){
    const identity=key(),ticket=++epoch,photo=photos[photoIndex];clearPhoto();
    $('photo-empty').hidden=Boolean(photo);$('photo-previous').disabled=!photo || photoIndex===0;$('photo-next').disabled=!photo || photoIndex===photos.length-1;
    $('photo-position').textContent=photo?`${photoIndex+1} de ${photos.length}`:'';
    if(!photo)return;
    $('photo-caption').textContent=photo.caption;$('family-photo').alt=photo.caption;
    try{
      const data=await api.photo(context().record.patient_id,photo.photo_id);
      if(!valid(ticket,identity,'photos'))return;
      if(data.media_type!=='image/jpeg' || typeof data.image_base64!=='string' || !/^[A-Za-z0-9+/]+={0,2}$/.test(data.image_base64))throw new Error('La foto no tiene un formato válido.');
      $('family-photo').src='data:image/jpeg;base64,'+data.image_base64;$('family-photo').hidden=false;$('photo-delete').hidden=!photo.can_delete;
    }catch(error){if(valid(ticket,identity,'photos'))failure(error);}
  }
  async function loadPhotos(){
    const identity=key(),ticket=++epoch,record=context().record;
    $('photo-form').hidden=true;
    if(!record){photos=[];clearPhoto();$('photo-empty').hidden=false;$('photo-empty').textContent='Selecciona una persona para ver las fotos de su círculo.';return;}
    try{
      const data=await api.photos(record.patient_id);if(!valid(ticket,identity,'photos'))return;
      if(!Array.isArray(data.items))throw new Error('Las fotos no pudieron consultarse.');
      photos=data.items;photoIndex=Math.min(photoIndex,Math.max(0,photos.length-1));$('photo-form').hidden=!data.can_upload;
      $('photo-empty').textContent='Todavía no hay fotos. Familia o Cuidador pueden añadir recuerdos cuando el servidor autorice su rol.';
      await showPhoto();
    }catch(error){if(valid(ticket,identity,'photos'))failure(error);}
  }
  function cancelEdit(){editing=null;$('control-form').reset();$('control-save').textContent='Guardar control';$('control-cancel').hidden=true;}
  function requestDelete(type,row){if(context().busy)return;pendingDelete={type,row,identity:key()};$('delete-description').textContent=type==='photo'?'¿Eliminar esta foto del círculo? Los demás integrantes dejarán de verla.':'¿Eliminar este control del círculo?';$('delete-record').showModal();}
  async function loadControls(){
    const identity=key(),ticket=epoch,record=context().record;
    const requestKey=`${ticket}/${identity}/${controlPage}`;if(loading===requestKey)return;
    $('control-form').hidden=true;
    if(!record){$('control-empty').textContent='Selecciona una persona para consultar sus controles.';$('control-empty').hidden=false;return;}
    loading=requestKey;
    try{
      const data=await api.controls(record.patient_id,controlPage);if(!valid(ticket,identity,'calendar'))return;
      if(!Array.isArray(data.items))throw new Error('Los controles no pudieron consultarse.');
      controls=data.items;$('control-list').replaceChildren();$('control-form').hidden=!data.can_edit;$('control-empty').hidden=controls.length>0;
      $('control-empty').textContent='Aún no hay controles registrados en esta página.';$('control-page').textContent=`Página ${controlPage}`;
      $('control-previous').disabled=controlPage===1;$('control-next').disabled=!data.has_more;
      for(const row of controls){
        const card=document.createElement('article');card.className='shared-control';
        const time=document.createElement('time');time.dateTime=row.control_date;time.textContent=new Intl.DateTimeFormat('es-CL',{dateStyle:'long',timeZone:'UTC'}).format(new Date(row.control_date+'T12:00:00Z'));
        const note=document.createElement('p');note.textContent=row.notes;card.append(time,note);
        if(data.can_edit){
          const actions=document.createElement('div');actions.className='record-actions';
          const edit=document.createElement('button');edit.type='button';edit.className='secondary';edit.textContent='Editar';
          edit.addEventListener('click',()=>{if(context().busy)return;editing=row;$('control-form').elements.control_date.value=row.control_date;$('control-form').elements.notes.value=row.notes;$('control-save').textContent='Guardar cambios';$('control-cancel').hidden=false;$('control-form').elements.control_date.focus({preventScroll:true});});
          const remove=document.createElement('button');remove.type='button';remove.className='secondary';remove.textContent='Eliminar';remove.addEventListener('click',()=>requestDelete('control',row));
          actions.append(edit,remove);card.append(actions);
        }
        $('control-list').append(card);
      }
    }catch(error){if(valid(ticket,identity,'calendar'))failure(error);}
    finally{if(loading===requestKey)loading=null;}
  }
  function open(id){
    view=id;epoch++;clearInterval(timer);timer=null;
    if(id==='photos')loadPhotos();
    if(id==='calendar'){loadControls();timer=setInterval(()=>{if(view==='calendar' && !editing && !$('control-form').elements.notes.value && !document.hidden)loadControls();},15000);}
  }
  function contextChanged(){const current=view;reset();view=current;if(view==='photos')loadPhotos();if(view==='calendar')loadControls();}
  $('photos-refresh').addEventListener('click',loadPhotos);
  $('photo-previous').addEventListener('click',()=>{photoIndex=Math.max(0,photoIndex-1);showPhoto();});
  $('photo-next').addEventListener('click',()=>{photoIndex=Math.min(photos.length-1,photoIndex+1);showPhoto();});
  $('photo-delete').addEventListener('click',()=>{if(photos[photoIndex])requestDelete('photo',photos[photoIndex]);});
  $('photo-form').addEventListener('submit',event=>{event.preventDefault();perform(async()=>{
    const record=context().record,identity=key();if(!record)throw new Error('Selecciona una persona.');
    const form=event.target,caption=form.elements.caption.value.trim(),encoded=await encodePhoto(form.elements.photo.files[0]);
    if(identity!==key())return;
    await api.uploadPhoto(record.patient_id,{caption,image_base64:encoded});if(identity!==key())return;
    form.reset();photoIndex=0;await loadPhotos();say('Foto compartida con el círculo.');
  },'Guardando foto…');});
  $('controls-refresh').addEventListener('click',loadControls);
  $('control-previous').addEventListener('click',()=>{cancelEdit();controlPage=Math.max(1,controlPage-1);loadControls();});
  $('control-next').addEventListener('click',()=>{cancelEdit();controlPage++;loadControls();});
  $('control-cancel').addEventListener('click',cancelEdit);
  $('control-form').addEventListener('submit',event=>{event.preventDefault();perform(async()=>{
    const record=context().record,identity=key();if(!record)throw new Error('Selecciona una persona.');
    const data=Object.fromEntries(new FormData(event.target));
    if(editing)await api.updateControl(record.patient_id,editing.control_id,{...data,version:editing.version});else await api.createControl(record.patient_id,data);
    if(identity!==key())return;cancelEdit();await loadControls();say('Control guardado y compartido con el círculo.');
  },'Guardando control…');});
  $('delete-cancel').addEventListener('click',()=>{$('delete-record').close();pendingDelete=null;});
  $('delete-confirm').addEventListener('click',()=>{
    const chosen=pendingDelete;$('delete-record').close();pendingDelete=null;
    if(!chosen || chosen.identity!==key())return;
    perform(async()=>{
      const record=context().record;
      if(chosen.type==='photo'){await api.deletePhoto(record.patient_id,chosen.row.photo_id);await loadPhotos();say('Foto eliminada.');}
      else{await api.deleteControl(record.patient_id,chosen.row.control_id,chosen.row.version);cancelEdit();await loadControls();say('Control eliminado.');}
    },'Eliminando…');
  });
  return {open,reset,contextChanged};
}
