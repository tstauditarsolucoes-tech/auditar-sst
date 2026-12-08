// Host only the exact recovered Vercel client baseline. No alternate UI.
// Until all seven source hashes match, initialization is refused.
import {readFile,realpath} from 'node:fs/promises';
import {resolve,relative,isAbsolute} from 'node:path';
import {createHash} from 'node:crypto';
const baseline=Object.freeze({
 'src/api/health.mjs':'7e48c0ecdc714f3a13f6e2df966f736e0a746b9c',
 'src/api/legacy.mjs':'efeb34655389ea08ccb99ed15e1265924d0afb4c',
 'src/package.json':'03268d7dd3388c91f9205563226ace9b7f5d1cfb',
 'src/public/auditar-transport.js':'fc3d1ada58669e570a930956246eb38b5071d9e9',
 'src/public/cliente-original.js':'4deba2d7356c37320bf30ff9f04c6939c497855f',
 'src/public/index.html':'6b36c9e2b31f03dcb2d119d7a5ee4fd8525e1196',
 'src/vercel.json':'33decbf349a59848aeb4a8f7e636579412489139'
});
const assets=Object.freeze({
 '/':['src/public/index.html','text/html; charset=utf-8'],
 '/index.html':['src/public/index.html','text/html; charset=utf-8'],
 '/cliente-original.js':['src/public/cliente-original.js','text/javascript; charset=utf-8'],
 '/auditar-transport.js':['src/public/auditar-transport.js','text/javascript; charset=utf-8']
});
const headers={
 'Cache-Control':'private, no-store',
 'X-Robots-Tag':'noindex, nofollow',
 'X-Content-Type-Options':'nosniff',
 'Referrer-Policy':'no-referrer',
 'Content-Security-Policy':"default-src 'self'; style-src 'self' 'unsafe-inline'; img-src 'self' data: blob:; script-src 'self'; frame-ancestors 'none'; base-uri 'none'; form-action 'self'"
};
export async function loadVerifiedOriginalPanel(directory){
 const root=await realpath(directory),files=new Map();
 for(const [path,hash] of Object.entries(baseline)){
  const file=await realpath(resolve(root,path));
  const rel=relative(root,file);
  if(rel!==path.split('/').join(process.platform==='win32'?'\\':'/')||isAbsolute(rel))throw Error('baseline_path_mismatch');
  const bytes=await readFile(file);
  if(createHash('sha1').update(bytes).digest('hex')!==hash)throw Error('baseline_hash_mismatch');
  if(path.startsWith('src/public/'))files.set(path,bytes);
 }
 return request=>{
  const path=new URL(request.url).pathname;
  if(!Object.hasOwn(assets,path))return null;
  if(!['GET','HEAD'].includes(request.method))return new Response(null,{status:405,headers:{...headers,Allow:'GET, HEAD'}});
  const [file,mime]=assets[path],bytes=files.get(file);
  return new Response(request.method==='HEAD'?null:bytes,{status:200,headers:{...headers,'Content-Type':mime,'Content-Length':String(bytes.length)}});
 };
}
