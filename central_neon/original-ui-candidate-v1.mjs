// The recovered original UI is independent of the missing historical backend source.
// This helper is for an explicit compatibility candidate, never a claim of full baseline recovery.
import {readFile,realpath} from 'node:fs/promises';
import {resolve,relative,sep} from 'node:path';
import {createHash} from 'node:crypto';
import {patchOriginalNavigation} from './original-panel-navigation-fix-v1.mjs';
import {patchOriginalPriority} from './original-panel-priority-v1.mjs';
const assets=Object.freeze({
 '/index.html':['src/public/index.html','6b36c9e2b31f03dcb2d119d7a5ee4fd8525e1196','text/html; charset=utf-8'],
 '/cliente-original.js':['src/public/cliente-original.js','4deba2d7356c37320bf30ff9f04c6939c497855f','text/javascript; charset=utf-8'],
 '/auditar-transport.js':['src/public/auditar-transport.js','fc3d1ada58669e570a930956246eb38b5071d9e9','text/javascript; charset=utf-8']
});
const headers={'Cache-Control':'private, no-store','X-Content-Type-Options':'nosniff','X-Robots-Tag':'noindex, nofollow','Referrer-Policy':'no-referrer','Content-Security-Policy':"default-src 'self'; style-src 'self' 'unsafe-inline'; img-src 'self' data: blob:; script-src 'self'; frame-ancestors 'none'; base-uri 'none'; form-action 'self'"};
export async function loadOriginalUiCandidate({directory,compatibilityReady=false,environment}){
 if(compatibilityReady!==true||environment!=='homologacao')throw Error('candidate_disabled');
 const root=await realpath(directory),files=new Map();
 for(const [route,[name,sha1,mime]] of Object.entries(assets)){
  const full=await realpath(resolve(root,name));
  if(relative(root,full)!==name.split('/').join(sep))throw Error('original_ui_path_mismatch');
  const data=await readFile(full);
  if(createHash('sha1').update(data).digest('hex')!==sha1)throw Error('original_ui_hash_mismatch');
  files.set(route,{data,mime});
 }
 return serveVerified(files);
}
// Embedded assets are produced by CI from the verified reference, not a new layout.
export function loadEmbeddedOriginalUi({source,compatibilityReady=false,environment,professional=false,navigationFix=professional,priorityCenter=false}){
 if(compatibilityReady!==true||environment!=='homologacao')throw Error('candidate_disabled');
 const files=new Map();
 for(const [route,[name,sha1,mime]] of Object.entries(assets)){
  const encoded=source?.[name];if(typeof encoded!=='string')throw Error('original_ui_missing');
  const data=Buffer.from(encoded,'base64');
  if(createHash('sha1').update(data).digest('hex')!==sha1)throw Error('original_ui_hash_mismatch');
  files.set(route,{data,mime});
 }
 if(navigationFix){
  // The original bytes were verified above; only the homologation candidate is patched.
  const script=files.get('/cliente-original.js');
  files.set('/cliente-original.js',{...script,data:Buffer.from(patchOriginalNavigation(script.data.toString('utf8')))});
 }
 if(priorityCenter){
  const script=files.get('/cliente-original.js');
  files.set('/cliente-original.js',{...script,data:Buffer.from(patchOriginalPriority(script.data.toString('utf8')))});
 }
 if(professional){
  if(typeof source.professionalCss!=='string')throw Error('professional_css_missing');
  const css=Buffer.from(source.professionalCss,'base64');
  if(!css.length||css.length>64000)throw Error('professional_css_invalid');
  const page=files.get('/index.html');
  const html=page.data.toString('utf8');
  if(!html.includes('</head>')||html.includes('/panel-professional-v15.css'))throw Error('original_head_mismatch');
  files.set('/index.html',{...page,data:Buffer.from(html.replace('</head>','<link rel="stylesheet" href="/panel-professional-v15.css">\r\n</head>'))});
  files.set('/panel-professional-v15.css',{data:css,mime:'text/css; charset=utf-8'});
 }
 return serveVerified(files);
}
function serveVerified(files){
 return request=>{
  const u=new URL(request.url),path=u.pathname==='/'?'/index.html':u.pathname;
  if(!files.has(path))return null;
  if(!['GET','HEAD'].includes(request.method))return new Response(null,{status:405,headers:{...headers,Allow:'GET, HEAD'}});
  const {data,mime}=files.get(path);
  return new Response(request.method==='HEAD'?null:data,{headers:{...headers,'Content-Type':mime,'Content-Length':String(data.length)}});
 };
}
