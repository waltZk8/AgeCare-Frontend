import test from 'node:test';
import assert from 'node:assert/strict';
import {ApiClient} from '../conectado/api-client.mjs';
const a={user_id:'a',session_id:'session-a'},b={user_id:'b',session_id:'session-b'};
const response=(status,data)=>({status,ok:status<400,json:async()=>data});
test('renovación con otra identidad no repite la escritura',async()=>{
 const calls=[];const api=new ApiClient('https://app.example.org',{fetchImpl:async(url,options)=>{calls.push({url,options});return url.endsWith('/auth/refresh')?response(200,{...b,access_token:'token-b'}):response(401,{});}});
 api.token='token-a';api.identity=a;await assert.rejects(api.createPatient({full_name:'Persona A'}),e=>e.cancelled);
 assert.equal(calls.filter(c=>c.url.endsWith('/patients')).length,1);assert.equal(api.token,null);
 assert.deepEqual(JSON.parse(calls[1].options.body),{expected_user_id:'a',expected_session_id:'session-a'});
});
test('logout envía el acceso de su propia sesión y metadatos esperados',async()=>{
 let sent;const api=new ApiClient('https://app.example.org',{fetchImpl:async(url,options)=>{sent=options;return response(204,{});}});
 api.token='token-a';api.identity=a;assert.equal(await api.logout(),true);assert.equal(sent.headers.Authorization,'Bearer token-a');
 assert.equal(JSON.parse(sent.body).expected_session_id,'session-a');assert.equal(api.token,null);
});
test('un cambio compartido cancela la acción antes de enviarla',async()=>{
 let calls=0;const store={read:()=>a,pin:()=>{},matches:()=>false};
 const api=new ApiClient('https://app.example.org',{sessionStore:store,fetchImpl:async()=>{calls++;return response(200,{});}});api.token='token-a';
 await assert.rejects(api.createPatient({}),e=>e.code==='SESSION_CHANGED');assert.equal(calls,0);
});

test('salir sin red también anuncia el cierre local a las otras pestañas',async()=>{
 const events=[];const identity={user_id:'user-a',session_id:'session-a'};
 const store={read:()=>identity,pin:()=>{},matches:()=>true,publish:(type,data)=>events.push({type,...data})};
 const api=new ApiClient('https://example.test',{sessionStore:store,fetchImpl:async()=>{throw new TypeError('offline');}});api.token='captured-access';
 const closing=api.logout();assert.equal(events[0].type,'logout');assert.equal(events[0].session_id,'session-a');assert.equal(api.token,null);assert.equal(await closing,false);
});
