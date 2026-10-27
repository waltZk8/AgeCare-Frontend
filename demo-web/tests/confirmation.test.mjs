import test from 'node:test';
import assert from 'node:assert/strict';
import {confirmationMessage} from '../conectado/confirmation.mjs';
test('un enlace confirmado informa éxito previo en acceso y dentro de la cuenta',()=>{
  assert.equal(confirmationMessage({user_id:'a',already_verified:true}),'Este correo ya estaba confirmado. Puedes iniciar sesión.');
  assert.equal(confirmationMessage({user_id:'a',already_verified:true},'a'),'Este correo ya estaba confirmado. Tu cuenta está lista.');
  assert.equal(confirmationMessage({user_id:'a',already_verified:false},'a'),'Correo confirmado. Tu cuenta está lista.');
});
test('confirmar el correo de A no presenta como confirmada la sesión B',()=>{
  for(const already_verified of [false,true])assert.match(confirmationMessage({user_id:'a',already_verified},'b'),/otra cuenta.*sesión actual se conserva/);
});
