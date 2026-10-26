import test from 'node:test';
import assert from 'node:assert/strict';
import {allowedViews,contextLabel} from '../conectado/access.mjs';
test('médico no recibe rutina, fotos, juegos ni catálogo',()=>{
 const views=allowedViews({profile_role:'doctor'},{role:'doctor'});
 for(const id of ['routine','photos','entertainment','marketplace'])assert.equal(views.has(id),false);
 assert.equal(views.has('health'),true);assert.equal(views.has('chat'),true);
});
test('adulto tiene su información y juegos, sin ficha administrativa',()=>{
 const views=allowedViews({profile_role:'elder'},{role:'elder'});
 for(const id of ['routine','photos','entertainment'])assert.equal(views.has(id),true);
 for(const id of ['health','calendar','marketplace'])assert.equal(views.has(id),false);
 assert.equal(contextLabel('elder'),'Mi información');
});
test('familia nueva y cuidador sin círculo conservan sus recorridos de incorporación',()=>{
 assert.equal(allowedViews({profile_role:'family'},null).has('health'),true);
 const views=allowedViews({profile_role:'caregiver'},null,true);
 assert.equal(views.has('caregiver-profile'),true);assert.equal(views.has('notifications'),true);
 assert.equal(views.has('routine'),false);
});
