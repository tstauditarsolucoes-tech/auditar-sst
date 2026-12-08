import test from 'node:test';
import assert from 'node:assert/strict';
import {recoveryPage} from './neon-recovery-page-v1.mjs';
const origin='https://br-noisy-mode-bess53yc-auditarsst.compute.c-9.us-east-2.aws.neon.tech';
const env={NEON_BRANCH_ID:'br-noisy-mode-bess53yc',SST_ENVIRONMENT:'homologacao',SST_RECOVERY_UI:'true'};
test('recovery accepts direct, tracked and trailing slash links',()=>{
 for(const path of ['/recuperar-acesso','/recuperar-acesso?utm_source=chatgpt.com','/recuperar-acesso/?utm_source=chatgpt.com']){
  const r=recoveryPage(new Request(origin+path),env);assert.equal(r?.status,200);assert.equal(r.headers.get('Cache-Control'),'no-store');
 }
});
test('recovery rejects arbitrary parameters, wrong origin, non-GET and disabled environments',()=>{
 for(const path of ['/recuperar-acesso?password=x','/api/health','/recuperar-acesso?redirect=https://example.com'])assert.equal(recoveryPage(new Request(origin+path),env),null);
 assert.equal(recoveryPage(new Request(origin+'/recuperar-acesso',{method:'POST'}),env),null);
 assert.equal(recoveryPage(new Request('https://example.com/recuperar-acesso'),env),null);
 assert.equal(recoveryPage(new Request(origin+'/recuperar-acesso'),{...env,SST_RECOVERY_UI:'false'}),null);
});