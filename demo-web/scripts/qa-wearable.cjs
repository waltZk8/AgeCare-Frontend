// Requiere el servidor QA efímero del backend en 127.0.0.1:8767.
const {chromium}=require(process.env.PLAYWRIGHT_MODULE||'playwright');
const fs=require('node:fs/promises'),http=require('node:http'),path=require('node:path'),assert=require('node:assert/strict');
const root=path.resolve(__dirname,'..');
if(!process.env.QA_OUTPUT_DIR)throw new Error('Define QA_OUTPUT_DIR fuera del repositorio.');
const output=path.resolve(process.env.QA_OUTPUT_DIR);
const server=http.createServer(async(req,res)=>{
  try{
    const pathname=new URL(req.url,'http://localhost').pathname;
    if(pathname.startsWith('/api/v1/')){
      const chunks=[];for await(const chunk of req)chunks.push(chunk);
      const upstream=await fetch('http://127.0.0.1:8767'+req.url,{method:req.method,
        headers:{'Content-Type':'application/json',...(req.headers.authorization?{Authorization:req.headers.authorization}:{})},
        body:['GET','HEAD'].includes(req.method)?undefined:Buffer.concat(chunks)});
      res.writeHead(upstream.status,{'Content-Type':'application/json'});return res.end(Buffer.from(await upstream.arrayBuffer()));
    }
    const route=pathname==='/conectado'||pathname==='/conectado/'?'/conectado/index.html':pathname;
    const file=path.resolve(root,'.'+decodeURIComponent(route));
    if(!file.startsWith(root+path.sep))return res.writeHead(403).end();
    const body=await fs.readFile(file);
    res.setHeader('Content-Type',({'.html':'text/html','.mjs':'text/javascript','.js':'text/javascript','.css':'text/css','.png':'image/png','.svg':'image/svg+xml'})[path.extname(file)]||'application/octet-stream');
    res.end(body);
  }catch(error){res.writeHead(500).end('Error QA local');}
});
(async()=>{
  await fs.mkdir(output,{recursive:true});await new Promise(resolve=>server.listen(0,'127.0.0.1',resolve));
  const browser=await chromium.launch(),errors=[];
  const family=await browser.newPage({viewport:{width:390,height:844}});
  const elder=await browser.newPage({viewport:{width:1024,height:768}});
  const outsider=await browser.newPage({viewport:{width:390,height:844}});
  const base=`http://127.0.0.1:${server.address().port}`;
  async function login(page,role){page.on('pageerror',error=>errors.push(error.message));await page.goto(base+'/conectado');await page.locator('#login input[name=email]').fill(role+'@example.com');await page.locator('#login input[name=password]').fill('Synthetic123!');await page.locator('#login button').click();await page.locator('#session').waitFor();}
  async function open(page){
    const more=page.locator('#session [data-page=more]:visible');if(await more.count()===0)await page.locator('#menu-toggle').click();
    await page.locator('#session [data-page=more]:visible').first().click();await page.locator('section[data-view=more] [data-page=wearable]').click();
    await page.locator('section[data-view=wearable]').waitFor();
  }
  async function overflow(page){assert.equal(await page.evaluate(()=>document.documentElement.scrollWidth>innerWidth+1),false);}
  try{
    await login(family,'family');await open(family);await family.locator('#wearable-date').fill('2026-10-01');await family.locator('#wearable-date').dispatchEvent('change');
    await family.locator('#wearable-settings').waitFor();assert.equal(await family.locator('#wearable-enable-simulation').isDisabled(),true);
    await family.locator('#wearable-consent').check();await family.locator('#wearable-enable-simulation').click();
    await family.locator('#wearable-mode').filter({hasText:'Simulación'}).waitFor();await family.locator('#wearable-sync').click();
    await family.locator('#wearable-list article').first().waitFor();assert.equal(await family.locator('#wearable-list article').count(),18);
    await overflow(family);await family.screenshot({path:path.join(output,'pulsera-movil.png'),fullPage:true});
    const size=await family.locator('#wearable-sync').boundingBox();assert.ok(size.height>=48);
    await login(elder,'elder');
    const more=elder.locator('#session [data-page=more]:visible');if(await more.count()===0)await elder.locator('#menu-toggle').click();
    await elder.locator('#session [data-page=more]:visible').first().click();await elder.locator('section[data-view=more] [data-page=wearable]').click();
    await elder.locator('#wearable-date').fill('2026-10-01');await elder.locator('#wearable-date').dispatchEvent('change');await elder.locator('#wearable-list article').first().waitFor();
    assert.equal(await elder.locator('#wearable-list article').count(),18);assert.equal(await elder.locator('#wearable-settings').isVisible(),false);assert.equal(await elder.locator('#wearable-sync').isVisible(),false);
    await overflow(elder);await elder.screenshot({path:path.join(output,'pulsera-tablet-adulto.png'),fullPage:true});
    await family.locator('#wearable-sync').click();await family.locator('#status').filter({hasText:'0 lecturas nuevas'}).waitFor();assert.equal(await family.locator('#wearable-list article').count(),18);
    await family.evaluate(()=>{document.documentElement.style.fontSize='36px';document.documentElement.dataset.largeText='true';});await overflow(family);await family.screenshot({path:path.join(output,'pulsera-texto-200.png'),fullPage:true});
    await login(outsider,'outsider');await open(outsider);await outsider.locator('#wearable-empty').filter({hasText:'Selecciona una persona'}).waitFor();assert.equal(await outsider.locator('#wearable-list article').count(),0);
    await family.locator('#wearable-disable').click();await family.locator('#wearable-mode').filter({hasText:'desactivada'}).waitFor();assert.equal(await family.locator('#wearable-list article').count(),0);
    await family.locator('#logout').click();assert.equal(await family.locator('#wearable-list article').count(),0);
    assert.deepEqual(errors,[]);
    console.log('QA aprobado: API/base efímera reales; Familia genera, Adulto mayor lee, ajeno sin datos, reintentos, desactivación, salida; móvil/tablet/200%, sin errores JS.');
  }finally{await browser.close();server.close();}
})().catch(error=>{console.error(error);server.close();process.exitCode=1;});
