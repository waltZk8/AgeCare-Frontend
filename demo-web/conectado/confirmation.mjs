export function confirmationMessage(result,currentUserId=null){
  if(currentUserId&&result.user_id&&result.user_id!==currentUserId){
    return 'El correo del enlace quedó confirmado para otra cuenta. Tu sesión actual se conserva.';
  }
  if(result.already_verified){
    return currentUserId?'Este correo ya estaba confirmado. Tu cuenta está lista.':'Este correo ya estaba confirmado. Puedes iniciar sesión.';
  }
  return currentUserId?'Correo confirmado. Tu cuenta está lista.':'Correo confirmado. Puedes iniciar sesión e incorporarte a tu círculo.';
}
