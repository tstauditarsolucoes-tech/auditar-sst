import test from 'node:test';
import assert from 'node:assert/strict';
import {mkdtempSync,mkdirSync,writeFileSync,rmSync,symlinkSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {createHash} from 'node:crypto';
import {originalTechnicianWeb} from './technician-web-page.mjs';
import {makeProductionServer} from './server.mjs';
import {APP,ORIGIN,EPOCH} from './config.mjs';
const commit='a'.repeat(40);
function fixture(){
 const root=mkdtempSync(join(tmpdir(),'sst-web-fixture-'));
 mkdirSync(join(root,'assets'));mkdirSync(join(root,'canvaskit'));
 const contents={'index.html':'<!doctype html><base href="/"><title>Auditar SST TEST</title>','flutter_bootstrap.js':'synthetic loader',
  'main.dart.js':ORIGIN+' '+EPOCH,'sqlite3.wasm':'synthetic wasm','sqflite_sw.js':'synthetic worker',
  'flutter_service_worker.js':'','assets/AssetManifest.bin':'synthetic manifest','canvaskit/canvaskit.js.symbols':'synthetic debugging'};
 const manifest={project:APP,origin:ORIGIN,commit,sha256:{}};
 for(const [name,value] of Object.entries(contents)){
  writeFileSync(join(root,name),value);manifest.sha256[name]=createHash('sha256').update(value).digest('hex');
 }
 return {root,manifest};
}
test('the original technical site gets root and assets, without replacing the client panel, first access or APIs',async()=>{
 const {root,manifest}=fixture();
 const calls=[];const page=label=>(req,res)=>res.end(label);
 const server=makeProductionServer({probe:async()=> 'ready',technicianWeb:originalTechnicianWeb(root,manifest,commit),portalPage:page('client remains'),firstAccessPage:page('first access remains'),stage:(req,res)=>{calls.push(req.url);res.statusCode=401;res.end();}});
 await new Promise(r=>server.listen(0,'127.0.0.1',r));
 try{
  const base='http://127.0.0.1:'+server.address().port;
  const rootPage=await fetch(base+'/',{redirect:'manual'});
  assert.equal(rootPage.status,200);assert.match(await rootPage.text(),/Auditar SST TEST/);
  const wasm=await fetch(base+'/sqlite3.wasm');assert.equal(wasm.headers.get('content-type'),'application/wasm');assert.equal(await wasm.text(),'synthetic wasm');
  const noWorker=await fetch(base+'/flutter_service_worker.js');assert.equal(noWorker.status,200);assert.equal(await noWorker.text(),'');
  const head=await fetch(base+'/main.dart.js',{method:'HEAD'});assert.equal(head.status,200);assert.equal(await head.text(),'');
  assert.equal(await (await fetch(base+'/cliente')).text(),'client remains');
  assert.equal(await (await fetch(base+'/primeiro-acesso')).text(),'first access remains');
  assert.equal((await fetch(base+'/api/v1/device/session')).status,401);
  assert.deepEqual(calls,['/api/v1/device/session']);
  const health=await (await fetch(base+'/api/health')).json();
  assert.equal(health.technicianWebPreview,true);assert.equal(health.operational,false);
  for(const route of ['/missing','/assets%2FAssetManifest.bin','/canvaskit/canvaskit.js.symbols','/technician-web-manifest.json','/.env','/assets/missing']){
   assert.equal((await fetch(base+route)).status,404,route);
  }
  assert.equal((await fetch(base+'/main.dart.js',{method:'POST'})).status,405);
 }finally{await new Promise(r=>server.close(r));rmSync(root,{force:true,recursive:true});}
});
test('bad origin, exact commit, unexpected entries, symlinks, tampering and diagnostic build are rejected',()=>{
 const {root,manifest}=fixture();
 try{
  const check=()=>originalTechnicianWeb(root,manifest,commit);
  assert.throws(()=>originalTechnicianWeb(root,{...manifest,origin:'https://auditar-sst-web.vercel.app'},commit));
  assert.throws(()=>originalTechnicianWeb(root,manifest,'b'.repeat(40)));
  writeFileSync(join(root,'extra.js'),'x');assert.throws(check);rmSync(join(root,'extra.js'));
  symlinkSync(join(root,'main.dart.js'),join(root,'canvaskit','unexpected.js'));assert.throws(check);rmSync(join(root,'canvaskit','unexpected.js'));
  writeFileSync(join(root,'main.dart.js'),'modified');assert.throws(check);
  const diagnostic=ORIGIN+' '+EPOCH+' ORIGINAL_WEB_SQLITE_REOPEN_OK';
  writeFileSync(join(root,'main.dart.js'),diagnostic);
  manifest.sha256['main.dart.js']=createHash('sha256').update(diagnostic).digest('hex');
  assert.throws(check,/wrong_build/);
 }finally{rmSync(root,{force:true,recursive:true});}
});

test('only the exact empty Flutter service worker marker is accepted; active workers and other empty runtime assets are refused',()=>{
 const {root,manifest}=fixture(),check=()=>originalTechnicianWeb(root,manifest,commit);
 const set=(name,value)=>{writeFileSync(join(root,name),value);manifest.sha256[name]=createHash('sha256').update(value).digest('hex');};
 try{
  assert.doesNotThrow(check);
  set('flutter_service_worker.js','self.addEventListener("fetch",()=>{});');
  assert.throws(check,/asset_invalid/);
  set('flutter_service_worker.js','');assert.doesNotThrow(check);
  set('sqlite3.wasm','');assert.throws(check,/asset_invalid/);
 }finally{rmSync(root,{force:true,recursive:true});}
});

test('exact local PDF modules are served with JavaScript MIME without admitting other executable assets',async()=>{
 const {root,manifest}=fixture();
 const name='assets/pdfjs-6.2.108/';
 mkdirSync(join(root,name),{recursive:true});
 const set=(n,value)=>{writeFileSync(join(root,n),value);manifest.sha256[n]=createHash('sha256').update(value).digest('hex');};
 set(name+'pdf.min.mjs','export const synthetic=true;');
 set(name+'pdf.worker.min.mjs','export const syntheticWorker=true;');
 set(name+'LICENSE','synthetic test license');
 const server=makeProductionServer({probe:async()=> 'ready',technicianWeb:originalTechnicianWeb(root,manifest,commit)});
 await new Promise(r=>server.listen(0,'127.0.0.1',r));
 try{
  const base='http://127.0.0.1:'+server.address().port;
  for(const n of ['pdf.min.mjs','pdf.worker.min.mjs']){
   const response=await fetch(base+'/'+name+n);
   assert.equal(response.status,200);assert.match(response.headers.get('content-type'),/^application\/javascript/);
  }
  assert.equal((await fetch(base+'/'+name+'LICENSE')).status,200);
  set(name+'extra.mjs','export const rejected=true;');
  assert.throws(()=>originalTechnicianWeb(root,manifest,commit),/manifest_invalid/);
 }finally{await new Promise(r=>server.close(r));rmSync(root,{force:true,recursive:true});}
});

test('Minha CIPA opens the same verified web app at its own address, with its own first access',async()=>{
 const {root,manifest}=fixture();
 const page=label=>(req,res)=>res.end(label);
 const make=enabled=>makeProductionServer({probe:async()=> 'ready',technicianWeb:originalTechnicianWeb(root,manifest,commit),firstAccessPage:page('first access remains'),
  ...(enabled?{cipaMemberWeb:true,cipaFirstAccessPage:page('member first access')}:{})});
 const server=make(true),closed=make(false);
 await new Promise(r=>server.listen(0,'127.0.0.1',r));await new Promise(r=>closed.listen(0,'127.0.0.1',r));
 try{
  const base='http://127.0.0.1:'+server.address().port,off='http://127.0.0.1:'+closed.address().port;
  for(const path of ['/minha-cipa','/minha-cipa/','/minha-cipa?from=convite']){
   const r=await fetch(base+path);assert.equal(r.status,200,path);assert.match(await r.text(),/Auditar SST TEST/);
   assert.equal(r.headers.get('content-type'),'text/html; charset=utf-8');
  }
  for(const path of ['/minha-cipa/primeiro-acesso','/minha-cipa/primeiro-acesso/'])assert.equal(await (await fetch(base+path)).text(),'member first access',path);
  assert.equal(await (await fetch(base+'/primeiro-acesso')).text(),'first access remains');
  for(const path of ['/minha-cipa/outra','/minha-cipa/main.dart.js','/minha-cipax'])assert.equal((await fetch(base+path)).status,404,path);
  assert.equal((await fetch(base+'/minha-cipa',{method:'POST'})).status,405);
  for(const path of ['/minha-cipa','/minha-cipa/primeiro-acesso'])assert.equal((await fetch(off+path)).status,404,path);
 }finally{await new Promise(r=>server.close(r));await new Promise(r=>closed.close(r));rmSync(root,{force:true,recursive:true});}
});
