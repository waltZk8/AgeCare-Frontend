import test from 'node:test';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {registerPushWorker} from '../conectado/notifications.mjs';
test('el worker controla la ruta canónica sin barra final de Vercel',async()=>{
 const calls=[],worker={pushManager:{}};
 const result=await registerPushWorker({register:async(...args)=>{calls.push(args);return worker;},ready:Promise.resolve(worker)});
 assert.equal(result,worker);assert.deepEqual(calls,[['/conectado/sw.js',{scope:'/conectado'}]]);
 const config=JSON.parse(await readFile(new URL('../vercel.json',import.meta.url)));
 const allowed=config.headers.find(row=>row.source==='/conectado/sw.js');assert.ok(allowed.headers.some(h=>h.key==='Service-Worker-Allowed'&&h.value==='/conectado'));
 const manifest=JSON.parse(await readFile(new URL('../conectado/manifest.webmanifest',import.meta.url)));assert.equal(manifest.start_url,'/conectado');assert.equal(manifest.scope,'/conectado');
});
test('un worker que no queda listo informa el fallo y no mantiene la operación esperando',async()=>{
 await assert.rejects(registerPushWorker({register:async()=>({}),ready:new Promise(()=>{})},5),/no pudieron iniciarse/);
});
