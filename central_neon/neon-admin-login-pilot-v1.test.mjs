import test from 'node:test';
import assert from 'node:assert/strict';
import {createAdminLoginPilot} from './neon-admin-login-pilot-v1.mjs';
const origin='https://br-noisy-mode-bess53yc-auditarsst.compute.c-9.us-east-2.aws.neon.tech',email='admin@example.test';
const env={NEON_BRANCH_ID:'br-noisy-mode-bess53yc',SST_ENVIRONMENT:'homologacao',SST_ADMIN_LOGIN_QA:'true',SST_ADMIN_QA_EMAIL:email,SST_LOGIN_LIMIT_SECRET:'x'.repeat(32)};
const req=(body,originHeader=origin)=>new Request(origin+'/api/qa/admin-login',{method:'POST',headers:{Origin:originHeader,'Content-Type':'application/json'},body:JSON.stringify(body)});
test('login gate rejects wrong origin, disabled, unknown email and extra fields before DB',async()=>{
 let touched=0;const opts={env,preflight:async()=>{touched++;return {ok:true}}};
 const h=createAdminLoginPilot(opts);
 assert.equal((await h(req({email,password:'fake'},'https://example.test'))).status,403);
 assert.equal((await h(req({email:'other@example.test',password:'fake'}))).status,401);
 assert.equal((await h(req({email,password:'fake',extra:true}))).status,400);
 assert.equal((await createAdminLoginPilot({...opts,env:{...env,SST_ADMIN_LOGIN_QA:'false'}})(req({email,password:'fake'}))).status,404);
 assert.equal(touched,0);
});
test('login page supports tracked URLs and does not expose credentials',async()=>{
 const h=createAdminLoginPilot({env});
 const r=await h(new Request(origin+'/testar-acesso?utm_source=chatgpt.com'));
 assert.equal(r.status,200);assert.equal(r.headers.get('Cache-Control'),'no-store');assert.ok(!(await r.text()).includes(email));
 assert.equal((await h(new Request(origin+'/testar-acesso?password=x'))).status,404);
});