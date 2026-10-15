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
 const browser=await chromium.launch(),errors=[];
 const go=async(page,id)=>{if(await page.locator('#session [data-page='+id+']:visible').count()===0&&await page.locator('#menu-toggle').isVisible())await page.locator('#menu-toggle').click();await page.locator('#session [data-page='+id+']:visible').first().click();};
 async function actor(name,role){
  const page=await browser.newPage({viewport:{width:390,height:844}});page.setDefaultTimeout(12000);page.on('pageerror',e=>errors.push(e.message));
  const email=name+'@example.com';await page.goto(origin+'/conectado');await page.locator('#show-register').click();await page.locator('#register input[name=full_name]').fill('Cuenta ficticia '+name);await page.locator('#registration-role').selectOption(role);await page.locator('#register input[name=email]').fill(email);await page.locator('#register input[name=password]').fill('Synthetic123!');await page.locator('#register button').click();await page.getByText('Cuenta creada. Te enviamos el correo de confirmación; revisa tu bandeja y spam.',{exact:true}).waitFor();
  const mail=await(await fetch(backend+'/__qa/mail?email='+encodeURIComponent(email))).json();await page.goto(origin+'/conectado'+new URL(mail.url).hash);await page.locator('#confirm-email').click();await page.locator('#status').filter({hasText:'Correo confirmado.'}).waitFor();return {page,email};
 }
 let family,caregiver,other;
 try{
  caregiver=await actor('caregiver-a','caregiver');const cp=caregiver.page;await go(cp,'marketplace');await cp.locator('#market-profile-card').waitFor({state:'visible'});
  for(const [name,value] of Object.entries({display_name:'Cuidadora QA <img>',commune:'Santiago',introduction:'Acompañamiento ficticio para probar el catálogo.',services:'Compañía y paseos',availability:'Lunes por la mañana',years_experience:'3'}))await cp.locator('#market-profile [name='+name+']').fill(value);
  await cp.locator('#market-profile input[name=published]').check();await cp.locator('#market-profile button').click();await cp.getByText('Perfil guardado.',{exact:true}).waitFor();assert.match(await cp.locator('#market-publication').textContent(),/visible/);
  family=await actor('family-market','family');const fp=family.page;await go(fp,'marketplace');await fp.locator('#market-catalog .caregiver-listing').waitFor();assert.equal(await fp.locator('#market-catalog img').count(),0);assert.equal(await fp.locator('#market-profile-card').isVisible(),false);
  await fp.screenshot({path:path.join(output,'marketplace-familia-movil.png')});
  await fp.locator('#market-catalog button').click();await fp.locator('#market-start textarea').fill('¿Hay disponibilidad el lunes? <script>');await fp.locator('#market-start button[type=submit]').click();await fp.getByText('Consulta enviada. La respuesta aparecerá aquí.',{exact:true}).waitFor();assert.equal(await fp.locator('#market-messages script').count(),0);assert.equal(await fp.locator('#market-catalog-card').isVisible(),false);
  await cp.locator('#market-inbox-refresh').click();await cp.locator('#market-inbox button').click();await cp.locator('#market-messages').getByText('¿Hay disponibilidad el lunes? <script>',{exact:true}).waitFor();
  await cp.locator('#market-message textarea').fill('Sí, disponibilidad ficticia el lunes.');await cp.locator('#market-message button').click();await cp.getByText('Mensaje enviado.',{exact:true}).waitFor();
  await fp.locator('#market-thread-refresh').click();await fp.locator('#market-messages').getByText('Sí, disponibilidad ficticia el lunes.',{exact:true}).waitFor();await fp.locator('#market-accept').waitFor({state:'visible'});
  await fp.locator('#market-accept').click();await fp.locator('#market-state-cancel').click();assert.equal(await fp.locator('#market-message').isVisible(),true);await fp.locator('#market-accept').click();await fp.locator('#market-state-confirm').click();await fp.getByText('Consulta aceptada.',{exact:true}).waitFor();assert.equal(await fp.locator('#market-message').isVisible(),false);
  await cp.locator('#market-thread-refresh').click();await cp.locator('#market-state').getByText('Aceptada',{exact:true}).waitFor();assert.equal(await cp.locator('#market-message').isVisible(),false);
  for(const size of [{width:360,height:780},{width:390,height:844},{width:1024,height:768},{width:1280,height:900}]){await fp.setViewportSize(size);assert.equal(await fp.evaluate(()=>document.documentElement.scrollWidth<=innerWidth),true);if(size.width<1050)assert.equal(await fp.evaluate(()=>scrollY),0);}
  await fp.setViewportSize({width:390,height:844});await go(fp,'more');await go(fp,'accessibility');for(let i=0;i<9;i++)await fp.locator('#font-up').click();await fp.locator('#theme').click();await go(fp,'marketplace');assert.equal(await fp.evaluate(()=>document.documentElement.scrollWidth<=innerWidth),true);await fp.locator('#market-state').scrollIntoViewIfNeeded();await fp.screenshot({path:path.join(output,'consulta-aceptada-200.png')});
  await cp.locator('#market-back').click();await cp.locator('#market-profile input[name=published]').uncheck();await cp.locator('#market-profile button').click();await cp.getByText('Perfil guardado.',{exact:true}).waitFor();
  await fp.locator('#market-back').click();await fp.locator('#market-search button').click();await fp.locator('#market-empty').getByText('Todavía no hay perfiles publicados para esta búsqueda.',{exact:true}).waitFor();assert.equal(await fp.locator('#market-inbox button').count(),1);
  other=await actor('caregiver-b','caregiver');await go(other.page,'marketplace');await other.page.locator('#market-inbox-empty').getByText('Aún no tienes consultas. Las nuevas conversaciones aparecerán aquí.',{exact:true}).waitFor();assert.equal(await other.page.locator('#market-inbox button').count(),0);
  await fp.locator('#logout').click();assert.equal(await fp.locator('#market-messages').textContent(),'');await fp.locator('#login input[name=email]').fill(family.email);await fp.locator('#login input[name=password]').fill('Synthetic123!');await fp.locator('#login button').click();await fp.getByText('Sesión iniciada. Tus registros están listos.',{exact:true}).waitFor();await go(fp,'marketplace');await fp.locator('#market-inbox button').filter({hasText:'Aceptada'}).waitFor();await fp.locator('#market-inbox button').click();await fp.locator('#market-messages').getByText('Sí, disponibilidad ficticia el lunes.',{exact:true}).waitFor();assert.deepEqual(errors,[]);
  console.log('APROBADO: publicación voluntaria, catálogo, consulta Familia-Cuidador, respuesta, aceptación/cancelación, retirada de perfil, tercera cuenta aislada, reingreso persistente, texto seguro, móvil/tablet/200%. API y base locales reales; correo sustituido.');
 }catch(error){for(const [name,actor] of Object.entries({family,caregiver,other}))if(actor)await actor.page.screenshot({path:path.join(output,'fallo-'+name+'.png')});throw error;}
 finally{await browser.close();await new Promise(r=>server.close(r));}
})().catch(error=>{console.error(error.stack);server.close();process.exitCode=1;});