// Static packages for the Fly host: only files listed in SHA256SUMS, verified at load, served from disk.
import {createHash} from 'node:crypto';
import {createReadStream} from 'node:fs';
import fs from 'node:fs/promises';
import path from 'node:path';
import {Readable} from 'node:stream';
const MANIFEST='SHA256SUMS';
const types={'.html':'text/html; charset=utf-8','.js':'text/javascript; charset=utf-8','.mjs':'text/javascript; charset=utf-8',
 '.json':'application/json','.wasm':'application/wasm','.png':'image/png','.ico':'image/x-icon','.svg':'image/svg+xml',
 '.ttf':'font/ttf','.otf':'font/otf','.woff2':'font/woff2','.apk':'application/vnd.android.package-archive',
 '.exe':'application/vnd.microsoft.portable-executable','.zip':'application/zip','.txt':'text/plain; charset=utf-8'};
const noCache=new Set(['/index.html','/flutter_bootstrap.js','/main.dart.js','/sqflite_sw.js','/flutter_service_worker.js','/version.json']);
const security={'X-Content-Type-Options':'nosniff','Referrer-Policy':'no-referrer','X-Frame-Options':'DENY'};
const invalid=()=>Error('package_invalid');
const safePath=p=>!p.startsWith('/')&&!/[\\\0\r]/.test(p)&&p.split('/').every(s=>s&&s!=='.'&&s!=='..')&&p!==MANIFEST;
async function fileSha(file){const h=createHash('sha256');for await(const c of createReadStream(file))h.update(c);return h.digest('hex');}
export async function loadStaticPackage(root){
 let manifest;
 try{manifest=await fs.readFile(path.join(root,MANIFEST));}
 catch(e){if(e?.code==='ENOENT')return null;throw invalid();}
 const files=new Map();
 try{
  const lines=manifest.toString('utf8').split('\n');
  if(lines.pop()!=='')throw invalid();
  for(const line of lines){
   const m=/^([0-9a-f]{64}) {2}(.+)$/.exec(line);
   if(!m||!safePath(m[2])||files.has('/'+m[2]))throw invalid();
   const file=path.join(root,m[2]),stat=await fs.lstat(file);
   if(!stat.isFile()||await fileSha(file)!==m[1])throw invalid();
   files.set('/'+m[2],{file,size:stat.size,type:types[path.extname(m[2]).toLowerCase()]??'application/octet-stream',sha256:m[1]});
  }
 }catch{throw invalid();}
 if(!files.size)throw invalid();
 return {digest:createHash('sha256').update(manifest).digest('hex'),files};
}
const escape=s=>s.replace(/[&<>"']/g,c=>`&#${c.charCodeAt(0)};`);
const page=(status,title,body)=>new Response(`<!doctype html><html lang="pt-BR"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>${title}</title><style>body{font-family:system-ui,sans-serif;max-width:720px;margin:2rem auto;padding:0 1rem;line-height:1.5}li{margin:1rem 0}code{word-break:break-all;font-size:.85em}</style></head><body>${body}</body></html>`,
 {status,headers:{...security,'Content-Type':'text/html; charset=utf-8','Cache-Control':'no-cache','Content-Security-Policy':"default-src 'none'; style-src 'unsafe-inline'"}});
function downloadIndex(pkg){
 const items=[...pkg.files].map(([key,f])=>{const name=escape(key.slice(1));
  return `<li><a href="/download/${encodeURI(key.slice(1))}">${name}</a> · ${(f.size/1048576).toLocaleString('pt-BR',{maximumFractionDigits:1})} MB<br>SHA-256: <code>${f.sha256}</code></li>`;}).join('');
 return page(200,'Auditar SST — instaláveis',`<h1>Auditar SST — instaláveis</h1><p>Confira o SHA-256 antes de instalar.</p><ul>${items}</ul>`);
}
function serve(request,f,cacheControl,extra={}){
 const etag=`"${f.sha256}"`,headers={...security,'Content-Type':f.type,'Cache-Control':cacheControl,'ETag':etag,...extra};
 if(request.headers.get('if-none-match')===etag)return new Response(null,{status:304,headers});
 headers['Content-Length']=String(f.size);
 if(request.method==='HEAD')return new Response(null,{status:200,headers});
 return new Response(Readable.toWeb(createReadStream(f.file)),{status:200,headers});
}
export function createStaticHandler({site,downloads}){
 return request=>{
  const url=new URL(request.url);
  if(url.pathname==='/api'||url.pathname.startsWith('/api/'))return null;
  if(!['GET','HEAD'].includes(request.method))return new Response(null,{status:405,headers:{...security,'Allow':'GET, HEAD'}});
  let p;
  try{p=decodeURIComponent(url.pathname);}catch{return new Response(null,{status:400,headers:security});}
  if(/[\\\0]/.test(p))return new Response(null,{status:400,headers:security});
  const notFound=()=>new Response(null,{status:404,headers:security});
  if(p==='/download'||p==='/download/')return downloads?downloadIndex(downloads):notFound();
  if(p.startsWith('/download/')){
   const f=downloads?.files.get(p.slice('/download'.length));
   if(!f)return notFound();
   const name=path.posix.basename(p).replace(/[^A-Za-z0-9._-]/g,'_');
   return serve(request,f,'no-cache',{'Content-Disposition':`attachment; filename="${name}"`});
  }
  if(!site)return p==='/'?page(503,'Auditar SST','<p>Auditar SST — site em preparação.</p>'):notFound();
  const key=p==='/'?'/index.html':p,f=site.files.get(key);
  return f?serve(request,f,noCache.has(key)?'no-cache':'public, max-age=3600'):notFound();
 };
}
