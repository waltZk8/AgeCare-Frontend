const http=require('node:http'),fs=require('node:fs'),path=require('node:path');
const root=path.resolve(__dirname,'../demo-web');
const mime={'.html':'text/html','.mjs':'text/javascript','.js':'text/javascript','.css':'text/css','.png':'image/png','.svg':'image/svg+xml','.json':'application/json','.webmanifest':'application/manifest+json','.jpg':'image/jpeg'};
http.createServer((request,response)=>{
 if(request.url.startsWith('/api/') || request.url.startsWith('/__qa/')){
  const upstream=http.request({hostname:'127.0.0.1',port:8126,path:request.url,method:request.method,headers:{...request.headers,host:'127.0.0.1:8126'}},result=>{response.writeHead(result.statusCode,result.headers);result.pipe(response);});
  upstream.on('error',()=>{response.writeHead(502);response.end('QA backend unavailable');});request.pipe(upstream);return;
 }
 let url=new URL(request.url,'http://127.0.0.1');let target=path.resolve(root,'.'+decodeURIComponent(url.pathname));
 if(!target.startsWith(root+path.sep) && target!==root){response.writeHead(403).end();return;}
 if(fs.existsSync(target)&&fs.statSync(target).isDirectory())target=path.join(target,'index.html');
 if(!fs.existsSync(target)){response.writeHead(404).end();return;}
 response.setHeader('Content-Type',mime[path.extname(target)]||'application/octet-stream');
 response.setHeader('Cache-Control','no-store');
 response.setHeader('Service-Worker-Allowed','/conectado');
 response.setHeader('Content-Security-Policy',"default-src 'self'; script-src 'self'; worker-src 'self'; style-src 'self' 'unsafe-inline'; img-src 'self' data: blob:; media-src 'self' blob:; connect-src 'self'; object-src 'none'; base-uri 'self'; frame-ancestors 'none'; form-action 'self'");
 fs.createReadStream(target).pipe(response);
}).listen(8226,'127.0.0.1',()=>console.log('QA web ready: http://127.0.0.1:8226/conectado/'));
