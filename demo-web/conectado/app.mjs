import {ApiClient} from './api-client.mjs';
import {createCircleUI,roleLabels} from './circle.mjs';
import {createComfortUI} from './comfort.mjs';
import {createSharedCareUI} from './shared-care.mjs';
import {createMarketplaceUI} from './marketplace.mjs';
import {createRoutineUI} from './routine.mjs';
import {createWearableUI} from './wearable.mjs';
const $ = id => document.getElementById(id);
const api = new ApiClient(location.origin);
let page = 1, busy = false, detailVersion = 0;
let account=null,records=new Map(),currentView='today',hasCareMembership=false;
const caregiverEntryNavigation=[['marketplace','💬','Consultas'],['caregiver-profile','🤝','Mi perfil'],['account','👤','Mi cuenta'],['accessibility','♿','Accesibilidad']];
const caregiverEntryViews=new Set(caregiverEntryNavigation.map(([id])=>id));
const caregiverWaiting=()=>account?.profile_role==='caregiver' && !hasCareMembership;
let navigation = [['today','🏡','Inicio'],['health','❤️','Salud'],['routine','🗓️','Rutina'],['chat','💬','Chat'],['marketplace','🤝','Cuidadoras'],['more','⋯','Más']];
const roleNavigation={
  family:navigation,
  caregiver:[['today','🌤️','Turno'],['health','❤️','Salud'],['routine','🗓️','Rutina'],['chat','💬','Chat'],['marketplace','🤝','Consultas'],['more','⋯','Más']],
  doctor:[['today','🩺','Resumen'],['health','❤️','Salud'],['medications','💊','Medicinas'],['calendar','📅','Agenda'],['chat','💬','Chat'],['more','⋯','Más']],
  elder:[['today','🏡','Inicio'],['chat','💬','Chat'],['routine','🗓️','Mi día'],['entertainment','🎈','Diversión'],['more','⋯','Más']]
};
function applyRole(){
  const record=records.get($('patient-id').value),role=record?.role || account?.profile_role || 'family';
  const label=roleLabels[role] || 'Integrante';
  const waiting=caregiverWaiting();document.body.dataset.caregiverWaiting=String(waiting);
  document.body.dataset.profile=role;
  $('role-label').textContent=label;$('profile-description').textContent=`${label}${record?.is_owner?' · Familiar responsable':record?' · Integrante del círculo':' · Perfil de cuenta'}`;
  if(waiting)$('profile-description').textContent='Cuidador · Sin círculo vinculado';
  document.querySelector('.page-head .badge').textContent=waiting?'Tu espacio profesional':'Mi círculo de cuidado';
  document.querySelector('.mobile-brand').dataset.page=waiting?'marketplace':'today';
  document.querySelector('.shell-topbar [data-page=notifications]').hidden=waiting;
  document.querySelectorAll('[data-view=more] [data-page]').forEach(button=>button.hidden=waiting && !caregiverEntryViews.has(button.dataset.page));
  $('account-role').textContent='Perfil de cuenta: '+(roleLabels[account?.profile_role] || 'Familia');
  $('add-person').hidden=account?.profile_role !== 'family';
  $('market-entry').hidden=!['family','caregiver'].includes(account?.profile_role);
  $('market-profile-entry').hidden=account?.profile_role!=='caregiver';
  $('caregiver-entry-note').hidden=!waiting;
  $('assistant-shortcut').hidden=waiting || currentView==='assistant';
  navigation=waiting?caregiverEntryNavigation:roleNavigation[role] || roleNavigation.family;
  renderNavigation();
}
function renderNavigation(){
  $('session').style.setProperty('--nav-count',navigation.length);
  for (const target of ['nav','mobile-nav']) {
    $(target).replaceChildren();
    for (const [id,icon,label] of navigation) {
      const button=document.createElement('button');button.type='button';button.dataset.page=id;button.disabled=busy;
      const active=navigation.some(([key])=>key===currentView)?currentView:currentView==='calendar'?'routine':'more';
      if(id===active){button.classList.add('active');button.setAttribute('aria-current','page');}
      const symbol=document.createElement('span');symbol.textContent=icon;symbol.setAttribute('aria-hidden','true');
      const text=document.createElement('span');text.className='nav-label';text.textContent=label;button.append(symbol,text);$(target).append(button);
    }
  }
}
const views = {
  today:['🏡','Inicio','Observa, coordina y acompaña.'],
  health:['❤️','Salud','Fichas básicas y notas de las personas a tu cuidado.'],
  assistant:['✨','Asistente AgeCare','Consulta la información registrada.'],
  more:['⋯','Más','Herramientas para acompañar el cuidado.'],
  accessibility:['♿','Accesibilidad','Ajusta la lectura a tu comodidad.'],
  account:['👤','Mi cuenta','Tu perfil y acceso al círculo de cuidado.'],
  about:['💛','Acerca de AgeCare','El cuidado, en un mismo lugar.'],
  routine:['🗓️','Rutina','Actividades y organización del día.'],
  calendar:['📅','Controles','Fechas y notas compartidas con el círculo de cuidado.'],
  chat:['💬','Chat familiar','Conversa con las personas invitadas al círculo de cuidado.'],
  marketplace:['🤝','Cuidadoras','Acompañamiento y coordinación.'],
  'caregiver-profile':['🤝','Mi perfil de cuidador','Decide cómo presentarte y si quieres publicar tu perfil.'],
  medications:['💊','Medicinas','Plan de medicamentos y confirmaciones.'],
  photos:['🖼️','Fotos','Recuerdos compartidos.'],
  entertainment:['🎈','Diversión','Juegos y actividades.'],
  notifications:['🔔','Notificaciones','Avisos del círculo de cuidado.'],
  circle:['👥','Mi círculo','Integrantes e invitaciones.'],
  wearable:['⌚','Pulsera','Lecturas compartidas con tu círculo de cuidado.']
};
const pending = {
  medications:'El plan de medicamentos se habilitará en una próxima etapa. Esta pantalla todavía no registra dosis ni administraciones.',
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
renderNavigation();
function showView(id, focus = true) {
  if (!views[id]) return;
  if(caregiverWaiting() && !caregiverEntryViews.has(id))id='marketplace';
  document.body.dataset.view=id;
  currentView=id;comfort.stop();circle.open(id);sharedCare.open(id);marketplace.open(id);routine.open(id);wearable.open(id);
  $('assistant-shortcut').hidden=caregiverWaiting() || id==='assistant';
  const [icon,title,description] = id==='marketplace' && account?.profile_role==='caregiver' ? ['💬','Consultas de familias','Recibe consultas y coordina tu disponibilidad.'] : views[id];
  const active = pending[id] ? 'pending' : id==='caregiver-profile'?'marketplace':id;
  if (id === 'entertainment') renderGames();
  document.querySelectorAll('#session [data-view]').forEach(view => view.hidden = view.dataset.view !== active);
  $('page-icon').textContent = icon; $('page-title').textContent = title; $('page-description').textContent = description;
  if (pending[id]) {$('pending-title').textContent = title; $('pending-message').textContent = pending[id];}
  const menu = navigation.some(([key])=>key === id) ? id : ['calendar'].includes(id) ? 'routine' : 'more';
  document.querySelectorAll('#nav button, #mobile-nav button').forEach(button => {
    const selected = button.dataset.page === menu; button.classList.toggle('active',selected);
    if (selected) button.setAttribute('aria-current','page'); else button.removeAttribute('aria-current');
  });
  if (id === 'accessibility') $('session-preferences').append($('preferences'));
  document.body.dataset.menuOpen = 'false'; $('menu-toggle').setAttribute('aria-expanded','false');
  if (focus) {say('');$('page-title').focus({preventScroll:true});document.querySelector('.shell-content').scrollTo({top:0,behavior:'instant'});window.scrollTo({top:0,behavior:'instant'});}
}
document.addEventListener('click',event=>{const button=event.target.closest('[data-page]');if(button && !busy && !$('session').hidden)showView(button.dataset.page);});
$('menu-toggle').addEventListener('click',()=>{const open=document.body.dataset.menuOpen !== 'true'; document.body.dataset.menuOpen=String(open); $('menu-toggle').setAttribute('aria-expanded',String(open));});
const say = (message, error = false) => { $('status').textContent = message; $('status').hidden=!message; $('status').classList.toggle('error', error); };
function clearAnswer() { $('answer').textContent = ''; $('sources').textContent = ''; $('answer-panel').hidden = true; }
function signedOut() {
  api.logout(); detailVersion++;
  account=null;hasCareMembership=false;records.clear();circle.reset();sharedCare.reset();marketplace.reset();routine.reset();wearable.reset();comfort.stop();
  document.body.dataset.signedIn = 'false';
  delete document.documentElement.dataset.appActive;
  delete document.body.dataset.profile;
  delete document.body.dataset.caregiverWaiting;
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
  $('login').hidden=false;$('register').hidden=true;$('show-login').setAttribute('aria-selected','true');$('show-register').setAttribute('aria-selected','false');
  $('registration-role-help').textContent='Como Familia podrás crear un círculo de cuidado y añadir a la persona que acompañas.';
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
  document.querySelectorAll('[data-assistant-question]').forEach(button=>button.disabled=value || !$('patient-id').value);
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
  applyRole();circle.contextChanged();sharedCare.contextChanged();routine.contextChanged();wearable.contextChanged();comfort.stop();
  clearAnswer(); $('patient-details').hidden = true; $('patient-details').textContent = ''; $('ask').disabled = !id || busy;
  $('no-record').hidden = false; $('assistant-person').textContent = 'Selecciona una persona para consultar.';
  document.querySelectorAll('[data-assistant-question]').forEach(button=>button.disabled=busy || !id);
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
  if(page===1)hasCareMembership=result.items.length>0;
  else if(result.items.length)hasCareMembership=true;
  records=new Map(result.items.map(record=>[record.patient_id,record]));
  $('patients').replaceChildren(); $('patient-id').replaceChildren();
  $('page-label').textContent = `Página ${page}`; $('next').dataset.more = String(result.items.length === 20);
  $('home-count').textContent = result.items.length ? `${result.items.length} ${result.items.length === 1 ? 'persona registrada' : 'personas registradas'} en esta página.` : 'Sin registros en esta página.';
  for (const item of result.items) {
    const card = document.createElement('article'); card.className = 'patient-card';
    const name = document.createElement('strong'); name.textContent = item.full_name;
    const birth = document.createElement('p'); birth.textContent = `Nacimiento: ${item.birth_date} · ${roleLabels[item.role] || 'Integrante'}${item.is_owner?' · Responsable':''}`;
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
  account={...user,profile_role:user.profile_role || 'family'};
  hasCareMembership=false;applyRole();
  $('name').textContent = user.full_name;
  $('account-name').textContent = user.full_name; $('account-email').textContent = user.email || '';
  $('session-status').append($('status')); $('session-preferences').append($('preferences'));
  document.querySelector('.skip-link').href = '#page-title';
  $('access').hidden = true; $('session').hidden = false;
  document.body.dataset.signedIn = 'true';
  document.documentElement.dataset.appActive='true';
  $('login').reset(); $('register').reset(); page = 1;
  await patients(); showView('today',false);circle.updateVerification();say('Sesión iniciada. Tus registros están listos.');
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
  let options;try{options=await api.registrationOptions();}catch(error){if(error.status===404)throw new Error('El registro se está actualizando. Inténtalo más tarde; puedes iniciar sesión con una cuenta existente.');throw error;}
  if(!Array.isArray(options.profiles) || !options.profiles.includes(data.profile_role))throw new Error('Este perfil todavía no está disponible para registrarse.');
  const result=await api.register(data);
  if(data.profile_role!=='family' && result.profile_role!==data.profile_role){api.logout();throw new Error('El servicio todavía no admite ese perfil. Necesita la actualización de perfiles antes de continuar.');}
  await signedIn();
  const status=({sent:'Cuenta creada. Te enviamos el correo de confirmación; revisa tu bandeja y spam.',not_configured:'Cuenta creada. El envío de correos todavía no está habilitado.',failed:'Cuenta creada. El correo no pudo enviarse; solicita otro desde Mi cuenta.',cooldown:'Cuenta creada. Puedes solicitar otro correo después de un minuto.'})[result.confirmation_status];
  if(status)say(status);
}, 'Creando tu cuenta…');});
$('patient').addEventListener('submit', e => {e.preventDefault(); perform(async () => {
  const data = Object.fromEntries(new FormData(e.target));
  const now = new Date(); const today = `${now.getFullYear()}-${String(now.getMonth()+1).padStart(2,'0')}-${String(now.getDate()).padStart(2,'0')}`;
  if (data.birth_date > today) throw new Error('La fecha de nacimiento no puede ser futura.');
  await api.createPatient(data); e.target.reset(); $('add-person').open = false; page = 1; await patients(); say('La ficha quedó guardada. Puedes volver a consultarla al iniciar sesión.');
}, 'Guardando ficha…');});
$('patient-id').addEventListener('change', detail);
document.querySelectorAll('[data-assistant-question]').forEach(button=>button.addEventListener('click',()=>{
  if(busy || !$('patient-id').value)return;
  const input=$('assistant').elements.namedItem('text');input.value=button.dataset.assistantQuestion;input.focus({preventScroll:true});
}));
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
const circle=createCircleUI({api,context:()=>({account,record:records.get($('patient-id').value)}),say,perform,
  onJoined:async()=>{page=1;await patients();showView('today');},
  onVerified:async()=>{account=await api.me();circle.updateVerification();},
  onError:error=>{if(error.status===401){signedOut();say('Tu sesión expiró. Vuelve a iniciar sesión.',true);}else if(!error.cancelled)say(error.message,true);}
});
const sharedCare=createSharedCareUI({api,context:()=>({account,record:records.get($('patient-id').value),busy}),say,perform,
  onError:error=>{if(error.status===401){signedOut();say('Tu sesión expiró. Vuelve a iniciar sesión.',true);}else if(!error.cancelled)say(error.message,true);}
});
const comfort=createComfortUI();
const routine=createRoutineUI({api,context:()=>({account,record:records.get($('patient-id').value),busy}),perform,say,
  onError:error=>{if(error.status===401){signedOut();say('Tu sesión expiró. Vuelve a iniciar sesión.',true);}else if(!error.cancelled)say(error.message,true);}
});
const marketplace=createMarketplaceUI({api,context:()=>({account,busy}),perform,say,
  onError:error=>{if(error.status===401){signedOut();say('Tu sesión expiró. Vuelve a iniciar sesión.',true);}else if(!error.cancelled)say(error.message,true);}
});
$('registration-role').addEventListener('change',()=>{
  const role=$('registration-role').value;
  $('registration-role-help').textContent=role==='family' ? 'Como Familia podrás crear un círculo de cuidado y añadir a la persona que acompañas.' : `Tu perfil será ${roleLabels[role]}. Para acceder a una persona, confirma tu correo y acepta la invitación del familiar responsable.${role==='doctor'?' Este perfil declarado no acredita una habilitación profesional.':''}`;
});
const wearable=createWearableUI({api,context:()=>({account,record:records.get($('patient-id').value),busy}),perform,say,
  onError:error=>{if(error.status===401){signedOut();say('Tu sesión expiró. Vuelve a iniciar sesión.',true);}else if(!error.cancelled)say(error.message,true);}
});
applyPreferences();
circle.readConfirmationLink();
function positionAssistantShortcut(){
  const navigationHeight=$('menu-toggle').getBoundingClientRect().height || $('mobile-nav').getBoundingClientRect().height;
  document.documentElement.style.setProperty('--assistant-bottom',`${navigationHeight+16}px`);
  document.documentElement.style.setProperty('--navigation-height',`${navigationHeight}px`);
}
const shortcutPosition=new ResizeObserver(positionAssistantShortcut);
for(const id of ['mobile-nav','menu-toggle'])shortcutPosition.observe($(id));
window.addEventListener('resize',positionAssistantShortcut);
positionAssistantShortcut();
