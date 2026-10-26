/* Sin caché de API, fichas, mensajes, imágenes ni credenciales. */
self.addEventListener('install',()=>self.skipWaiting());
self.addEventListener('activate',event=>event.waitUntil(self.clients.claim()));
self.addEventListener('push',event=>{
  event.waitUntil(self.registration.showNotification('AgeCare',{
    body:'Tienes novedades en tu círculo. Abre AgeCare para consultarlas.',
    icon:'/assets/agecare-logo-transparente.png',badge:'/assets/agecare-logo-transparente.png',
    tag:'agecare-novedades',data:{path:'/conectado/#avisos'}
  }));
});
self.addEventListener('notificationclick',event=>{
  event.notification.close();
  event.waitUntil((async()=>{
    const windows=await self.clients.matchAll({type:'window',includeUncontrolled:true});
    const target=windows.find(client=>new URL(client.url).origin===self.location.origin && new URL(client.url).pathname.startsWith('/conectado'));
    if(target){await target.focus();target.postMessage({type:'agecare-notifications'});}
    else await self.clients.openWindow('/conectado/#avisos');
  })());
});
