import test from 'node:test';
import assert from 'node:assert/strict';
import {createNeonFunctionsHandler} from './neon-functions-adapter-v1.mjs';
const origin='https://br-noisy-mode-bess53yc-auditarsst.compute.c-9.us-east-2.aws.neon.tech';
const env={NEON_BRANCH_ID:'br-noisy-mode-bess53yc',SST_ENVIRONMENT:'homologacao',SST_NATIVE_ENABLED:'true',SST_NEON_FUNCTIONS_ENABLED:'true',SST_DATABASE_URL:'postgresql://auditar_sst_native_login:qa@ep-divine-butterfly-bea0o7k0.c-9.us-east-2.aws.neon.tech/neondb'};
const makeAuth=()=>({verify:async()=> 'synthetic-subject'});
const req=(path,token='a.b.c')=>new Request(origin+path,{headers:{Authorization:'Bearer '+token}});
test('only session pilot, disabled by default, no public data',async()=>{
 const h=createNeonFunctionsHandler({env:{},Pool:class{constructor(){throw Error('unexpected');}}});
 assert.equal((await h(req('/api/v1/device/session'))).status,503);
 assert.equal((await h(req('/api/v1/auth/device-login'))).status,404);
 const health=await(await h(req('/'))).json();
 assert.equal(health.apiEnabled,false);assert.equal(health.storageEnabled,false);
});
test('requires dedicated database URL and rejects injected owner',async()=>{
 const h=createNeonFunctionsHandler({env:{...env,SST_DATABASE_URL:undefined,DATABASE_URL:env.SST_DATABASE_URL},makeAuth,Pool:class{constructor(){throw Error('unexpected');}},preflight:()=>{throw Error('unexpected');}});
 assert.equal((await h(req('/api/v1/device/session'))).status,503);
 const h2=createNeonFunctionsHandler({env:{...env,NEON_BRANCH_ID:'other'}});
 assert.equal((await h2(req('/api/v1/device/session'))).status,503);
});
test('pilot uses native runtime only after successful preflight and closes pool',async()=>{
 let closed=0,called=0;
 class Pool{constructor(opts){assert.equal(opts.user,'auditar_sst_native_login');assert.equal(opts.ssl.rejectUnauthorized,true);}async end(){closed++;}}
 const h=createNeonFunctionsHandler({env,Pool,makeAuth,preflight:async()=>({ok:true}),makeRuntime:({env,extractPdf,trustedClientIp})=>async r=>{
  called++;assert.equal(env.SST_MANAGEMENT_DRAFT,'false');assert.equal(extractPdf,null);assert.equal(trustedClientIp(r),null);
  return Response.json({ok:true});
 }});
 assert.equal((await h(req('/api/v1/device/session','invalid'))).status,401);
 assert.equal((await h(req('/api/v1/device/session'))).status,200);
 assert.equal(called,1);assert.equal(closed,1);
});

test('signed-looking invalid JWT never reaches preflight or database',async()=>{
 let touched=0;
 const h=createNeonFunctionsHandler({env,Pool:class{constructor(){touched++;}},makeAuth:()=>({verify:async()=>{throw Error('invalid signature');}}),preflight:async()=>{touched++;return {ok:true};}});
 assert.equal((await h(req('/api/v1/device/session'))).status,401);
 assert.equal(touched,0);
});
