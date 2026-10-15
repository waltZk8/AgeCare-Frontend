const {chromium}=require(process.env.PLAYWRIGHT_MODULE || 'playwright');
const fs=require('node:fs/promises'); const http=require('node:http'); const path=require('node:path'); const assert=require('node:assert/strict');
const root=path.resolve(__dirname,'..');
if(!process.env.QA_OUTPUT_DIR)throw new Error('Define QA_OUTPUT_DIR fuera del repositorio para las capturas.'); const evidence=path.resolve(process.env.QA_OUTPUT_DIR);
const server=http.createServer(async(req,res)=>{
 const pathname=new URL(req.url,'http://localhost').pathname;
 if(pathname==='/'){const config=JSON.parse(await fs.readFile(path.join(root,'vercel.json'),'utf8'));return res.writeHead(307,{Location:config.redirects.find(r=>r.source==='/').destination}).end();}
 const route=pathname==='/conectado'||pathname==='/conectado/'?'/conectado/index.html':pathname==='/'?'/index.html':pathname;
 const file=path.resolve(root,'.'+decodeURIComponent(route)); if(!file.startsWith(root+path.sep))return res.writeHead(403).end();
 try{const body=await fs.readFile(file);res.setHeader('Content-Type',({'.html':'text/html','.mjs':'text/javascript','.css':'text/css','.png':'image/png','.svg':'image/svg+xml'})[path.extname(file)]||'application/octet-stream');
 if(pathname.startsWith('/conectado'))res.setHeader('Content-Security-Policy',"default-src 'self'; script-src 'self'; style-src 'self' 'unsafe-inline'; img-src 'self' data:; connect-src 'self'; object-src 'none'");
 res.end(body);}catch{res.writeHead(404).end();}
});
(async()=>{
 await fs.mkdir(evidence,{recursive:true}); await new Promise(r=>server.listen(0,'127.0.0.1',r)); const browser=await chromium.launch();
 const page=await browser.newPage({viewport:{width:390,height:844}}); page.setDefaultTimeout(8000); const errors=[];page.on('pageerror',e=>errors.push(e.message));
 let items=[], wrongLogin=true, expired=false, delayed=false; let aiCalls=0; const pid='11111111-1111-4111-8111-111111111111';
 await page.route('**/api/v1/**',async route=>{
  const req=route.request(), url=new URL(req.url()), endpoint=url.pathname; let status=200,data={};
  if(endpoint.endsWith('/auth/options')){data={profiles:['family','caregiver','doctor','elder']};}
  else if(endpoint.endsWith('/auth/login')||endpoint.endsWith('/auth/register')){assert.equal(req.headers().authorization,undefined);if(endpoint.endsWith('/auth/login')&&wrongLogin){status=401;data={error:{message:'Correo o contraseña incorrectos.'}};wrongLogin=false;}else data={access_token:'synthetic-ui-token'};}
  else{assert.equal(req.headers().authorization,'Bearer synthetic-ui-token');
   if(expired){status=401;data={error:{message:'Sesión expirada'}};expired=false;}
   else if(endpoint.endsWith('/users/me'))data={full_name:'Familia QA',profile_role:'family',email_verified:true};
   else if(endpoint.startsWith('/api/v1/marketplace/'))data={items:[],has_more:false};
   else if(endpoint.endsWith('/members'))data={items:[{full_name:'Familia QA',role:'family',is_owner:true}]};
   else if(endpoint.endsWith('/messages')&&!endpoint.includes('/assistant/'))data={items:[]};
   else if(endpoint.endsWith('/controls'))data={items:[],has_more:false,can_edit:true};
   else if(endpoint.endsWith('/activities'))data={items:[],has_more:false,can_edit:true};
   else if(endpoint.endsWith('/assistant/messages')){aiCalls++;if(delayed)await new Promise(r=>setTimeout(r,300));data={answer:'Control: 20 de octubre a las 10:30. <img src=x onerror=alert(1)>',sources:['Notas ficticias']};}
   else if(endpoint.endsWith('/patients')&&req.method()==='POST'){items.push({patient_id:pid,...req.postDataJSON(),role:'family',is_owner:true});data={patient_id:pid};}
   else if(endpoint.endsWith('/patients'))data={items};
   else data={...items[0],conditions:[]};
  }
  try{await route.fulfill({status,contentType:'application/json',body:JSON.stringify(data)});}catch(e){if(!delayed)throw e;}
 });
 const base=`http://127.0.0.1:${server.address().port}`;
 const go=async id=>{const button=page.locator('#session [data-page='+id+']:visible');if(await button.count()===0 && await page.locator('#menu-toggle').isVisible())await page.locator('#menu-toggle').click();await page.locator('#session [data-page='+id+']:visible').first().click();};
 try{
  const rootResponse=await fetch(base+'/',{redirect:'manual'});assert.equal(rootResponse.status,307);assert.equal(rootResponse.headers.get('location'),'/conectado');
  await page.goto(base+'/'); await page.evaluate(()=>Promise.all(document.getAnimations().map(a=>a.finished))); await page.screenshot({path:path.join(evidence,'acceso-movil.png'),fullPage:true});
  await page.locator('#login input[name=email]').fill('familia@example.com');await page.locator('#login input[name=password]').fill('Synthetic123!');await page.locator('#login button').click();
  await page.getByText('Correo o contraseña incorrectos.',{exact:true}).waitFor();assert.equal(await page.locator('#session').isVisible(),false);
  await page.locator('#show-register').click();await page.locator('#register input[name=full_name]').fill('Familia QA');await page.locator('#register input[name=email]').fill('familia@example.com');await page.locator('#register input[name=password]').fill('Synthetic123!');await page.locator('#register button').click();
  await page.getByText('Sesión iniciada. Tus registros están listos.',{exact:true}).waitFor();
  await go('health');
  await page.locator('#add-person summary').click();await page.locator('#patient input[name=full_name]').fill('<img src=x> Persona ficticia');await page.locator('#patient input[name=birth_date]').fill('1950-01-01');await page.locator('#patient textarea').fill('Control el 20 de octubre a las 10:30.');await page.locator('#patient button').click();
  await page.getByText('La ficha quedó guardada. Puedes volver a consultarla al iniciar sesión.',{exact:true}).waitFor();assert.equal(await page.locator('#patients img').count(),0);
  items[0].full_name='Elena Prueba';await page.locator('#refresh').click();await page.getByText('Listado actualizado.',{exact:true}).waitFor();
  await go('today');await page.evaluate(()=>Promise.all(document.getAnimations().map(a=>a.finished)));await page.screenshot({path:path.join(evidence,'inicio-movil.png'),fullPage:true});
  assert.equal(await page.locator('#assistant-shortcut').isVisible(),true);
  await page.locator('#assistant-shortcut').click();await page.locator('[data-assistant-question]').first().click();assert.match(await page.locator('#assistant textarea').inputValue(),/Resume la información/);
  assert.equal(await page.locator('#assistant-shortcut').isVisible(),false);
  await go('chat');await page.getByText('Por ahora solo estás tú.',{exact:false}).waitFor();assert.equal(await page.locator('#chat-invite').isVisible(),true);
  await page.locator('#chat-invite').click();assert.equal(await page.locator('#invite-member').isVisible(),true);
  await go('routine');assert.equal(await page.locator('#page-title').textContent(),'Rutina');
  await go('more');await go('assistant');
  await page.locator('#assistant textarea').fill('¿Cuándo es el control?');await page.locator('#ask').click();await page.getByText('Respuesta recibida. Compruébala con la ficha original.',{exact:true}).waitFor();assert.equal(await page.locator('#answer img').count(),0);assert.equal(aiCalls,1);
  assert.equal(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth),true);
  await page.screenshot({path:path.join(evidence,'sesion-movil.png'),fullPage:true});
  await go('more');await go('accessibility');
  await page.locator('#theme').click();for(let i=0;i<9;i++)await page.locator('#font-up').click();assert.equal(await page.evaluate(()=>document.documentElement.dataset.theme),'dark');assert.equal(await page.evaluate(()=>document.documentElement.style.fontSize),'36px');
  assert.equal(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth),true);await page.screenshot({path:path.join(evidence,'sesion-movil-200-oscuro.png'),fullPage:true});
  await page.locator('#logout').click();await page.reload();assert.equal(await page.locator('#session').isVisible(),false);assert.equal(await page.evaluate(()=>document.documentElement.dataset.theme),'dark');
  const stored=await page.evaluate(()=>Object.entries(localStorage));assert.ok(stored.every(([key,value])=>!key.includes('token')&&!value.includes('synthetic-ui-token')));
  await page.locator('#login input[name=email]').fill('familia@example.com');await page.locator('#login input[name=password]').fill('Synthetic123!');await page.locator('#login button').click();await page.getByText('Sesión iniciada. Tus registros están listos.',{exact:true}).waitFor();assert.equal(await page.locator('#patients article').count(),1);
  await go('health');expired=true;await page.locator('#refresh').click();await page.getByText('Tu sesión expiró. Vuelve a iniciar sesión.',{exact:true}).waitFor();assert.equal(await page.locator('#session').isVisible(),false);
  await page.locator('#login input[name=email]').fill('familia@example.com');await page.locator('#login input[name=password]').fill('Synthetic123!');await page.locator('#login button').click();await page.getByText('Sesión iniciada. Tus registros están listos.',{exact:true}).waitFor();
  await go('assistant');delayed=true;await page.locator('#assistant textarea').fill('Consulta cancelada');await page.locator('#ask').click();await page.locator('#logout').click();await page.waitForTimeout(400);assert.equal(await page.locator('#session').isVisible(),false);assert.equal(await page.locator('#answer').textContent(),'');
  await page.setViewportSize({width:1024,height:768});await page.locator('#theme').click();for(let i=0;i<9;i++)await page.locator('#font-down').click();await page.screenshot({path:path.join(evidence,'acceso-tablet.png'),fullPage:true});
  assert.equal(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth),true);
  await page.locator('#login input[name=email]').fill('familia@example.com');await page.locator('#login input[name=password]').fill('Synthetic123!');await page.locator('#login button').click();await page.getByText('Sesión iniciada. Tus registros están listos.',{exact:true}).waitFor();
  await page.evaluate(()=>Promise.all(document.getAnimations().map(a=>a.finished)));await page.screenshot({path:path.join(evidence,'inicio-tablet.png'),fullPage:true});
  await page.setViewportSize({width:1280,height:900});assert.equal(await page.locator('#nav').isVisible(),true);await page.screenshot({path:path.join(evidence,'inicio-escritorio.png'),fullPage:true});
  await go('more');await go('entertainment');await page.evaluate(()=>Promise.all(document.getAnimations().map(a=>a.finished)));
  for(const viewport of [{width:390,height:844},{width:1024,height:768},{width:1280,height:900}]){await page.setViewportSize(viewport);assert.equal(await page.locator('#games .game-card:visible').count(),1);assert.equal(await page.locator('#games .number-dot[data-index=\"1\"]').evaluate(n=>getComputedStyle(n).position),'absolute');assert.equal(await page.locator('#games .dots-board').evaluate(n=>n.getBoundingClientRect().height)>250,true);await page.screenshot({path:path.join(evidence,'juego-puntos-'+viewport.width+'.png'),fullPage:true});}

  for(let i=1;i<=5;i++)await page.locator('#games [data-action=game-dot][data-index=\"'+i+'\"]').click();
  assert.equal(await page.getByText('¡Completaste una casa! ✨',{exact:true}).isVisible(),true);
  await page.locator('#games [data-action=game-select][data-id=puzzle]').click();await page.locator('#games [data-action=game-puzzle-size][data-index=\"3\"]').click();
  let pieces=await page.locator('#games .puzzle-piece').evaluateAll(nodes=>nodes.map(n=>Number(n.getAttribute('aria-label').match(/Pieza (\d+)/)[1])));
  assert.equal(pieces.length,9);assert.match(await page.locator('#games .puzzle-piece').first().evaluate(n=>getComputedStyle(n).backgroundImage),/game-garden\.svg/);await page.evaluate(()=>Promise.all(document.getAnimations().map(a=>a.finished)));await page.screenshot({path:path.join(evidence,'juego-rompecabezas.png'),fullPage:true});
  for(let i=0;i<pieces.length;i++){const j=pieces.indexOf(i+1);if(i!==j){await page.locator('#games .puzzle-piece').nth(i).click();await page.locator('#games .puzzle-piece').nth(j).click();[pieces[i],pieces[j]]=[pieces[j],pieces[i]];}}
  assert.equal(await page.getByText('¡El paisaje está completo! 🌻',{exact:true}).isVisible(),true);
  await page.locator('#games [data-action=game-select][data-id=differences]').click();for(const id of ['sun','flower','butterfly'])await page.locator('#games [data-action=game-difference][data-id='+id+']').click();
  assert.equal(await page.getByText('¡Encontraste las tres diferencias! 🌼',{exact:true}).isVisible(),true);await page.screenshot({path:path.join(evidence,'juego-diferencias.png'),fullPage:true});
  assert.equal(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth),true);
  await go('more');await go('account');assert.equal(await page.locator('#account-name').textContent(),'Familia QA');
  await go('more');await go('accessibility');for(let i=0;i<9;i++)await page.locator('#font-up').click();
  for(const section of ['today','health','more','routine','chat','marketplace']){await go(section);assert.equal(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth),true,section);}
  await go('today');
  for(const viewport of [{width:390,height:844},{width:1024,height:768},{width:1280,height:900}]){
   await page.setViewportSize(viewport);await page.evaluate(()=>new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(r))));
   const box=await page.locator('#assistant-shortcut').boundingBox();assert.ok(box && box.width>=48 && box.height>=56 && box.x>=0 && box.x+box.width<=viewport.width && box.y>=0 && box.y+box.height<=viewport.height);
   if(await page.locator('#menu-toggle').isVisible()){const menu=await page.locator('#menu-toggle').boundingBox();assert.ok(box.y+box.height<=menu.y);}
  }
  await page.screenshot({path:path.join(evidence,'asistente-flotante-200.png'),fullPage:true});
  await go('chat');expired=true;await page.locator('#chat-refresh').click();await page.getByText('Tu sesión expiró. Vuelve a iniciar sesión.',{exact:true}).waitFor();
  assert.equal(await page.locator('#assistant-shortcut').isVisible(),false);assert.equal(await page.locator('#access-topbar #preferences').isVisible(),true);assert.deepEqual(errors,[]);
  console.log('QA shell aprobado: navegación original, página inicial, ficha en Salud, asistente desde Más, secciones pendientes explícitas, cuenta, preferencias, responsive 390/1024/1280;  acceso incorrecto, registro, alta, ficha, IA, texto seguro, 200%, tema persistente, re-login, 401 y salida durante consulta. Backend simulado.');
 }catch(error){await page.screenshot({path:path.join(evidence,'qa-failure.png')});console.error(await page.evaluate(()=>({viewport:innerWidth,sessionHidden:document.getElementById('session').hidden,status:document.getElementById('status').textContent,navHidden:getComputedStyle(document.getElementById('nav')).display,body:document.body.dataset})));throw error;}
 finally{await browser.close();await new Promise(r=>server.close(r));}
})().catch(e=>{console.error(e);server.close();process.exitCode=1;});
