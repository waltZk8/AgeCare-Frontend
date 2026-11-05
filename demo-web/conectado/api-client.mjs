import {browserSession,sameSession,withSessionLock} from './browser-session.mjs';
export class ApiClient {
 constructor(origin,{fetchImpl=globalThis.fetch,timeout=90000,sessionStore}={}){
  const url=new URL(origin),loopback=url.protocol==='http:'&&['localhost','127.0.0.1','[::1]'].includes(url.hostname);
  if((url.protocol!=='https:'&&!loopback)||url.username||url.password||url.search||url.hash||url.pathname!=='/')throw new Error('Se requiere una conexión HTTPS.');
  this.base=url.origin+'/api/v1';this.fetch=fetchImpl.bind(globalThis);this.timeout=timeout;this.token=null;this.controllers=new Set();this.epoch=0;
  this.store=sessionStore===undefined?browserSession(()=>this.invalidate('SESSION_CHANGED')):sessionStore;
  this.identity=this.store?.read()||null;
 }
 resetLocal(){this.token=null;this.identity=null;this.epoch++;this.refreshing=null;for(const controller of this.controllers)controller.abort();this.controllers.clear();this.store?.pin(null);}
 sessionError(code='SESSION_CHANGED'){
  const error=new Error(code==='SESSION_CHANGED'?'La cuenta cambió en otra pestaña. Inicia sesión para continuar. La operación anterior no se reenviará.':'Tu sesión ya no está disponible. Inicia sesión para continuar.');error.code=code;error.status=409;error.cancelled=true;return error;
 }
 invalidate(code='SESSION_CHANGED'){
  const hadSession=Boolean(this.token||this.identity);this.resetLocal();if(hadSession)this.onSessionInvalidated?.(code);
 }
 assertCurrent(){if(this.identity&&this.store&&!this.store.matches(this.identity)){this.invalidate();throw this.sessionError();}}
 adopt(data,publish=false){
  if(typeof data.user_id==='string'&&typeof data.session_id==='string'){
   this.identity={user_id:data.user_id,session_id:data.session_id};this.store?.pin(this.identity);if(publish)this.store?.publish('login',this.identity);
  }
 }
 logout({remote=true}={}){
  const access=this.token,identity=this.identity;if(remote&&identity)this.store?.publish('logout',identity);this.resetLocal();
  if(!remote)return Promise.resolve(true);
  if(!access&&!identity)return Promise.resolve(true);
  const work=withSessionLock(async()=>{
   const controller=new AbortController(),timer=setTimeout(()=>controller.abort(),10000);
   try{
    const headers={'Content-Type':'application/json'};if(access)headers.Authorization='Bearer '+access;
    const response=await this.fetch(this.base+'/auth/logout',{method:'POST',credentials:'same-origin',headers,body:JSON.stringify(identity?{expected_user_id:identity.user_id,expected_session_id:identity.session_id}:{}),cache:'no-store',keepalive:true,signal:controller.signal});
    if(response.ok&&identity)this.store?.publish('logout',identity);return response.ok;
   }catch{return false;}finally{clearTimeout(timer);}
  });this.loggingOut=work;return work;
 }
 async reconcile(){
  if(!this.identity||!this.token)return;this.assertCurrent();const identity={...this.identity},epoch=this.epoch;
  await withSessionLock(async()=>{
   if(epoch!==this.epoch)return;const controller=new AbortController();this.controllers.add(controller);const timer=setTimeout(()=>controller.abort(),10000);
   try{const response=await this.fetch(this.base+'/auth/session',{credentials:'same-origin',cache:'no-store',signal:controller.signal});
    if(epoch!==this.epoch)return;if(!response.ok){if(response.status===401)this.invalidate('SESSION_EXPIRED');return;}
    const data=await response.json();if(!sameSession(identity,data))this.invalidate();
   }catch{}finally{clearTimeout(timer);this.controllers.delete(controller);}
  });
 }
 async refreshAccessToken(){
  if(this.refreshing)return this.refreshing;
  if(!this.identity&&this.store)return false;
  const identity=this.identity?{...this.identity}:null,epoch=this.epoch;
  const work=withSessionLock(async()=>{
   const controller=new AbortController();this.controllers.add(controller);const timer=setTimeout(()=>controller.abort(),15000);
   try{
    if(epoch!==this.epoch)return false;this.assertCurrent();
    const body=identity?{expected_user_id:identity.user_id,expected_session_id:identity.session_id}:{};
    const response=await this.fetch(this.base+'/auth/refresh',{method:'POST',credentials:'same-origin',headers:{'Content-Type':'application/json'},body:JSON.stringify(body),cache:'no-store',signal:controller.signal});
    if(!response.ok){if(response.status===409)this.invalidate();return false;}const data=await response.json();
    if(epoch!==this.epoch||typeof data.access_token!=='string'||!data.access_token)return false;
    if(identity&&!sameSession(identity,data)){this.invalidate();return false;}this.token=data.access_token;this.adopt(data);return true;
   }catch{return false;}finally{clearTimeout(timer);this.controllers.delete(controller);}
  });this.refreshing=work;
  try{return await work;}finally{if(this.refreshing===work)this.refreshing=null;}
 }
 async request(route,{method='GET',body,auth=true,query,retried=false}={}){
  if(!/^\/[a-z0-9/_-]+$/i.test(route))throw new Error('Ruta inválida.');
  if(auth){this.assertCurrent();if(!this.token)throw new Error('Inicia sesión para continuar.');}
  const url=new URL(this.base+route);if(query)for(const [key,value]of Object.entries(query))url.searchParams.set(key,value);
  const headers={'Content-Type':'application/json'};if(auth)headers.Authorization='Bearer '+this.token;
  const controller=new AbortController(),epoch=this.epoch;this.controllers.add(controller);const timer=setTimeout(()=>controller.abort(),this.timeout);
  try{
   const response=await this.fetch(url.href,{method,headers,body:body?JSON.stringify(body):undefined,signal:controller.signal,credentials:'same-origin',redirect:'error',cache:'no-store'});
   const data=await response.json().catch(()=>null);
   if(epoch!==this.epoch)throw this.sessionError();if(auth)this.assertCurrent();
   if(response.ok&&response.status===204)return {};
   if(!response.ok&&response.status===401&&auth&&!retried){
    if(this.token&&headers.Authorization!=='Bearer '+this.token)return this.request(route,{method,body,auth,query,retried:true});
    const renewed=await this.refreshAccessToken();if(renewed&&epoch===this.epoch)return this.request(route,{method,body,auth,query,retried:true});
    if(epoch!==this.epoch)throw this.sessionError();
   }
   if(!response.ok){
    if(response.status===401&&auth)this.invalidate('SESSION_EXPIRED');
    const fallback=[502,503,504].includes(response.status)?`El servidor no está disponible temporalmente (HTTP ${response.status}). Espera a que Render esté listo y vuelve a intentarlo.`:'No se pudo completar la operación.';
    const message=data?.error?.message;const error=new Error(message==='Protected deployment'?'El Preview requiere acceso de Vercel. Vuelve a abrir esta misma URL e inicia sesión en Vercel antes de reintentar.':message||fallback);error.status=response.status;error.code=data?.error?.code;throw error;
   }
   if(!data||typeof data!=='object')throw new Error('El servidor no devolvió una respuesta válida.');return data;
  }catch(error){
   if(epoch!==this.epoch){const cancelled=this.sessionError(error.code);cancelled.status=error.status;throw cancelled;}
   if(error.name==='AbortError'){
    if(route==='/auth/login')throw new Error('El inicio de sesión tardó demasiado. Comprueba que Render esté listo y vuelve a iniciar sesión.');
    if(route==='/auth/register')throw new Error('El registro tardó demasiado. Intenta iniciar sesión antes de volver a crear la cuenta.');
    throw new Error(method==='GET'?'La consulta tardó demasiado. Vuelve a intentarlo.':'La operación tardó demasiado. Actualiza el listado antes de repetir un guardado.');
   }
   if(error instanceof TypeError)throw new Error('No pudimos conectar. Comprueba tu conexión e inténtalo de nuevo.');throw error;
  }finally{clearTimeout(timer);this.controllers.delete(controller);}
 }
 async authenticate(route,body){
  if(this.loggingOut)await this.loggingOut;
  return withSessionLock(async()=>{this.resetLocal();const result=await this.request(route,{method:'POST',auth:false,body});
   if(typeof result.access_token!=='string'||!result.access_token)throw new Error('Respuesta de sesión inválida.');
   this.token=result.access_token;this.adopt(result,true);return result;
  });
 }
  login(email, password) { return this.authenticate('/auth/login', {email, password}); }
  register(body) { return this.authenticate('/auth/register', body); }
  registrationOptions() { return this.request('/auth/options', {auth:false}); }
  me() { return this.request('/users/me'); }
  notifications() { return this.request('/notifications'); }
  readNotification(key) { return this.request('/notifications/read',{method:'POST',body:{key}}); }
  pushConfig() { return this.request('/notifications/push/config'); }
  subscribePush(body) { return this.request('/notifications/push/subscriptions',{method:'POST',body}); }
  unsubscribePush() { return this.request('/notifications/push/subscriptions',{method:'DELETE'}); }
  professionalAssets() { return this.request('/marketplace/profile/assets'); }
  ownProfessionalAsset(kind) { return this.request(`/marketplace/profile/assets/${kind}`); }
  saveProfessionalAsset(kind,body) { return this.request(`/marketplace/profile/assets/${kind}`,{method:'PUT',body}); }
  deleteProfessionalAsset(kind) { return this.request(`/marketplace/profile/assets/${kind}`,{method:'DELETE'}); }
  professionalAsset(id,kind) { return this.request(`/marketplace/caregivers/${id}/assets/${kind}`); }
  updateMe(body) { return this.request('/users/me', {method:'PATCH',body}); }
  patients(page = 1) { return this.request('/patients', {query: {page, page_size: 20}}); }
  createPatient(body) { return this.request('/patients', {method: 'POST', body}); }
  archivedPatients(page=1) { return this.request('/patients',{query:{page,page_size:20,archived:true}}); }
  updatePatient(id,body) { return this.request(`/patients/${id}`,{method:'PATCH',body}); }
  archivePatient(id,version) { return this.request(`/patients/${id}/archive`,{method:'POST',body:{version}}); }
  restorePatient(id,version) { return this.request(`/patients/${id}/restore`,{method:'POST',body:{version}}); }
  patient(id) { return this.request(`/patients/${id}`); }
  assistant(id, text) { return this.request(`/patients/${id}/assistant/messages`, {method: 'POST', body: {text}}); }
  resendConfirmation() { return this.request('/auth/confirmation-email', {method:'POST'}); }
  confirmEmail(token) { return this.request('/auth/verify-email', {method:'POST',auth:false,body:{token}}); }
  members(id) { return this.request(`/patients/${id}/members`); }
  invite(id, body) { return this.request(`/patients/${id}/invitations`, {method:'POST',body}); }
  invitations(id,page=1) { return this.request(`/patients/${id}/invitations`,{query:{page}}); }
  previewInvitation(token) { return this.request('/invitations/preview',{method:'POST',body:{token}}); }
  acceptInvitation(token,expected_patient_id) { return this.request('/invitations/accept', {method:'POST',body:{token,expected_patient_id}}); }
  messages(id, page = 1) { return this.request(`/patients/${id}/messages`, {query:{page,page_size:30}}); }
  sendMessage(id,text,client_id) { return this.request(`/patients/${id}/messages`,{method:'POST',body:{text,client_id}}); }
  sendChatAttachment(id,body) { return this.request(`/patients/${id}/messages/attachments`,{method:'POST',body}); }
  chatAttachment(id,messageId) { return this.request(`/patients/${id}/messages/attachments/${messageId}`); }
  controls(id, page=1) { return this.request(`/patients/${id}/controls`, {query:{page}}); }
  createControl(id, body) { return this.request(`/patients/${id}/controls`, {method:'POST',body}); }
  updateControl(id, controlId, body) { return this.request(`/patients/${id}/controls/${controlId}`, {method:'PATCH',body}); }
  deleteControl(id, controlId, version) { return this.request(`/patients/${id}/controls/${controlId}`, {method:'DELETE',query:{version}}); }
  photos(id) { return this.request(`/patients/${id}/photos`); }
  medications(id,page=1) { return this.request(`/patients/${id}/medications`,{query:{page}}); }
  createMedication(id,body) { return this.request(`/patients/${id}/medications`,{method:'POST',body}); }
  editMedication(id,medication,body) { return this.request(`/patients/${id}/medications/${medication}`,{method:'PATCH',body}); }
  discontinueMedication(id,medication,version) { return this.request(`/patients/${id}/medications/${medication}/discontinue`,{method:'POST',body:{version}}); }
  doses(id,on,page=1) { return this.request(`/patients/${id}/doses`,{query:{on,page}}); }
  logDose(dose,body) { return this.request(`/doses/${dose}/log`,{method:'POST',body}); }
  latestVitals(id) { return this.request(`/patients/${id}/vitals/latest`); }
  simulateVitals(id,body) { return this.request(`/patients/${id}/vitals/batch`,{method:'POST',body}); }
  photo(id, photoId) { return this.request(`/patients/${id}/photos/${photoId}`); }
  uploadPhoto(id, body) { return this.request(`/patients/${id}/photos`, {method:'POST',body}); }
  deletePhoto(id, photoId) { return this.request(`/patients/${id}/photos/${photoId}`, {method:'DELETE'}); }
  marketProfile() { return this.request('/marketplace/profile'); }
  saveMarketProfile(body) { return this.request('/marketplace/profile', {method:'PUT',body}); }
  caregivers(page=1,q='') { return this.request('/marketplace/caregivers', {query:{page,q}}); }
  inquiries(page=1) { return this.request('/marketplace/inquiries', {query:{page}}); }
  startInquiry(body) { return this.request('/marketplace/inquiries', {method:'POST',body}); }
  inquiryMessages(id,page=1) { return this.request(`/marketplace/inquiries/${id}/messages`, {query:{page}}); }
  sendInquiryMessage(id,body) { return this.request(`/marketplace/inquiries/${id}/messages`, {method:'POST',body}); }
  changeInquiry(id,body) { return this.request(`/marketplace/inquiries/${id}`, {method:'PATCH',body}); }
  activities(id,on,page=1) { return this.request(`/patients/${id}/activities`, {query:{on,page}}); }
  createActivity(id,body) { return this.request(`/patients/${id}/activities`, {method:'POST',body}); }
  editActivity(id,activity,body) { return this.request(`/patients/${id}/activities/${activity}`, {method:'PATCH',body}); }
  activityStatus(id,activity,body) { return this.request(`/patients/${id}/activities/${activity}/status`, {method:'PATCH',body}); }
  deleteActivity(id,activity,version) { return this.request(`/patients/${id}/activities/${activity}`, {method:'DELETE',query:{version}}); }
}
