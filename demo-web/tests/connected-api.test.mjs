import test from 'node:test';
import assert from 'node:assert/strict';
import {ApiClient} from '../conectado/api-client.mjs';

const response = (status, data) => ({ok: status < 400, status, json: async () => data});

test('pulsera conserva círculo, fecha, autorización, versión y clave de reintento', async () => {
  const calls=[];
  const api=new ApiClient('https://app.example.com',{fetchImpl:async(url,options)=>{calls.push({url,options});return response(200,{items:[]});}});
  api.token='synthetic';
  await api.wearable('patient-fixture','2026-10-01',2);
  await api.configureWearable('patient-fixture',{mode:'simulated',version:0,acknowledge_simulation:true});
  await api.syncWearable('patient-fixture',{day:'2026-10-01',version:1,client_id:'nonce-fixture'});
  assert.match(calls[0].url,/patients\/patient-fixture\/wearable\?on=2026-10-01&page=2$/);
  assert.equal(calls[1].options.method,'PUT');
  assert.deepEqual(JSON.parse(calls[1].options.body),{mode:'simulated',version:0,acknowledge_simulation:true});
  assert.equal(JSON.parse(calls[2].options.body).client_id,'nonce-fixture');
  assert.ok(calls.every(call=>call.options.headers.Authorization==='Bearer synthetic'&&call.options.cache==='no-store'));
});
test('el cliente rechaza destinos inseguros y URLs con credenciales', () => {
  for (const url of ['http://example.com', 'https://user:pass@example.com', 'https://example.com/sub', 'https://example.com/?key=x']) assert.throws(() => new ApiClient(url));
  assert.doesNotThrow(() => new ApiClient('http://127.0.0.1:8080'));
});
test('login no envía Bearer y las solicitudes privadas usan token solo en memoria', async () => {
  const calls = [];
  const api = new ApiClient('https://app.example.com', {fetchImpl: async (url, options) => {calls.push({url, options}); return response(200, url.endsWith('/auth/login') ? {access_token:'synthetic-token'} : {items:[]});}});
  await api.login('familia@example.com', 'Synthetic123!'); await api.patients(2);
  assert.equal(calls[0].options.headers.Authorization, undefined);
  assert.equal(calls[1].options.headers.Authorization, 'Bearer synthetic-token');
  assert.match(calls[1].url, /page=2&page_size=20$/);
  assert.equal(calls[1].options.cache, 'no-store'); assert.equal(calls[1].options.redirect, 'error');
  assert.equal(calls[0].options.credentials, 'same-origin'); assert.equal(calls[1].options.credentials, 'same-origin');
  api.logout(); assert.equal(api.token, null);
  await assert.rejects(api.me(), /Inicia sesión/);
});
test('401 elimina la sesión y conserva el código para volver al acceso', async () => {
  const api = new ApiClient('https://app.example.com', {fetchImpl: async () => response(401, {error:{message:'Sesión inválida'}})});
  api.token = 'synthetic';
  await assert.rejects(api.me(), e => e.status === 401);
  assert.equal(api.token, null);
});
test('la protección del Preview muestra una instrucción de acceso y no una cuenta creada', async () => {
  const api = new ApiClient('https://app.example.com', {fetchImpl: async () => response(403, {error:{message:'Protected deployment'}})});
  await assert.rejects(api.register({email:'familia@example.com', password:'Synthetic123!'}), e => e.status === 403 && /acceso de Vercel/.test(e.message));
  assert.equal(api.token, null);
});
test('salir cancela solicitudes y una respuesta tardía no restablece la sesión', async () => {
  let release;
  const api = new ApiClient('https://app.example.com', {fetchImpl: () => new Promise(resolve => {release=resolve;})});
  const login = api.login('familia@example.com', 'Synthetic123!'); api.logout();
  release(response(200, {access_token:'late-token'}));
  await assert.rejects(login, e => e.cancelled === true); assert.equal(api.token, null);
});
test('respuesta inválida y timeout se presentan sin fallar silenciosamente', async () => {
  const api = new ApiClient('https://app.example.com', {fetchImpl: async () => response(200, null)});
  await assert.rejects(api.request('/auth/login', {auth:false}), /respuesta válida/);
  const slow = new ApiClient('https://app.example.com', {timeout:5, fetchImpl: (_, options) => new Promise((_, reject) => options.signal.addEventListener('abort', () => {const e=new Error(); e.name='AbortError'; reject(e);} ))});
  await assert.rejects(slow.request('/auth/login', {auth:false}), /tardó demasiado/);
});

test('la espera de acceso y registro distingue reintentos de consultas y guardados', async () => {
  const slow = new ApiClient('https://app.example.com', {timeout:5, fetchImpl: (_, options) => new Promise((_, reject) => options.signal.addEventListener('abort', () => {const e=new Error(); e.name='AbortError'; reject(e);} ))});
  await assert.rejects(slow.login('familia@example.com', 'Synthetic123!'), /inicio de sesión.*Render/);
  assert.equal(slow.token, null);
  await assert.rejects(slow.register({email:'familia@example.com', password:'Synthetic123!'}), /Intenta iniciar sesión antes/);
  slow.token='synthetic';
  await assert.rejects(slow.patients(), /La consulta.*Vuelve a intentarlo/);
  await assert.rejects(slow.createPatient({full_name:'Persona ficticia'}), /Actualiza el listado antes de repetir un guardado/);
});

test('un error HTML de la pasarela conserva el estado HTTP sin culpar a las credenciales', async () => {
  for (const status of [502,503,504]) {
    const api = new ApiClient('https://app.example.com', {fetchImpl: async () => ({ok:false,status,json:async()=>{throw new SyntaxError('HTML');}})});
    await assert.rejects(api.login('familia@example.com', 'Synthetic123!'), e => e.status===status && e.message.includes(`HTTP ${status}`));
    assert.equal(api.token,null);
  }
});

test('eliminar un control o una foto acepta 204 y conserva autorización y versión', async () => {
  const calls=[];const api=new ApiClient('https://app.example.com',{fetchImpl:async(url,options)=>{calls.push({url,options});return {ok:true,status:204,json:async()=>{throw new SyntaxError('Empty');}};}});
  api.token='synthetic';await api.deleteControl('patient-id','control-id',3);await api.deletePhoto('patient-id','photo-id');
  assert.equal(calls[0].options.method,'DELETE');assert.match(calls[0].url,/controls\/control-id\?version=3$/);assert.equal(calls[1].options.headers.Authorization,'Bearer synthetic');
});
