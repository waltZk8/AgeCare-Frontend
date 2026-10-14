import {ApiClient} from './api-client.mjs';
const $ = id => document.getElementById(id);
const api = new ApiClient(location.origin);
let page = 1, busy = false, detailVersion = 0;
const say = (message, error = false) => { $('status').textContent = message; $('status').classList.toggle('error', error); };
function clearAnswer() { $('answer').textContent = ''; $('sources').textContent = ''; $('answer-panel').hidden = true; }
function signedOut() {
  api.logout(); detailVersion++;
  document.body.dataset.signedIn = 'false';
  $('session').hidden = true; $('access').hidden = false;
  $('patients').replaceChildren(); $('patient-id').replaceChildren(); $('patient-details').hidden = true;
  $('patient-details').textContent = ''; $('name').textContent = 'Mi cuenta';
  for (const id of ['login', 'register', 'patient', 'assistant']) $(id).reset();
  clearAnswer(); page = 1; $('ask').disabled = true;
}
function setBusy(value) {
  busy = value;
  document.querySelectorAll('form button, #refresh, #next, #previous, .tabs button, .patient-card button').forEach(b => b.disabled = value);
  if (!value) {
    $('ask').disabled = !$('patient-id').value;
    $('previous').disabled = page <= 1;
    $('next').disabled = $('next').dataset.more !== 'true';
  }
}
async function perform(action, message = 'Procesando…') {
  if (busy) return;
  setBusy(true); say(message);
  const slow = setTimeout(() => say('El servicio está tardando. El primer acceso puede necesitar más tiempo.'), 12000);
  try { await action(); }
  catch (e) { if (e.status === 401 && !$('session').hidden) {signedOut(); say('Tu sesión expiró. Vuelve a iniciar sesión.', true);} else if (!e.cancelled) say(e.message, true); }
  finally {clearTimeout(slow); setBusy(false);}
}
async function detail() {
  const id = $('patient-id').value, version = ++detailVersion;
  clearAnswer(); $('patient-details').hidden = true; $('patient-details').textContent = ''; $('ask').disabled = !id || busy;
  if (!id) return;
  try {
    const record = await api.patient(id);
    if (version !== detailVersion || $('session').hidden) return;
    const conditions = record.conditions?.length ? record.conditions.join(', ') : 'Sin condiciones registradas.';
    $('patient-details').textContent = `Condiciones: ${conditions}\nNotas: ${record.notes || 'Sin notas registradas.'}`;
    $('patient-details').hidden = false;
  } catch (e) { if (e.status === 401) {signedOut(); say('Tu sesión expiró. Vuelve a iniciar sesión.', true);} else if (!e.cancelled) say(e.message, true); }
}
async function patients() {
  const selected = $('patient-id').value;
  const result = await api.patients(page);
  if (!Array.isArray(result.items)) throw new Error('El listado no pudo leerse.');
  $('patients').replaceChildren(); $('patient-id').replaceChildren();
  $('page-label').textContent = `Página ${page}`; $('next').dataset.more = String(result.items.length === 20);
  for (const item of result.items) {
    const card = document.createElement('article'); card.className = 'patient-card';
    const name = document.createElement('strong'); name.textContent = item.full_name;
    const birth = document.createElement('p'); birth.textContent = `Nacimiento: ${item.birth_date} · ${item.role === 'family' ? 'Familiar responsable' : 'Miembro del círculo'}`;
    const choose = document.createElement('button'); choose.type = 'button'; choose.className = 'secondary'; choose.textContent = 'Consultar ficha';
    choose.addEventListener('click', () => {if (busy) return; $('patient-id').value = item.patient_id; detail(); $('patient-id').focus({preventScroll: true});});
    card.append(name, birth, choose); $('patients').append(card);
    const option = document.createElement('option'); option.value = item.patient_id; option.textContent = item.full_name; $('patient-id').append(option);
  }
  if (!result.items.length) {
    $('patients').textContent = page === 1 ? 'Aún no tienes personas registradas. Añade una ficha de prueba para comenzar.' : 'No hay más registros en esta página.';
    const option = document.createElement('option'); option.value = ''; option.textContent = 'Sin personas en esta página'; $('patient-id').append(option);
  } else if (result.items.some(item => item.patient_id === selected)) $('patient-id').value = selected;
  await detail();
}
async function signedIn() {
  const user = await api.me();
  $('name').textContent = user.full_name;
  $('access').hidden = true; $('session').hidden = false;
  document.body.dataset.signedIn = 'true';
  $('login').reset(); $('register').reset(); page = 1;
  await patients(); say('Sesión iniciada. Tus registros están listos.');
}
function showForm(id) {
  if (busy) return;
  for (const name of ['login', 'register']) {$(name).hidden = name !== id; $(`show-${name}`).setAttribute('aria-selected', String(name === id));}
  $('login').reset(); $('register').reset(); say(id === 'login' ? 'Inicia sesión con tu cuenta registrada.' : 'Crea una cuenta con datos ficticios para probar.');
}
$('show-login').addEventListener('click', () => showForm('login'));
$('show-register').addEventListener('click', () => showForm('register'));
$('login').addEventListener('submit', e => {e.preventDefault(); perform(async () => {const data = Object.fromEntries(new FormData(e.target)); await api.login(data.email, data.password); await signedIn();}, 'Iniciando sesión…');});
$('register').addEventListener('submit', e => {e.preventDefault(); perform(async () => {
  const data = Object.fromEntries(new FormData(e.target));
  if (!/[a-zA-Z]/.test(data.password) || !/[0-9]/.test(data.password)) throw new Error('La contraseña debe incluir una letra y un número.');
  await api.register(data); await signedIn();
}, 'Creando tu cuenta…');});
$('patient').addEventListener('submit', e => {e.preventDefault(); perform(async () => {
  const data = Object.fromEntries(new FormData(e.target));
  const now = new Date(); const today = `${now.getFullYear()}-${String(now.getMonth()+1).padStart(2,'0')}-${String(now.getDate()).padStart(2,'0')}`;
  if (data.birth_date > today) throw new Error('La fecha de nacimiento no puede ser futura.');
  await api.createPatient(data); e.target.reset(); $('add-person').open = false; page = 1; await patients(); say('La ficha quedó guardada. Puedes volver a consultarla al iniciar sesión.');
}, 'Guardando ficha…');});
$('patient-id').addEventListener('change', detail);
$('assistant').addEventListener('submit', e => {e.preventDefault(); const id = $('patient-id').value;
  perform(async () => {
    clearAnswer(); const text = new FormData(e.target).get('text').trim();
    if (!text) throw new Error('Escribe una pregunta.');
    const result = await api.assistant(id, text);
    if (typeof result.answer !== 'string' || !result.answer.trim()) throw new Error('El asistente no devolvió una respuesta completa.');
    if ($('patient-id').value !== id) {say('Seleccionaste otra persona. Vuelve a consultar su ficha.'); return;}
    $('answer').textContent = result.answer;
    $('sources').textContent = 'Información utilizada: ' + (Array.isArray(result.sources) ? result.sources.join(', ') : 'ficha básica y notas');
    $('answer-panel').hidden = false; say('Respuesta recibida. Compruébala con la ficha original.');
  }, 'Consultando al asistente…');
});
$('refresh').addEventListener('click', () => perform(async () => {await patients(); say('Listado actualizado.');}));
$('previous').addEventListener('click', () => perform(async () => {page = Math.max(1, page - 1); await patients(); say('Listado actualizado.');}));
$('next').addEventListener('click', () => perform(async () => {page++; await patients(); say('Listado actualizado.');}));
$('logout').addEventListener('click', () => {signedOut(); say('Sesión cerrada en este dispositivo.');});

let prefs = {theme: 'light', size: 18};
try { const stored = JSON.parse(localStorage.getItem('agecare-connected-preferences')); if (stored?.theme === 'dark') prefs.theme = 'dark'; if (Number.isInteger(stored?.size) && stored.size >= 18 && stored.size <= 36 && stored.size % 2 === 0) prefs.size = stored.size; } catch {}
function applyPreferences() {
  document.documentElement.dataset.theme = prefs.theme; document.documentElement.style.fontSize = prefs.size + 'px';
  $('theme').textContent = prefs.theme === 'dark' ? 'Modo claro' : 'Modo oscuro';
  $('font-down').disabled = prefs.size === 18; $('font-up').disabled = prefs.size === 36;
  try {localStorage.setItem('agecare-connected-preferences', JSON.stringify(prefs));} catch {}
}
$('theme').addEventListener('click', () => {prefs.theme = prefs.theme === 'dark' ? 'light' : 'dark'; applyPreferences();});
$('font-down').addEventListener('click', () => {prefs.size = Math.max(18, prefs.size - 2); applyPreferences();});
$('font-up').addEventListener('click', () => {prefs.size = Math.min(36, prefs.size + 2); applyPreferences();});
applyPreferences();
