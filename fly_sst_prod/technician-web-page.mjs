// Serve only a verified original Flutter artifact. No proxy, no app source,
// no public data API, and no catch-all that can shadow the client panel.
import {createHash} from 'node:crypto';
import {createReadStream,lstatSync,readFileSync,readdirSync} from 'node:fs';
import {join,extname} from 'node:path';
import {fileURLToPath} from 'node:url';
import {APP,ORIGIN,EPOCH} from './config.mjs';

const required=['index.html','flutter_bootstrap.js','main.dart.js','sqlite3.wasm','sqflite_sw.js'];
const rootFiles=new Set([...required,'flutter.js','flutter_service_worker.js','favicon.png','manifest.json','version.json']);
const types={'.html':'text/html; charset=utf-8','.js':'application/javascript; charset=utf-8','.mjs':'application/javascript; charset=utf-8','.json':'application/json; charset=utf-8','.wasm':'application/wasm','.png':'image/png','.jpg':'image/jpeg','.jpeg':'image/jpeg','.webp':'image/webp','.svg':'image/svg+xml','.woff':'font/woff','.woff2':'font/woff2','.ttf':'font/ttf','.otf':'font/otf','.css':'text/css; charset=utf-8','.bin':'application/octet-stream','.frag':'application/octet-stream','.symbols':'application/octet-stream'};
function validName(name){
 const parts=name.split('/');
 if(parts.some(p=>!p||p.startsWith('.')||!/^[A-Za-z0-9_. -]+$/.test(p)))return false;
 if(parts.length===1)return rootFiles.has(name);
 // Exact versioned local PDF.js modules already used by Flutter Printing.
 // Do not widen the general executable asset allowlist.
 if(['assets/pdfjs-6.2.108/pdf.min.mjs','assets/pdfjs-6.2.108/pdf.worker.min.mjs','assets/pdfjs-6.2.108/LICENSE'].includes(name))return true;
 return ['assets','canvaskit','icons'].includes(parts[0])&&
  (Object.hasOwn(types,extname(name).toLowerCase())||name==='assets/NOTICES')&&
  !/\.(?:html|mjs|css)$/i.test(name);
}
const maxFile=64*1024*1024,maxAll=180*1024*1024;
export function originalTechnicianWeb(root,manifest,commit){
 if(!/^[a-f0-9]{40}$/.test(commit??'')||manifest?.project!==APP||manifest?.origin!==ORIGIN||manifest?.commit!==commit||
  !manifest.sha256||Array.isArray(manifest.sha256)||typeof manifest.sha256!=='object'||!lstatSync(root).isDirectory())throw Error('technician_web_manifest_invalid');
 const expected=Object.entries(manifest.sha256);
 if(expected.length>256||expected.some(([name,hash])=>!validName(name)||!/^[a-f0-9]{64}$/.test(hash))||
  required.some(name=>!Object.hasOwn(manifest.sha256,name)))throw Error('technician_web_manifest_invalid');
 const files=new Map(); let total=0;
 function walk(rel=''){
  for(const part of readdirSync(join(root,rel))){
   const name=rel?rel+'/'+part:part,filename=join(root,name),stat=lstatSync(filename);
   if(stat.isDirectory()){
    if(!['assets','canvaskit','icons'].includes(name.split('/')[0])||name.split('/').some(p=>p.startsWith('.')||!/^[A-Za-z0-9_. -]+$/.test(p)))throw Error('technician_web_asset_invalid');
    walk(name);continue;
   }
   if(!stat.isFile()||!validName(name)||!Object.hasOwn(manifest.sha256,name)||(name==='flutter_service_worker.js'?stat.size!==0:stat.size<1)||stat.size>maxFile||(total+=stat.size)>maxAll)throw Error('technician_web_asset_invalid');
   const data=readFileSync(filename);
   if(createHash('sha256').update(data).digest('hex')!==manifest.sha256[name])throw Error('technician_web_checksum_mismatch');
   if(name==='main.dart.js'&&(!data.includes(ORIGIN)||!data.includes(EPOCH)||data.includes('ORIGINAL_WEB_SQLITE_REOPEN_OK')))throw Error('technician_web_wrong_build');
   if(name==='index.html'&&!/<base\s+href=["']\/["']\s*\/?>/i.test(data.toString('utf8')))throw Error('technician_web_wrong_base');
   files.set(name,{filename,size:stat.size,type:(name==='assets/NOTICES'||name==='assets/pdfjs-6.2.108/LICENSE')?'text/plain; charset=utf-8':types[extname(name).toLowerCase()]});
  }
 }
 walk();
 if(files.size!==expected.length)throw Error('technician_web_incomplete');
 return (req,res,rawPath)=>{
  if(!['GET','HEAD'].includes(req.method)||typeof rawPath!=='string'||!rawPath.startsWith('/')||/%(?:2f|5c|25|2e|00)/i.test(rawPath)||rawPath.includes('\\'))return false;
  let name;try{name=rawPath==='/'?'index.html':decodeURIComponent(rawPath.slice(1));}catch{return false;}
  // Symbol maps are debugging files, not runtime assets.
  if(!validName(name)||name.endsWith('.symbols'))return false;
  const file=files.get(name);if(!file)return false;
  res.statusCode=200;res.setHeader('Content-Type',file.type);res.setHeader('Content-Length',file.size);
  res.setHeader('Cache-Control','no-store');res.setHeader('X-Robots-Tag','noindex, nofollow');
  res.setHeader('X-Frame-Options','DENY');res.setHeader('X-Content-Type-Options','nosniff');
  if(req.method==='HEAD')res.end();
  else{const stream=createReadStream(file.filename);stream.on('error',()=>res.destroy());stream.pipe(res);}
  return true;
 };
}

export function loadOriginalTechnicianWeb(commit){
 const root=fileURLToPath(new URL('./technician-web/',import.meta.url));
 const manifest=JSON.parse(readFileSync(new URL('./technician-web-manifest.json',import.meta.url),'utf8'));
 return originalTechnicianWeb(root,manifest,commit);
}
