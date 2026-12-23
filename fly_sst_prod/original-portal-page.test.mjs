import test from 'node:test';
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {fileURLToPath} from 'node:url';
import {originalPortalPage} from './original-portal-page.mjs';
import {makeProductionServer} from './server.mjs';

const path=f=>fileURLToPath(new URL(f,import.meta.url));
const html=execFileSync(process.execPath,[path('../central_neon/build-original-portal-qa.mjs'),path('./original-client-portal.html'),'--production-preview'],{encoding:'utf8'});
test('the uploaded original UI builds without Apps Script and includes an explicit preview notice',()=>{
 assert.ok(html.includes('Área do Cliente • Auditar SST'));
 assert.ok(html.includes('Prévia de integração'));
 assert.ok(html.includes('id="loginForm"'));
 assert.ok(html.includes('productionPreview:true'));
 assert.ok(html.includes('createPortalBridge((url,options)=>globalThis.fetch(url,options)'));
 assert.ok(!html.includes('Administrador da Auditar: utilize'));
 assert.ok(html.includes('clientPortalCompanyData'));
 assert.ok(!html.includes('google.script.run'));
 assert.ok(!html.includes("sessionStorage.setItem('auditar_client_portal_session',token)"));
 assert.throws(()=>originalPortalPage(html.replace('<script>','<script src="https://example.invalid/script.js">')));
 assert.throws(()=>originalPortalPage(html.replace('Prévia de integração','Publicação definitiva')));
});

test('same-origin preview document, strict script hash, no-store, no credentials, no operational release',async()=>{
 let probed=0;
 const s=makeProductionServer({probe:async()=>{probed++;return 'ready';},portalPage:originalPortalPage(html)});
 await new Promise(r=>s.listen(0,'127.0.0.1',r));
 try{
  const base='http://127.0.0.1:'+s.address().port;
  const res=await fetch(base+'/cliente');assert.equal(res.status,200);
  assert.match(res.headers.get('content-type'),/^text\/html/);
  const csp=res.headers.get('content-security-policy');
  const hash=createHash('sha256').update(html.match(/<script>([\s\S]*?)<\/script>/)[1]).digest('base64');
  assert.ok(csp.includes("script-src 'sha256-"+hash+"'"));
  assert.ok(csp.includes("connect-src 'self'")&&csp.includes("frame-ancestors 'none'"));
  assert.equal(res.headers.get('cache-control'),'no-store');
  assert.equal(await res.text(),html);assert.equal(probed,0);
  assert.equal((await fetch(base+'/cliente',{method:'HEAD'})).status,200);
  assert.equal((await fetch(base+'/cliente',{method:'POST'})).status,405);
  assert.equal((await fetch(base+'/cliente?other=1')).status,200);
  const health=await (await fetch(base+'/api/health')).json();
  assert.equal(health.portalPreview,true);assert.equal(health.operational,false);
 }finally{await new Promise(r=>s.close(r));}
});
test('admin preview is separately built with original navigation and unified role login',()=>{
 const admin=execFileSync(process.execPath,[path('../central_neon/build-original-portal-qa.mjs'),path('./original-client-portal.html'),'--production-preview','--admin-preview'],{encoding:'utf8'});
 assert.ok(admin.includes('allowAdminPreview:true'));
 assert.ok(admin.includes('Cliente e Central ADM'));
 assert.ok(admin.includes('previewCompanyForm'));
 assert.ok(admin.includes('Editar permissões'));
 assert.ok(admin.includes('Editar técnico'));
 assert.ok(admin.includes('Arquivar painel'));
 assert.ok(admin.includes('Restaurar painel'));
 assert.ok(admin.includes('previewArchivePanel'));
 assert.ok(admin.includes('previewReviewCorrection'));
 assert.ok(admin.includes('Conferir evidência'));
 assert.ok(admin.includes('Registrar decisão'));
 assert.ok(!admin.includes('google.script.run'));
 assert.ok(html.includes('allowAdminPreview:false'));
 assert.equal(typeof originalPortalPage(admin),'function');
});
