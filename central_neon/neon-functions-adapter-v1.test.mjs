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

const objectPath='/api/v1/companies/00000000-0000-4000-8000-000000000001/external-reports/00000000-0000-4000-8000-000000000002/storage-check';
const objectEnv={...env,SST_EXTERNAL_REPORT_OBJECTS:'true',AWS_ENDPOINT_URL_S3:'https://br-noisy-mode-bess53yc.storage.c-9.us-east-2.aws.neon.tech',AWS_REGION:'us-east-2',AWS_ACCESS_KEY_ID:'fake',AWS_SECRET_ACCESS_KEY:'fake'};
const objectReq=(body='{"confirmedNewDataSource":true}',token='a.b.c')=>new Request(origin+objectPath,{method:'POST',headers:{Authorization:'Bearer '+token,'Content-Type':'application/json'},body});
test('object copy route requires separate opt-in and explicit confirmation',async()=>{
 let touches=0;
 const opts={Pool:class{constructor(){touches++;}},makeAuth,preflight:async()=>{touches++;return {ok:true};}};
 assert.equal((await createNeonFunctionsHandler({...opts,env})(objectReq())).status,503);
 const handler=createNeonFunctionsHandler({...opts,env:objectEnv});
 assert.equal((await handler(objectReq('{"confirmedNewDataSource":false}'))).status,400);
 assert.equal((await handler(objectReq('{"confirmedNewDataSource":true,"key":"elsewhere"}'))).status,400);
 assert.equal((await handler(objectReq('x'.repeat(257)))).status,400);
 assert.equal(touches,0);
});
test('authorized object check uses server-derived scope and closes resources',async()=>{
 let dbClosed=0,storageClosed=0,calls=0;
 const handler=createNeonFunctionsHandler({env:objectEnv,Pool:class{async end(){dbClosed++;}},makeAuth,preflight:async()=>({ok:true}),
  makeDatabase:()=>({transaction:async()=>{}}),
  makeObjectStorage:opts=>{assert.equal(opts.endpoint,objectEnv.AWS_ENDPOINT_URL_S3);return {close(){storageClosed++;}};},
  makeObjectBridge:({enabled})=>async args=>{calls++;assert.equal(enabled,true);assert.equal(args.subject,'synthetic-subject');assert.equal(args.company,'00000000-0000-4000-8000-000000000001');assert.equal(args.reportId,'00000000-0000-4000-8000-000000000002');assert.equal(args.confirmedNewDataSource,true);return {ok:true,shadowVerified:true};}
 });
 const r=await handler(objectReq());assert.equal(r.status,200);assert.equal((await r.json()).shadowVerified,true);assert.deepEqual([calls,dbClosed,storageClosed],[1,1,1]);
});
test('invalid JWT for PDF copy never opens database or storage',async()=>{
 let touched=0;
 const h=createNeonFunctionsHandler({env:objectEnv,Pool:class{constructor(){touched++;}},makeAuth:()=>({verify:async()=>{throw Error('invalid signature');}}),preflight:async()=>{touched++;return {ok:true};},makeObjectStorage:()=>{touched++;}});
 assert.equal((await h(objectReq())).status,401);assert.equal(touched,0);
});

const photoPath='/api/v1/companies/00000000-0000-4000-8000-000000000001/findings/00000000-0000-4000-8000-000000000002/external-photos/00000000-0000-4000-8000-000000000003/storage-check';
const photoEnv={...objectEnv,SST_EXTERNAL_REPORT_OBJECTS:'false',SST_EXTERNAL_PHOTO_OBJECTS:'true'};
const photoReq=(body='{"confirmedNewDataSource":true}',token='a.b.c',path=photoPath)=>new Request(origin+path,{method:'POST',headers:{Authorization:'Bearer '+token,'Content-Type':'application/json'},body});
test('photo pilot requires independent flag, exact route and confirmation',async()=>{
 let touches=0;
 const opts={Pool:class{constructor(){touches++;}},makeAuth,preflight:async()=>{touches++;return {ok:true};}};
 assert.equal((await createNeonFunctionsHandler({...opts,env:objectEnv})(photoReq())).status,503);
 const h=createNeonFunctionsHandler({...opts,env:photoEnv});
 assert.equal((await h(objectReq())).status,503);
 assert.equal((await h(photoReq('{"confirmedNewDataSource":false}'))).status,400);
 assert.equal((await h(photoReq('{"confirmedNewDataSource":true,"key":"elsewhere"}'))).status,400);
 assert.equal((await h(photoReq(undefined,undefined,photoPath+'?extra=1'))).status,404);
 assert.equal(touches,0);
});
test('photo pilot passes exactly company finding and asset, closes resources',async()=>{
 let dbClosed=0,storageClosed=0,calls=0;
 const h=createNeonFunctionsHandler({env:photoEnv,Pool:class{async end(){dbClosed++;}},makeAuth,preflight:async()=>({ok:true}),
  makeDatabase:()=>({transaction:async()=>{}}),
  makeObjectStorage:()=>({close(){storageClosed++;}}),
  makePhotoBridge:({enabled})=>async args=>{calls++;assert.equal(enabled,true);assert.deepEqual(args,{subject:'synthetic-subject',company:'00000000-0000-4000-8000-000000000001',findingId:'00000000-0000-4000-8000-000000000002',assetId:'00000000-0000-4000-8000-000000000003',confirmedNewDataSource:true});return {ok:true,shadowVerified:true};}
 });
 assert.equal((await h(photoReq())).status,200);assert.deepEqual([calls,dbClosed,storageClosed],[1,1,1]);
});
test('invalid JWT for photo route never touches database or storage',async()=>{
 let touches=0;
 const h=createNeonFunctionsHandler({env:photoEnv,Pool:class{constructor(){touches++;}},makeAuth:()=>({verify:async()=>{throw Error('bad signature');}}),preflight:async()=>{touches++;return {ok:true};},makeObjectStorage:()=>{touches++;}});
 assert.equal((await h(photoReq())).status,401);assert.equal(touches,0);
});
