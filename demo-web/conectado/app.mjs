import {ApiClient} from './api-client.mjs';
const $ = id => document.getElementById(id);
const api = new ApiClient(location.origin);
let page = 1, busy = false, detailVersion = 0;
const navigation = [['today','🏡','Inicio'],['health','❤️','Salud'],['routine','🗓️','Rutina'],['chat','💬','Familia'],['marketplace','🤝','Cuidadoras'],['more','⋯','Más']];
const views = {
  today:['🏡','Inicio','Observa, coordina y acompaña.'],
  health:['❤️','Salud','Fichas básicas y notas de las personas a tu cuidado.'],
  assistant:['✨','Asistente AgeCare','Consulta la información registrada.'],
  more:['⋯','Más','Herramientas para acompañar el cuidado.'],
  accessibility:['♿','Accesibilidad','Ajusta la lectura a tu comodidad.'],
  account:['👤','Mi cuenta','Tu perfil y acceso al círculo de cuidado.'],
  about:['💛','Acerca de AgeCare','El cuidado, en un mismo lugar.'],
  routine:['🗓️','Rutina','Actividades y organización del día.'],
  calendar:['📅','Calendario','Controles y encuentros.'],
  chat:['💬','Familia','Contacto con el círculo de cuidado.'],
  marketplace:['🤝','Cuidadoras','Acompañamiento y coordinación.'],
  medications:['💊','Medicinas','Plan de medicamentos y confirmaciones.'],
  photos:['🖼️','Fotos','Recuerdos compartidos.'],
  entertainment:['🎈','Diversión','Juegos y actividades.'],
  notifications:['🔔','Notificaciones','Avisos del círculo de cuidado.']
};
const pending = {
  routine:'La rutina compartida se habilitará en una próxima etapa. Por ahora puedes guardar información en las notas de la ficha.',
  calendar:'El calendario compartido se habilitará en una próxima etapa. Las fechas escritas en las notas pueden consultarse con el asistente; todavía no generan citas ni recordatorios.',
  chat:'El chat del círculo se habilitará en una próxima etapa, junto con las invitaciones a sus integrantes.',
  marketplace:'Las consultas a cuidadoras se habilitarán en una próxima etapa. Todavía no puedes contactar ni contratar desde esta pantalla.',
  medications:'El plan de medicamentos se habilitará en una próxima etapa. Esta pantalla todavía no registra dosis ni administraciones.',
  photos:'Las fotos compartidas se habilitarán en una próxima etapa.',
  notifications:'Los avisos y recordatorios se habilitarán en una próxima etapa. Todavía no se envían notificaciones desde esta cuenta.'
};
const games = AgeCareGames.create();
function renderGames(focus) {
  $('games').innerHTML = games.html().replaceAll('src="assets/','src="/assets/');
  $('games').querySelectorAll('.puzzle-piece').forEach(piece=>piece.draggable=true);
  if (focus) {
    const buttons=Array.from($('games').querySelectorAll('button'));
    let button=buttons.find(item=>item.dataset.action===focus.action && item.dataset.id===focus.id && item.dataset.index===focus.index && !item.disabled);
    if (!button && focus.action==='game-dot') button=buttons.find(item=>item.dataset.action==='game-dot' && item.dataset.index===String(games.snapshot().next));
    if (!button) button=buttons.find(item=>item.dataset.action==='game-puzzle-reset');
    button?.focus({preventScroll:true});
  }
}
$('games').addEventListener('click',event=>{
  const button = event.target.closest('button[data-action]');
  if (!button || !button.dataset.action.startsWith('game-')) return;
  const focus={action:button.dataset.action,id:button.dataset.id,index:button.dataset.index};
  games.act(button.dataset.action,{id:button.dataset.id,index:button.dataset.index}); renderGames(focus);
});
let draggedPiece = null;
$('games').addEventListener('dragstart',event=>{const piece=event.target.closest('.puzzle-piece'); if(piece) draggedPiece=Number(piece.dataset.index);});
$('games').addEventListener('dragover',event=>{if(event.target.closest('.puzzle-piece')) event.preventDefault();});
$('games').addEventListener('drop',event=>{const piece=event.target.closest('.puzzle-piece');if(piece && draggedPiece !== null){event.preventDefault();games.swap(draggedPiece,Number(piece.dataset.index));draggedPiece=null;renderGames();}});
for (const target of ['nav','mobile-nav']) {
  for (const [id,icon,label] of navigation) {
    const button = document.createElement('button'); button.type = 'button'; button.dataset.page = id;
    const symbol = document.createElement('span'); symbol.textContent = icon; symbol.setAttribute('aria-hidden','true');
    const text = document.createElement('span'); text.className = 'nav-label'; text.textContent = label; button.append(symbol,text); $(target).append(button);
  }
}
function showView(id, focus = true) {
  if (!views[id]) return;
  const [icon,title,description] = views[id];
  const active = pending[id] ? 'pending' : id;
  if (id === 'entertainment') renderGames();
  document.querySelectorAll('[data-view]').forEach(view => view.hidden = view.dataset.view !== active);
  $('page-icon').textContent = icon; $('page-title').textContent = title; $('page-description').textContent = description;
  if (pending[id]) {$('pending-title').textContent = title; $('pending-message').textContent = pending[id];}
  const menu = navigation.some(([key])=>key === id) ? id : ['calendar'].includes(id) ? 'routine' : 'more';
  document.querySelectorAll('#nav button, #mobile-nav button').forEach(button => {
    const selected = button.dataset.page === menu; button.classList.toggle('active',selected);
    if (selected) button.setAttribute('aria-current','page'); else button.removeAttribute('aria-current');
  });
  if (id === 'accessibility') $('session-preferences').append($('preferences'));
  document.body.dataset.menuOpen = 'false'; $('menu-toggle').setAttribute('aria-expanded','false');
  if (focus) {$('page-title').focus({preventScroll:true}); $('page-title').scrollIntoView({block:'start'});}
}
document.querySelectorAll('[data-page]').forEach(button => button.addEventListener('click',()=>{if (!busy && !$('session').hidden) showView(button.dataset.page);}));
$('menu-toggle').addEventListener('click',()=>{const open=document.body.dataset.menuOpen !== 'true'; document.body.dataset.menuOpen=String(open); $('menu-toggle').setAttribute('aria-expanded',String(open));});
const say = (message, error = false) => { $('status').textContent = message; $('status').classList.toggle('error', error); };
function clearAnswer() { $('answer').textContent = ''; $('sources').textContent = ''; $('answer-panel').hidden = true; }
function signedOut() {
  api.logout(); detailVersion++;
  document.body.dataset.signedIn = 'false';
  document.body.dataset.menuOpen = 'false'; $('menu-toggle').setAttribute('aria-expanded','false');
  $('entry').insertBefore($('status'),$('access')); $('access-topbar').append($('preferences'));
  document.querySelector('.skip-link').href = '#access-title';
  $('session').hidden = true; $('access').hidden = false;
  $('patients').replaceChildren(); $('patient-id').replaceChildren(); $('patient-details').hidden = true;
  $('patient-details').textContent = ''; $('name').textContent = 'Mi cuenta';
  $('account-name').textContent = ''; $('account-email').textContent = '';
  $('home-person').textContent = 'Tu círculo de cuidado'; $('home-notes').textContent = 'Añade una ficha para comenzar.'; $('home-count').textContent = 'Sin registros en esta página.';
  $('assistant-person').textContent = 'Selecciona una persona para consultar.'; $('person-avatar').textContent = 'AC'; $('no-record').hidden = false;
  for (const id of ['login', 'register', 'patient', 'assistant']) $(id).reset();
  clearAnswer(); page = 1; $('ask').disabled = true;
}
function setBusy(value) {
  busy = value;
  document.querySelectorAll('form button, #refresh, #next, #previous, .tabs button, .patient-card button, [data-page], #patient-id').forEach(b => b.disabled = value);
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
  $('no-record').hidden = false; $('assistant-person').textContent = 'Selecciona una persona para consultar.';
  $('home-person').textContent = 'Tu círculo de cuidado'; $('home-notes').textContent = 'Selecciona una ficha para consultar sus notas.'; $('person-avatar').textContent = 'AC';
  if (!id) return;
  try {
    const record = await api.patient(id);
    if (version !== detailVersion || $('session').hidden) return;
    const conditions = record.conditions?.length ? record.conditions.join(', ') : 'Sin condiciones registradas.';
    $('patient-details').textContent = `Condiciones: ${conditions}\nNotas: ${record.notes || 'Sin notas registradas.'}`;
    $('patient-details').hidden = false;
    $('no-record').hidden = true; $('home-person').textContent = record.full_name;
    $('home-notes').textContent = record.notes || 'Sin notas registradas.'; $('assistant-person').textContent = `Consulta sobre ${record.full_name}`;
    $('person-avatar').textContent = record.full_name.trim().split(/\s+/).slice(0,2).map(word=>word[0]).join('').toUpperCase();
  } catch (e) { if (e.status === 401) {signedOut(); say('Tu sesión expiró. Vuelve a iniciar sesión.', true);} else if (!e.cancelled) say(e.message, true); }
}
async function patients() {
  const selected = $('patient-id').value;
  const result = await api.patients(page);
  if (!Array.isArray(result.items)) throw new Error('El listado no pudo leerse.');
  $('patients').replaceChildren(); $('patient-id').replaceChildren();
  $('page-label').textContent = `Página ${page}`; $('next').dataset.more = String(result.items.length === 20);
  $('home-count').textContent = result.items.length ? `${result.items.length} ${result.items.length === 1 ? 'persona registrada' : 'personas registradas'} en esta página.` : 'Sin registros en esta página.';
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
  $('account-name').textContent = user.full_name; $('account-email').textContent = user.email || '';
  $('session-status').append($('status')); $('session-preferences').append($('preferences'));
  document.querySelector('.skip-link').href = '#page-title';
  $('access').hidden = true; $('session').hidden = false;
  document.body.dataset.signedIn = 'true';
  $('login').reset(); $('register').reset(); page = 1;
  await patients(); showView('today',false); say('Sesión iniciada. Tus registros están listos.');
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
  document.documentElement.dataset.largeText = String(prefs.size >= 26);
  $('theme').textContent = prefs.theme === 'dark' ? 'Modo claro' : 'Modo oscuro';
  $('font-down').disabled = prefs.size === 18; $('font-up').disabled = prefs.size === 36;
  try {localStorage.setItem('agecare-connected-preferences', JSON.stringify(prefs));} catch {}
}
$('theme').addEventListener('click', () => {prefs.theme = prefs.theme === 'dark' ? 'light' : 'dark'; applyPreferences();});
$('font-down').addEventListener('click', () => {prefs.size = Math.max(18, prefs.size - 2); applyPreferences();});
$('font-up').addEventListener('click', () => {prefs.size = Math.min(36, prefs.size + 2); applyPreferences();});
applyPreferences();
