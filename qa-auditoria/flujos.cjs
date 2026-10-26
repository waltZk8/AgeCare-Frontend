const {chromium,webkit}=require('playwright');
const assert=require('node:assert/strict'),fs=require('node:fs/promises'),path=require('node:path');
const base='http://127.0.0.1:8226',out=path.resolve(__dirname,'../../evidencia-auditoria');let ip=110;const runNetwork=Date.now().toString(16).slice(-4);
const results=[],errors=[];let currentPage,phase='inicio';
async function go(page,id){
 if(await page.evaluate(id=>document.body.dataset.view===id,id))return;
 const visible=target=>page.locator('#session [data-page="'+target+'"]:visible');
 if(!await visible(id).count()){
  if(!await visible('more').count()&&await page.locator('#menu-toggle').isVisible())await page.locator('#menu-toggle').click();
  if(!await visible(id).count()&&id!=='more'&&await visible('more').count())await visible('more').first().click();
  if(!await visible(id).count()&&await page.locator('#menu-toggle').isVisible())await page.locator('#menu-toggle').click();
 }
 await visible(id).first().click();
}
async function register(browser,engine,label,role){
 phase=engine+' registro '+label;
 const context=await browser.newContext({viewport:{width:390,height:844},extraHTTPHeaders:{'X-Forwarded-For':`2001:db8:${runNetwork}::${ip++}`}});
 const page=await context.newPage();currentPage=page;page.setDefaultTimeout(12000);page.on('pageerror',e=>errors.push({phase,error:e.message}));
 const email=`qa-${engine}-${label}-${Date.now()}@example.org`,name=`Cuenta QA ${label}`;
 await page.goto(base+'/conectado/');await page.locator('#show-register').click();await page.locator('#register input[name=full_name]').fill(name);await page.locator('#registration-role').selectOption(role);await page.locator('#register input[name=email]').fill(email);await page.locator('#register input[name=password]').fill('Synthetic123!');
 const response=page.waitForResponse(r=>r.url().endsWith('/auth/register')&&r.request().method()==='POST');await page.locator('#register button').click();const registered=await response;assert.equal(registered.status(),201,await registered.text());const data=await registered.json();
 await page.locator('#session').waitFor({state:'visible'});await page.locator('#status').filter({hasText:'Cuenta creada'}).waitFor();
 const empty=await context.request.get(base+'/api/v1/patients',{headers:{Authorization:'Bearer '+data.access_token}});assert.equal(empty.status(),200);assert.equal(empty.json? (await empty.json()).items.length:-1,0);
 const mailbox=await(await context.request.get(base+'/__qa/mailbox?email='+encodeURIComponent(email))).json();assert.ok(mailbox.url);
 await page.goto(base+'/conectado/'+new URL(mailbox.url).hash);await page.locator('#confirm-email').click();await page.locator('#status').filter({hasText:'Correo confirmado'}).waitFor();
 return{context,page,email,name,role,data};
}
async function createPatient(actor,name){
 currentPage=actor.page;phase='primera ficha '+name;
 await go(actor.page,'health');await actor.page.locator('#add-person').evaluate(e=>e.open=true);await actor.page.locator('#patient input[name=full_name]').fill(name);await actor.page.locator('#patient input[name=birth_date]').fill('1950-01-02');await actor.page.locator('#patient textarea').fill('Solo datos ficticios de QA.');const saved=actor.page.waitForResponse(r=>r.url().endsWith('/patients')&&r.request().method()==='POST');await actor.page.locator('#patient button').click();const response=await saved;assert.equal(response.status(),201);const created=await response.json();await actor.page.locator('#invite-member').waitFor({state:'visible'});actor.patient=await actor.page.locator('#patient-id').inputValue();assert.equal(actor.patient,created.patient_id);
}
async function invite(owner,recipient){
 currentPage=owner.page;phase='invitar '+recipient.role;await go(owner.page,'circle');await owner.page.locator('#invite-member input[name=email]').fill(recipient.email);await owner.page.locator('#invite-member select').selectOption(recipient.role);const sent=owner.page.waitForResponse(r=>r.url().includes('/invitations')&&r.request().method()==='POST');await owner.page.locator('#invite-member button').click();assert.equal((await sent).status(),201);await owner.page.locator('#invitation-feedback').filter({hasText:'aceptó el envío'}).waitFor();const url=await owner.page.locator('#invitation-code').inputValue();assert.match(url,/#invitacion=/);
 currentPage=recipient.page;phase='aceptar '+recipient.role;await recipient.page.goto(base+'/conectado/'+new URL(url).hash);await recipient.page.locator('#accept-invitation').waitFor({state:'visible'});await recipient.page.locator('#accept-invitation button').click();await recipient.page.locator('#confirm-invitation').waitFor({state:'visible'});assert.match(await recipient.page.locator('#invitation-preview').textContent(),/Responsable: Cuenta QA/);await recipient.page.locator('#confirm-invitation input[type=checkbox]').check();await recipient.page.locator('#confirm-invitation button[type=submit]').click();await recipient.page.locator('#status').filter({hasText:'Te incorporaste'}).waitFor();assert.equal(await recipient.page.locator('#patient-id').inputValue(),owner.patient);
}
async function chatFile(actor,file,mime){
 currentPage=actor.page;phase='adjunto '+mime;await go(actor.page,'chat');await actor.page.locator('#chat-attachment-form input[type=file]').setInputFiles(path.join(out,file));await actor.page.locator('#chat-attachment-form button[type=submit]').click();await actor.page.locator('#status').filter({hasText:'Archivo guardado'}).waitFor();
}
setInterval(()=>console.log('PHASE',phase),10000).unref();
(async()=>{for(const [engine,launcher]of Object.entries(process.env.QA_ENGINE==='webkit'?{webkit}:process.env.QA_ENGINE==='chromium'?{chromium}:{chromium,webkit})){
 const browser=await launcher.launch(engine==='chromium'?{args:['--use-fake-device-for-media-stream','--use-fake-ui-for-media-stream']}:{});
 try{
 const a=await register(browser,engine,'familia-a','family'),b=await register(browser,engine,'familia-b','family'),elder=await register(browser,engine,'adulto','elder'),care=await register(browser,engine,'cuidador','caregiver'),doctor=await register(browser,engine,'medico','doctor');
 assert.match(await elder.page.locator('#onboarding-help').textContent(),/Aún no hay una persona vinculada/);assert.equal(await elder.page.locator('#assistant-shortcut').isVisible(),false);
 await createPatient(a,'Persona QA A');await createPatient(b,'Persona QA B');
 for(const actor of [elder,care,doctor])await invite(a,actor);await invite(b,care);
 const privateRead=await b.context.request.get(base+'/api/v1/patients/'+a.patient,{headers:{Authorization:'Bearer '+b.data.access_token}});assert.equal(privateRead.status(),403);
 results.push({engine,case:'Dos familias y tres perfiles creados y confirmados por interfaz; primera ficha, invitaciones, revisión y aceptación sin insertar membresías por SQL',result:'PASS'});
 currentPage=a.page;phase='editar ficha';await go(a.page,'health');await a.page.getByRole('button',{name:'Editar ficha',exact:true}).click();await a.page.locator('#patient-edit-form input[name=full_name]').fill('Persona QA A corregida');await a.page.locator('#patient-edit-form button[type=submit]').click();await a.page.locator('#status').filter({hasText:'Ficha corregida'}).waitFor();assert.match(await a.page.locator('#context-explanation').textContent(),/Cuenta QA familia-a/);
 phase='chat emoji';await go(a.page,'chat');await a.page.locator('#chat-emojis button').first().click();await a.page.locator('#chat-form textarea').fill('Mensaje ficticio 🙂');await a.page.locator('#chat-form button').click();await a.page.locator('#status').filter({hasText:'Mensaje guardado'}).waitFor();
 await chatFile(a,'foto-ficticia.png','image/png');await chatFile(a,'audio-ficticio.wav','audio/wav');
 phase='abrir foto y audio';await a.page.getByRole('button',{name:'Ver foto',exact:true}).first().click();await a.page.locator('#chat-list img').first().evaluate(img=>img.decode());await a.page.getByRole('button',{name:'Abrir nota de voz',exact:true}).first().click();const audio=a.page.locator('#chat-list audio').first();if(engine==='chromium'){await audio.evaluate(el=>new Promise((resolve,reject)=>{if(el.readyState>=1)return resolve();const timer=setTimeout(()=>reject(new Error('Sin metadatos de audio')),10000);el.onloadedmetadata=()=>{clearTimeout(timer);resolve();};el.onerror=()=>reject(new Error('Audio no reproducible'));}));assert.ok(await audio.evaluate(el=>Number.isFinite(el.duration)&&el.duration>0));await audio.evaluate(el=>Promise.race([el.play(),new Promise((_,reject)=>setTimeout(()=>reject(new Error('Sin inicio de reproducción')),10000))]));}else{await a.page.locator('#chat-list .chat-download').first().waitFor();assert.match(await a.page.locator('#chat-list .chat-download').first().getAttribute('href'),/^blob:/);}
 if(engine==='chromium'){
  phase='grabar micrófono simulado';await a.context.grantPermissions(['microphone']);await a.page.locator('#chat-record').click();await a.page.locator('#chat-record-status').filter({hasText:'Grabando'}).waitFor();await a.page.waitForTimeout(600);await a.page.locator('#chat-record-stop').click();await a.page.locator('#chat-record-status').filter({hasText:'Grabación lista'}).waitFor();await a.page.locator('#chat-attachment-form button[type=submit]').click();await a.page.locator('#status').filter({hasText:'Archivo guardado'}).waitFor();
 }
 phase='médico sin imágenes';await go(doctor.page,'chat');assert.equal(await doctor.page.locator('#chat-attachment-form').isVisible(),false);await doctor.page.locator('#chat-list').filter({hasText:'Imagen reservada'}).waitFor();
 results.push({engine,case:engine==='chromium'?'Edición, contexto, emojis, imagen, audio reproducible y grabación simulada; médico sin envío ni fotos':'Edición, contexto, emojis, imagen y audio con descarga privada; reproducción WebKit Windows pendiente',result:'PASS'});
 currentPage=a.page;phase='archivo';await go(a.page,'health');await a.page.getByRole('button',{name:'Archivar ficha',exact:true}).click();await a.page.locator('#patient-archive-form input[type=checkbox]').check();await a.page.locator('#patient-archive-form button[type=submit]').click();await a.page.locator('#status').filter({hasText:'Ficha archivada'}).waitFor();assert.equal(await a.page.locator('#patient-id option[value="'+a.patient+'"]').count(),0);await go(a.page,'health');await a.page.locator('#show-archives').click();await a.page.getByRole('button',{name:'Restaurar ficha',exact:true}).click();await a.page.locator('#status').filter({hasText:'Ficha restaurada'}).waitFor();await go(a.page,'chat');await a.page.locator('#chat-list').filter({hasText:'Mensaje ficticio'}).waitFor();
 results.push({engine,case:'Archivo recuperable retira la ficha y restauración mantiene el historial',result:'PASS'});
 await createPatient(a,'Segunda ficha QA A');results.push({engine,case:'Crear una segunda ficha selecciona su propio círculo, sin invitar al anterior',result:'PASS'});
 for(const [width,height]of [[390,844],[768,1024],[1024,768],[1280,900]]){
  phase='texto 200 '+width;await a.page.setViewportSize({width,height});await go(a.page,'accessibility');for(let i=0;i<9;i++)await a.page.locator('#font-up').click();await go(a.page,'chat');assert.ok(await a.page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth),'desbordamiento '+width);await a.page.screenshot({path:path.join(out,engine+'-'+width+'-chat-200.png'),fullPage:true});await go(a.page,'accessibility');for(let i=0;i<9;i++)await a.page.locator('#font-down').click();
 }
 results.push({engine,case:'390/768/1024/1280 y texto al 200% sin desbordamiento horizontal',result:'PASS'});
 }catch(error){await currentPage?.screenshot({path:path.join(out,'fallo-'+engine+'.png'),fullPage:true}).catch(()=>{});throw new Error(phase+': '+error.stack);}finally{await browser.close();}
 await fs.writeFile(path.join(out,'flujos-'+(process.env.QA_ENGINE||'integrales')+'.json'),JSON.stringify({results,errors},null,2));
 }assert.deepEqual(errors,[]);console.log(JSON.stringify({results,errors},null,2));})().catch(e=>{console.error(e);process.exitCode=1;});
