import test from 'node:test';
import assert from 'node:assert/strict';
import {ApiClient} from '../conectado/api-client.mjs';
import {createCareContext,santiagoDate} from '../conectado/care-context.mjs';
import {allowedViews} from '../conectado/access.mjs';

test('una respuesta de medicación deja de ser válida al cambiar círculo, cuenta o generación',()=>{
  let current={account:{user_id:'A'},record:{patient_id:'P'}};
  const guard=createCareContext(()=>current),initial=guard.capture();assert.equal(guard.valid(initial),true);
  current={...current,record:{patient_id:'Q'}};assert.equal(guard.valid(initial),false);
  current={account:{user_id:'B'},record:{patient_id:'P'}};assert.equal(guard.valid(initial),false);
  current={account:{user_id:'A'},record:{patient_id:'P'}};guard.reset();assert.equal(guard.valid(initial),false);
  const latest=guard.capture();current.record=null;assert.equal(guard.valid(latest),false);
});
test('las fechas civiles usan Santiago incluso si UTC ya cambió de día',()=>{
  assert.equal(santiagoDate(new Date('2026-11-05T01:00:00Z')),'2026-11-04');
  assert.equal(santiagoDate(new Date('2026-07-05T03:00:00Z')),'2026-07-04');
});
test('medicación y lecturas requieren una ficha vinculada en los cuatro perfiles',()=>{
  for(const profile_role of ['family','caregiver','doctor','elder']){
    const account={profile_role},record={role:profile_role};
    assert.equal(allowedViews(account,record).has('medications'),true);
    assert.equal(allowedViews(account,record).has('vitals'),true);
    assert.equal(allowedViews(account,null).has('medications'),false);
    assert.equal(allowedViews(account,null).has('vitals'),false);
  }
  assert.equal(allowedViews({profile_role:'caregiver'},null,true).has('medications'),false);
});
test('el cliente conserva paciente, versión e identificador idempotente en el contrato de medicación',async()=>{
  const calls=[],api=new ApiClient('https://app.example.com',{sessionStore:null,fetchImpl:async(url,options)=>{calls.push({url,options});return {ok:true,status:200,json:async()=>({items:[]})};}});api.token='synthetic';
  await api.medications('patient-a',2);await api.doses('patient-a','2026-11-05',3);
  await api.createMedication('patient-a',{name:'Ejemplo ficticio',client_id:'request-a'});
  await api.editMedication('patient-a','plan-a',{version:4});await api.discontinueMedication('patient-a','plan-a',5);
  await api.logDose('dose-a',{version:6,status:'omitted',reason:'Ejemplo QA'});
  assert.match(calls[0].url,/\/patients\/patient-a\/medications\?page=2$/);
  assert.match(calls[1].url,/\/patients\/patient-a\/doses\?on=2026-11-05&page=3$/);
  assert.equal(JSON.parse(calls[2].options.body).client_id,'request-a');
  assert.equal(calls[3].options.method,'PATCH');assert.deepEqual(JSON.parse(calls[4].options.body),{version:5});
  assert.match(calls[5].url,/\/doses\/dose-a\/log$/);assert.equal(JSON.parse(calls[5].options.body).version,6);
  for(const {options} of calls){assert.equal(options.headers.Authorization,'Bearer synthetic');assert.equal(options.cache,'no-store');}
});
test('las lecturas preservan origen explícito, idempotencia y autorización de la API',async()=>{
  const calls=[],api=new ApiClient('https://app.example.com',{sessionStore:null,fetchImpl:async(url,options)=>{calls.push({url,options});return {ok:true,status:200,json:async()=>({items:[]})};}});api.token='synthetic';
  await api.latestVitals('patient-a');const payload={source:'simulator',readings:[{client_id:'sample-a',type:'steps',value:120,measured_at:'2026-11-05T14:00:00Z'}]};
  await api.simulateVitals('patient-a',payload);assert.match(calls[0].url,/\/vitals\/latest$/);assert.deepEqual(JSON.parse(calls[1].options.body),payload);
});
