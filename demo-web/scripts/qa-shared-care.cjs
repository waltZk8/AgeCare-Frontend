/* QA exclusivamente local: API/base efímeras; no usar con producción. */
const {chromium}=require(process.env.PLAYWRIGHT_MODULE||'playwright');
const http=require('node:http'),fs=require('node:fs/promises'),path=require('node:path'),assert=require('node:assert/strict');
const backend=process.env.QA_BACKEND_URL,output=process.env.QA_OUTPUT_DIR;
if(!/^http:\/\/127\.0\.0\.1:\d+$/.test(backend||'')||!output)throw new Error('Define QA_BACKEND_URL local efímero y QA_OUTPUT_DIR fuera del repositorio.');
const root=path.resolve(__dirname,'..');
const server=http.createServer(async(req,res)=>{
 try{
  const url=new URL(req.url,'http://localhost');
  if(url.pathname.startsWith('/api/v1/')){
   const chunks=[];for await(const chunk of req)chunks.push(chunk);
   const headers={'Content-Type':'application/json'};if(req.headers.authorization)headers.Authorization=req.headers.authorization;
   const response=await fetch(backend+req.url,{method:req.method,headers,body:['GET','HEAD'].includes(req.method)?undefined:Buffer.concat(chunks)});
   res.writeHead(response.status,{'Content-Type':'application/json','Cache-Control':'no-store'});return res.end(await response.text());
  }
  const file=path.resolve(root,'.'+decodeURIComponent(['/conectado','/conectado/'].includes(url.pathname)?'/conectado/index.html':url.pathname));
  if(!file.startsWith(root+path.sep))return res.writeHead(403).end();
  res.setHeader('Content-Type',({'.html':'text/html','.mjs':'text/javascript','.js':'text/javascript','.css':'text/css','.svg':'image/svg+xml','.png':'image/png'})[path.extname(file)]||'application/octet-stream');
  if(url.pathname.startsWith('/conectado'))res.setHeader('Content-Security-Policy',"default-src 'self'; script-src 'self'; style-src 'self' 'unsafe-inline'; img-src 'self' data: blob:; connect-src 'self'; object-src 'none'");
  res.end(await fs.readFile(file));
 }catch(error){res.writeHead(500).end('Error de QA local');}
});
(async()=>{
 await fs.mkdir(output,{recursive:true});await new Promise(r=>server.listen(0,'127.0.0.1',r));const origin='http://127.0.0.1:'+server.address().port;
 const browser=await chromium.launch();const errors=[];
 const go=async(page,id)=>{if(id==='calendar' && await page.locator('#session [data-page=calendar]:visible').count()===0)await go(page,'more');if(await page.locator('#session [data-page='+id+']:visible').count()===0 && await page.locator('#menu-toggle').isVisible())await page.locator('#menu-toggle').click();await page.locator('#session [data-page='+id+']:visible').first().click();};
 async function actor(role){
  const context=await browser.newContext({viewport:{width:390,height:844}});
  await context.addInitScript(()=>{
   window.__spoken=[];Object.defineProperty(window,'SpeechSynthesisUtterance',{value:function(text){this.text=text;}});
   Object.defineProperty(window,'speechSynthesis',{value:{cancel(){window.__cancelled=true;},getVoices(){return [{localService:true,lang:'es-CL'}];},speak(u){window.__spoken.push(u.text);}}});
  });
  const page=await context.newPage();page.setDefaultTimeout(12000);page.on('pageerror',e=>errors.push(e.message));
  const email=role+'@example.com';await page.goto(origin+'/conectado');await page.locator('#show-register').click();
  await page.locator('#register input[name=full_name]').fill('Perfil ficticio '+role);await page.locator('#registration-role').selectOption(role);await page.locator('#register input[name=email]').fill(email);await page.locator('#register input[name=password]').fill('Synthetic123!');await page.locator('#register button').click();
  await page.getByText('Cuenta creada. Te enviamos el correo de confirmación; revisa tu bandeja y spam.',{exact:true}).waitFor();
  const mail=await (await fetch(backend+'/__qa/mail?email='+encodeURIComponent(email))).json();await page.goto(origin+'/conectado'+new URL(mail.url).hash);await page.locator('#confirm-email').click();await page.locator('#status').filter({hasText:'Correo confirmado.'}).waitFor();
  return {page,email};
 }
 try{
  const family=await actor('family');const page=family.page;
  await go(page,'health');await page.locator('#add-person summary').click();await page.locator('#patient input[name=full_name]').fill('Persona ficticia');await page.locator('#patient input[name=birth_date]').fill('1950-01-01');await page.locator('#patient textarea').fill('Notas ficticias');await page.locator('#patient button').click();await page.getByText('La ficha quedó guardada. Puedes volver a consultarla al iniciar sesión.',{exact:true}).waitFor();
  await go(page,'calendar');await page.locator('#control-form').waitFor({state:'visible'});await page.locator('#control-form input').fill('2026-10-20');await page.locator('#control-form textarea').fill('Control de seguimiento ficticio');await page.locator('#control-save').click();await page.getByText('Control guardado y compartido con el círculo.',{exact:true}).waitFor();
  await go(page,'more');await go(page,'circle');await page.locator('#invite-member input').fill('elder@example.com');await page.locator('#invite-member select').selectOption('elder');await page.locator('#invite-member button').click();await page.getByText('Invitación creada para el correo indicado. Comparte el código con esa persona.',{exact:true}).waitFor();const token=await page.locator('#invitation-code').inputValue();
  const elder=await actor('elder');await go(elder.page,'more');await go(elder.page,'account');await elder.page.locator('#accept-invitation input').fill(token);await elder.page.locator('#accept-invitation button').click();await elder.page.getByText('Te incorporaste al círculo. El rol asignado aparece al seleccionar su ficha.',{exact:true}).waitFor();
  await go(page,'routine');await page.locator('#routine-add').waitFor({state:'visible'});await page.locator('#routine-add').click();
  for(const [name,value] of Object.entries({title:'Paseo ficticio <img>',activity_date:'2026-10-20',activity_time:'10:30',notes:'Acompañamiento ficticio'}))await page.locator('#routine-form [name='+name+']').fill(value);
  await page.locator('#routine-save').click();await page.getByText('Actividad guardada y compartida con el círculo.',{exact:true}).waitFor();
  await go(elder.page,'routine');await elder.page.locator('#routine-date').fill('2026-10-20');await elder.page.locator('#routine-date').dispatchEvent('change');await elder.page.locator('#routine-list').getByText('Paseo ficticio <img>',{exact:true}).waitFor();assert.equal(await elder.page.locator('#routine-add').isVisible(),false);assert.equal(await elder.page.locator('#routine-list img').count(),0);
  await elder.page.locator('#routine-list button').filter({hasText:'Marcar realizada'}).click();await elder.page.getByText('Estado de la actividad actualizado para el círculo.',{exact:true}).waitFor();await page.locator('#routine-refresh').click();await page.locator('#routine-list').getByText('Realizada',{exact:true}).waitFor();assert.equal(await page.locator('#routine-list button').filter({hasText:'Editar'}).count(),0);
  await elder.page.locator('#routine-list button').filter({hasText:'Volver a pendiente'}).click();await elder.page.getByText('Estado de la actividad actualizado para el círculo.',{exact:true}).waitFor();await page.locator('#routine-refresh').click();await page.locator('#routine-list button').filter({hasText:'Editar'}).click();await page.locator('#routine-form [name=activity_date]').fill('2026-10-21');await page.locator('#routine-form [name=activity_time]').fill('11:00');await page.locator('#routine-save').click();await page.getByText('Actividad guardada y compartida con el círculo.',{exact:true}).waitFor();
  await elder.page.locator('#routine-date').fill('2026-10-21');await elder.page.locator('#routine-date').dispatchEvent('change');await elder.page.locator('#routine-list time').filter({hasText:'11:00'}).waitFor();await elder.page.setViewportSize({width:1024,height:768});await elder.page.screenshot({path:path.join(output,'rutina-adulto-tablet.png')});assert.equal(await elder.page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth),true);
  await page.locator('#logout').click();assert.equal(await page.locator('#routine-list').textContent(),'');await page.locator('#login input[name=email]').fill(family.email);await page.locator('#login input[name=password]').fill('Synthetic123!');await page.locator('#login button').click();await page.getByText('Sesión iniciada. Tus registros están listos.',{exact:true}).waitFor();await go(page,'routine');await page.locator('#routine-date').fill('2026-10-21');await page.locator('#routine-date').dispatchEvent('change');await page.locator('#routine-list').getByText('Paseo ficticio <img>',{exact:true}).waitFor();
  await page.locator('#routine-list button').filter({hasText:'Eliminar'}).click();await page.locator('#routine-delete-cancel').click();assert.equal(await page.locator('#routine-list article').count(),1);await page.locator('#routine-list button').filter({hasText:'Eliminar'}).click();await page.locator('#routine-delete-confirm').click();await page.getByText('Actividad eliminada.',{exact:true}).waitFor();await elder.page.locator('#routine-refresh').click();await elder.page.locator('#routine-empty').getByText('No hay actividades registradas en este día y página.',{exact:true}).waitFor();
  await go(elder.page,'calendar');await elder.page.locator('#control-list').getByText('Control de seguimiento ficticio',{exact:true}).waitFor();assert.equal(await elder.page.locator('#control-form').isVisible(),false);
  await go(page,'calendar');await page.locator('#control-list button').filter({hasText:'Editar'}).click();await page.locator('#control-form input').fill('2026-10-22');await page.locator('#control-form textarea').fill('Fecha modificada desde Familia');await page.locator('#control-save').click();await page.getByText('Control guardado y compartido con el círculo.',{exact:true}).waitFor();
  await elder.page.locator('#controls-refresh').click();await elder.page.locator('#control-list').getByText('Fecha modificada desde Familia',{exact:true}).waitFor();
  await go(page,'more');await go(page,'photos');await page.locator('#photo-form').waitFor({state:'visible'});
  const image=await page.evaluate(()=>{const c=document.createElement('canvas');c.width=640;c.height=400;const g=c.getContext('2d');g.fillStyle='#d9e8df';g.fillRect(0,0,640,400);g.fillStyle='#ffd447';g.beginPath();g.arc(510,90,40,0,7);g.fill();g.fillStyle='#789679';g.fillRect(0,280,640,120);g.fillStyle='#3545b4';g.font='32px sans-serif';g.fillText('Recuerdo ficticio',30,240);return c.toDataURL('image/png').split(',')[1];});
  await page.locator('#photo-form input[name=caption]').fill('Recuerdo compartido <script>');await page.locator('#photo-form input[type=file]').setInputFiles({name:'foto-ficticia.png',mimeType:'image/png',buffer:Buffer.from(image,'base64')});await page.locator('#photo-form button').click();await page.getByText('Foto compartida con el círculo.',{exact:true}).waitFor();
  await go(elder.page,'more');await go(elder.page,'photos');await elder.page.locator('#family-photo').waitFor({state:'visible'});assert.ok(await elder.page.locator('#family-photo').evaluate(n=>n.complete&&n.naturalWidth>0));assert.equal(await elder.page.locator('#photo-form').isVisible(),false);assert.equal(await elder.page.locator('#photo-delete').isVisible(),false);assert.equal(await elder.page.locator('#photo-caption script').count(),0);
  assert.equal(await page.evaluate(()=>scrollY),0);assert.equal(Math.round((await page.locator('.shell-topbar').boundingBox()).y),0,JSON.stringify(await page.evaluate(()=>{let n=document.querySelector('.shell-topbar'),out=[];while(n){out.push({id:n.id,tag:n.tagName,top:n.scrollTop,height:n.clientHeight,scroll:n.scrollHeight});n=n.parentElement;}return out;})));
  await elder.page.setViewportSize({width:1024,height:768});await elder.page.screenshot({path:path.join(output,'fotos-adulto-tablet.png')});
  assert.equal(await elder.page.evaluate(()=>scrollY),0);assert.equal(Math.round((await elder.page.locator('.shell-topbar').boundingBox()).y),0);
  await go(elder.page,'entertainment');const first=await elder.page.locator('#joke-text').textContent();await elder.page.locator('#listen-joke').click();assert.equal((await elder.page.evaluate(()=>window.__spoken)).at(-1),first);
  const before=await elder.page.locator('.shell-content').evaluate(n=>n.scrollTop);await elder.page.locator('#next-joke').click();assert.notEqual(await elder.page.locator('#joke-text').textContent(),first);assert.equal(await elder.page.locator('.shell-content').evaluate(n=>n.scrollTop),before);
  await elder.page.locator('#read-screen').click();assert.ok((await elder.page.evaluate(()=>window.__spoken)).at(-1).includes('Un momento para sonreír'));await elder.page.locator('#stop-reading').click();assert.match(await elder.page.locator('#reading-status').textContent(),/detenida/);
  for(const size of [{width:360,height:780},{width:390,height:844},{width:1024,height:768},{width:1280,height:900},{width:844,height:390}]){
   await elder.page.setViewportSize(size);await go(elder.page,'today');await elder.page.evaluate(()=>new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(r))));
   assert.equal(await elder.page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth),true);
   if(size.width<1050){assert.equal(await elder.page.evaluate(()=>scrollY),0);const box=await elder.page.locator('.shell-content').boundingBox();assert.ok(box&&box.height>50&&box.y>=0);}
  }
  await elder.page.setViewportSize({width:390,height:844});await go(elder.page,'more');await go(elder.page,'accessibility');for(let i=0;i<9;i++)await elder.page.locator('#font-up').click();await elder.page.locator('#theme').click();await go(elder.page,'entertainment');assert.equal(await elder.page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth),true);await elder.page.screenshot({path:path.join(output,'chistes-voz-movil-200.png')});
  await page.locator('#photo-delete').click();await page.locator('#delete-cancel').click();assert.equal(await page.locator('#family-photo').isVisible(),true);await page.locator('#photo-delete').click();await page.locator('#delete-confirm').click();await page.getByText('Foto eliminada.',{exact:true}).waitFor();
  await go(elder.page,'more');await go(elder.page,'photos');await elder.page.locator('#photo-empty').waitFor({state:'visible'});assert.equal(await elder.page.locator('#family-photo').isVisible(),false);
  await go(page,'calendar');await page.locator('#control-list button').filter({hasText:'Eliminar'}).click();await page.locator('#delete-confirm').click();await page.getByText('Control eliminado.',{exact:true}).waitFor();
  await page.locator('#logout').click();assert.equal(await page.locator('#family-photo').getAttribute('src'),null);assert.deepEqual(errors,[]);
  console.log('APROBADO: Familia y Adulto mayor con rutina creada, realizada, editada, persistida y eliminada, controles compartidos/editados, fotos privadas subidas/vistas/eliminadas, voz conectada a API local simulada, chistes, navegación sin scroll de ventana, 360/390/1024/1280/landscape y texto 200%. API/base efímeras reales; correo y síntesis sustituidos.');
 }finally{await browser.close();await new Promise(r=>server.close(r));}
})().catch(error=>{console.error(error.stack);server.close();process.exitCode=1;});
