const jokes = [
  '¿Qué le dice una taza a otra? ¿Qué taza haciendo?',
  '¿Qué hace una abeja en el gimnasio? ¡Zum-ba!',
  '¿Cuál es el café más peligroso? El ex-preso.',
  '¿Qué le dice un jardinero a otro? ¡Disfrutemos mientras podamos!',
  '¿Qué hace un pez? ¡Nada!',
  '¿Por qué el libro de matemáticas estaba preocupado? Porque tenía muchos problemas.'
];

export function createComfortUI() {
  const $=id=>document.getElementById(id);
  const reader=AgeCareAccessibility.createReader(window,message=>{$('reading-status').textContent=message;});
  const stop=()=>{reader.stop(false);$('reading-status').textContent='';};
  let joke=0;
  $('joke-text').textContent=jokes[0];
  $('next-joke').addEventListener('click',()=>{stop();joke=(joke+1)%jokes.length;$('joke-text').textContent=jokes[joke];});
  $('listen-joke').addEventListener('click',()=>reader.read(jokes[joke]));
  $('stop-reading').addEventListener('click',()=>reader.stop());
  $('read-screen').addEventListener('click',()=>{
    const section=document.querySelector('#session [data-view]:not([hidden])');
    if(!section)return;
    const copy=section.cloneNode(true);
    copy.querySelectorAll('button,form,input,select,textarea,script,[hidden]').forEach(node=>node.remove());
    reader.read($('page-title').textContent+'. '+Array.from(copy.querySelectorAll('h2,h3,p,time,figcaption')).map(node=>node.textContent.trim()).filter(Boolean).join('. '));
  });
  document.addEventListener('click',event=>{
    if(event.target.closest('[data-read-answer]'))reader.read($('answer').textContent);
    const message=event.target.closest('[data-read-message]');
    if(message)reader.read(message.closest('.circle-message').querySelector('p').textContent);
  });
  return {stop};
}
