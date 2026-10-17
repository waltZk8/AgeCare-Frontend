export class ApiClient {
  constructor(origin, {fetchImpl = globalThis.fetch, timeout = 90000} = {}) {
    const url = new URL(origin);
    const loopback = url.protocol === 'http:' && ['localhost', '127.0.0.1', '[::1]'].includes(url.hostname);
    if ((url.protocol !== 'https:' && !loopback) || url.username || url.password || url.search || url.hash || url.pathname !== '/') throw new Error('Se requiere una conexión HTTPS.');
    this.base = url.origin + '/api/v1'; this.fetch = fetchImpl.bind(globalThis); this.timeout = timeout;
    this.token = null; this.controllers = new Set(); this.epoch = 0;
  }
  logout() { this.token = null; this.epoch++; for (const c of this.controllers) c.abort(); this.controllers.clear(); }
  async request(route, {method = 'GET', body, auth = true, query} = {}) {
    if (!/^\/[a-z0-9/_-]+$/i.test(route)) throw new Error('Ruta inválida.');
    if (auth && !this.token) throw new Error('Inicia sesión para continuar.');
    const url = new URL(this.base + route);
    if (query) for (const [key, value] of Object.entries(query)) url.searchParams.set(key, value);
    const headers = {'Content-Type': 'application/json'};
    if (auth) headers.Authorization = 'Bearer ' + this.token;
    const controller = new AbortController(), epoch = this.epoch;
    this.controllers.add(controller);
    const timer = setTimeout(() => controller.abort(), this.timeout);
    try {
      const r = await this.fetch(url.href, {method, headers, body: body ? JSON.stringify(body) : undefined, signal: controller.signal, credentials: 'same-origin', redirect: 'error', cache: 'no-store'});
      const data = await r.json().catch(() => null);
      if (epoch !== this.epoch) { const e = new Error('Sesión cerrada.'); e.cancelled = true; throw e; }
      if (r.ok && r.status === 204) return {};
      if (!r.ok) { if (r.status === 401 && auth) this.logout(); const message = data?.error?.message; const fallback = [502,503,504].includes(r.status) ? `El servidor no está disponible temporalmente (HTTP ${r.status}). Espera a que Render esté listo y vuelve a intentarlo.` : 'No se pudo completar la operación.'; const e = new Error(message === 'Protected deployment' ? 'El Preview requiere acceso de Vercel. Vuelve a abrir esta misma URL e inicia sesión en Vercel antes de reintentar.' : message || fallback); e.status = r.status; throw e; }
      if (!data || typeof data !== 'object') throw new Error('El servidor no devolvió una respuesta válida.');
      return data;
    } catch (e) {
      if (epoch !== this.epoch) { const cancelled = new Error('Sesión cerrada.'); cancelled.cancelled = true; cancelled.status = e.status; throw cancelled; }
      if (e.name === 'AbortError') {
        if (route === '/auth/login') throw new Error('El inicio de sesión tardó demasiado. Comprueba que Render esté listo y vuelve a iniciar sesión.');
        if (route === '/auth/register') throw new Error('El registro tardó demasiado. Intenta iniciar sesión antes de volver a crear la cuenta.');
        throw new Error(method === 'GET' ? 'La consulta tardó demasiado. Vuelve a intentarlo.' : 'La operación tardó demasiado. Actualiza el listado antes de repetir un guardado.');
      }
      if (e instanceof TypeError) throw new Error('No pudimos conectar. Comprueba tu conexión e inténtalo de nuevo.');
      throw e;
    } finally {clearTimeout(timer); this.controllers.delete(controller);}
  }
  async authenticate(route, body) {
    this.logout();
    const result = await this.request(route, {method: 'POST', auth: false, body});
    if (typeof result.access_token !== 'string' || !result.access_token) throw new Error('Respuesta de sesión inválida.');
    this.token = result.access_token; return result;
  }
  login(email, password) { return this.authenticate('/auth/login', {email, password}); }
  register(body) { return this.authenticate('/auth/register', body); }
  registrationOptions() { return this.request('/auth/options', {auth:false}); }
  me() { return this.request('/users/me'); }
  patients(page = 1) { return this.request('/patients', {query: {page, page_size: 20}}); }
  createPatient(body) { return this.request('/patients', {method: 'POST', body}); }
  patient(id) { return this.request(`/patients/${id}`); }
  wearable(id,on,page=1) { return this.request(`/patients/${id}/wearable`, {query:{on,page}}); }
  configureWearable(id,body) { return this.request(`/patients/${id}/wearable/configuration`, {method:'PUT',body}); }
  syncWearable(id,body) { return this.request(`/patients/${id}/wearable/sync`, {method:'POST',body}); }
  assistant(id, text) { return this.request(`/patients/${id}/assistant/messages`, {method: 'POST', body: {text}}); }
  resendConfirmation() { return this.request('/auth/confirmation-email', {method:'POST'}); }
  confirmEmail(token) { return this.request('/auth/verify-email', {method:'POST',auth:false,body:{token}}); }
  members(id) { return this.request(`/patients/${id}/members`); }
  invite(id, body) { return this.request(`/patients/${id}/invitations`, {method:'POST',body}); }
  acceptInvitation(token) { return this.request('/invitations/accept', {method:'POST',body:{token}}); }
  messages(id, page = 1) { return this.request(`/patients/${id}/messages`, {query:{page,page_size:30}}); }
  sendMessage(id, text) { return this.request(`/patients/${id}/messages`, {method:'POST',body:{text}}); }
  controls(id, page=1) { return this.request(`/patients/${id}/controls`, {query:{page}}); }
  createControl(id, body) { return this.request(`/patients/${id}/controls`, {method:'POST',body}); }
  updateControl(id, controlId, body) { return this.request(`/patients/${id}/controls/${controlId}`, {method:'PATCH',body}); }
  deleteControl(id, controlId, version) { return this.request(`/patients/${id}/controls/${controlId}`, {method:'DELETE',query:{version}}); }
  photos(id) { return this.request(`/patients/${id}/photos`); }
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
