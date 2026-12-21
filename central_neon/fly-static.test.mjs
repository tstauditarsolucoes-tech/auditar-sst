import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import {createHash} from 'node:crypto';
import {loadStaticPackage,createStaticHandler} from './fly-static.mjs';
const content={'index.html':'<!doctype html><title>Auditar SST</title>','main.dart.js':'console.log(1)',
 'assets/logo auditar.png':Buffer.from([0x89,0x50,0x4e,0x47]),'Auditar-SST.apk':Buffer.from('PK\x03\x04apk')};
const sha=name=>createHash('sha256').update(content[name]).digest('hex');
async function makePackage(names,{manifest}={}){
 const dir=await fs.mkdtemp(path.join(os.tmpdir(),'sst-fly-static-'));
 for(const name of names){await fs.mkdir(path.dirname(path.join(dir,name)),{recursive:true});await fs.writeFile(path.join(dir,name),content[name]);}
 await fs.writeFile(path.join(dir,'SHA256SUMS'),manifest??names.map(n=>`${sha(n)}  ${n}\n`).join(''));
 return dir;
}
const siteNames=['index.html','main.dart.js','assets/logo auditar.png'];
const siteDir=await makePackage(siteNames);
const downloadDir=await makePackage(['Auditar-SST.apk']);
const emptyDir=await fs.mkdtemp(path.join(os.tmpdir(),'sst-fly-empty-'));
test('verified site serves index, assets and cache rules',async()=>{
 const h=createStaticHandler({site:await loadStaticPackage(siteDir),downloads:null});
 const r=h(new Request('https://x.fly.dev/'));assert.equal(r.status,200);assert.match(r.headers.get('content-type'),/^text\/html/);
 assert.equal(await r.text(),content['index.html']);
 assert.equal(r.headers.get('cache-control'),'no-cache');assert.equal(r.headers.get('x-frame-options'),'DENY');
 assert.equal(r.headers.get('referrer-policy'),'no-referrer');assert.equal(r.headers.get('x-content-type-options'),'nosniff');
 assert.equal(r.headers.get('etag'),`"${sha('index.html')}"`);
 const logo=h(new Request('https://x.fly.dev/assets/logo%20auditar.png'));
 assert.equal(logo.headers.get('content-type'),'image/png');assert.equal(logo.headers.get('cache-control'),'public, max-age=3600');
 assert.equal(h(new Request('https://x.fly.dev/main.dart.js')).headers.get('cache-control'),'no-cache');
 const head=h(new Request('https://x.fly.dev/main.dart.js',{method:'HEAD'}));assert.equal(head.status,200);assert.equal(head.body,null);
 assert.equal(h(new Request('https://x.fly.dev/',{headers:{'if-none-match':`"${sha('index.html')}"`}})).status,304);
 assert.equal(h(new Request('https://x.fly.dev/nao-existe.js')).status,404);
 assert.equal(h(new Request('https://x.fly.dev/',{method:'POST'})).status,405);
 assert.equal(h(new Request('https://x.fly.dev/api/v1/qualquer')),null);
 assert.equal(h(new Request('https://x.fly.dev/api/health')),null);
});
test('strange paths never leave the package',async()=>{
 const h=createStaticHandler({site:await loadStaticPackage(siteDir),downloads:await loadStaticPackage(downloadDir)});
 for(const p of ['/%2e%2e/SHA256SUMS','/SHA256SUMS','/download/SHA256SUMS','/%5C..%5Cetc','/a%00b','//index.html','/%E0%A4%A','/assets/../SHA256SUMS'])
  assert.ok([400,404].includes(h(new Request('https://x.fly.dev'+p)).status),p);
});
test('missing site answers 503, corrupted package refuses to load',async()=>{
 assert.equal(await loadStaticPackage(emptyDir),null);
 const down=createStaticHandler({site:null,downloads:null})(new Request('https://x.fly.dev/'));
 assert.equal(down.status,503);assert.match(await down.text(),/site em preparação/);
 const corrupted=await makePackage(siteNames);
 await fs.appendFile(path.join(corrupted,'main.dart.js'),'x');
 await assert.rejects(loadStaticPackage(corrupted),{message:'package_invalid'});
});
test('manifest with unsafe or malformed lines refuses to load',async()=>{
 const line=`${sha('index.html')}  index.html\n`;
 for(const manifest of [`${sha('index.html')}  /etc/passwd\n`,`${sha('index.html')}  ../index.html\n`,`${sha('index.html')}  a\\b\n`,
  line+line,`${sha('index.html')} index.html\n`,'nao-e-hash  index.html\n',`${sha('index.html')}  SHA256SUMS\n`])
  await assert.rejects(loadStaticPackage(await makePackage(['index.html'],{manifest})),{message:'package_invalid'},manifest);
});
test('downloads list files with SHA-256 and force attachment',async()=>{
 const h=createStaticHandler({site:null,downloads:await loadStaticPackage(downloadDir)});
 const page=await h(new Request('https://x.fly.dev/download/')).text();
 assert.match(page,/Auditar SST — instaláveis/);assert.match(page,/Confira o SHA-256 antes de instalar\./);
 assert.match(page,/Auditar-SST\.apk/);assert.match(page,new RegExp(sha('Auditar-SST.apk')));
 assert.equal(h(new Request('https://x.fly.dev/download')).status,200);
 const f=h(new Request('https://x.fly.dev/download/Auditar-SST.apk'));
 assert.equal(f.headers.get('content-type'),'application/vnd.android.package-archive');
 assert.equal(f.headers.get('content-disposition'),'attachment; filename="Auditar-SST.apk"');
 assert.deepEqual(Buffer.from(await f.arrayBuffer()),content['Auditar-SST.apk']);
 assert.equal(createStaticHandler({site:null,downloads:null})(new Request('https://x.fly.dev/download/')).status,404);
});
