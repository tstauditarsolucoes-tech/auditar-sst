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

const internalPath='/api/v1/companies/00000000-0000-4000-8000-000000000001/inspections/qa-inspection/media/photo/00000000-0000-4000-8000-000000000002/storage-check';
const correctionPath='/api/v1/companies/00000000-0000-4000-8000-000000000001/findings/00000000-0000-4000-8000-000000000002/correction-evidence/00000000-0000-4000-8000-000000000003/after/storage-check';
const mediaEnv={...objectEnv,SST_EXTERNAL_REPORT_OBJECTS:'false',SST_INTERNAL_MEDIA_OBJECTS:'true',SST_CORRECTION_MEDIA_OBJECTS:'true'};
const mediaReq=(path,body='{"confirmedNewDataSource":true}',token='a.b.c')=>new Request(origin+path,{method:'POST',headers:{Authorization:'Bearer '+token,'Content-Type':'application/json'},body});
test('media routes independently gated, signatures excluded, exact path and confirmation required',async()=>{
 let touched=0;
 const opts={Pool:class{constructor(){touched++;}},makeAuth,preflight:async()=>{touched++;return {ok:true};}};
 const h=createNeonFunctionsHandler({...opts,env:{...mediaEnv,SST_INTERNAL_MEDIA_OBJECTS:'false'}});
 assert.equal((await h(mediaReq(internalPath))).status,503);
 const h2=createNeonFunctionsHandler({...opts,env:{...mediaEnv,SST_CORRECTION_MEDIA_OBJECTS:'false'}});
 assert.equal((await h2(mediaReq(correctionPath))).status,503);
 assert.equal((await h2(mediaReq(internalPath.replace('/photo/','/signature/')))).status,404);
 assert.equal((await h2(mediaReq(internalPath+'?extra=1'))).status,404);
 assert.equal((await h2(mediaReq(internalPath,'{"confirmedNewDataSource":false}'))).status,400);
 assert.equal(touched,0);
});
test('internal and before/after routes pass only validated identifiers and close resources',async()=>{
 let dbClosed=0,storageClosed=0;const args=[];
 const h=createNeonFunctionsHandler({env:mediaEnv,Pool:class{async end(){dbClosed++;}},makeAuth,preflight:async()=>({ok:true}),makeDatabase:()=>({transaction:async()=>{}}),makeObjectStorage:()=>({close(){storageClosed++;}}),
 makeInternalBridge:({enabled})=>async scope=>{assert.equal(enabled,true);args.push(scope);return {ok:true,shadowVerified:true};}});
 for(const path of [internalPath,internalPath.replace('/photo/','/pdf/'),correctionPath,correctionPath.replace('/after/','/before/')])assert.equal((await h(mediaReq(path))).status,200);
 assert.deepEqual(args.map(a=>a.kind),['photo','pdf','after','before']);
 assert.equal(args[0].recordId,'qa-inspection');assert.equal(args[0].assetId,'00000000-0000-4000-8000-000000000002');
 assert.equal(args[2].findingId,'00000000-0000-4000-8000-000000000002');assert.equal(args[2].correctionId,'00000000-0000-4000-8000-000000000003');
 assert.ok(args.every(a=>a.company==='00000000-0000-4000-8000-000000000001'&&a.subject==='synthetic-subject'&&a.confirmedNewDataSource===true));
 assert.deepEqual([dbClosed,storageClosed],[4,4]);
});
test('invalid JWT prevents internal and correction storage access',async()=>{
 let touched=0;
 const h=createNeonFunctionsHandler({env:mediaEnv,Pool:class{constructor(){touched++;}},makeAuth:()=>({verify:async()=>{throw Error('bad signature');}}),preflight:async()=>{touched++;return {ok:true};},makeObjectStorage:()=>{touched++;}});
 for(const path of [internalPath,correctionPath])assert.equal((await h(mediaReq(path))).status,401);
 assert.equal(touched,0);
});

test('legacy reads require independent flag and verified JWT before DB',async()=>{
 let touched=0;
 const r=()=>new Request(origin+'/api/legacy',{method:'POST',headers:{Origin:origin,Authorization:'Bearer a.b.c','Content-Type':'application/json'},body:'{"method":"clientPortalData","args":[]}'});
 const options={Pool:class{constructor(){touched++;}},makeAuth:()=>({verify:async()=>{throw Error('invalid');}}),preflight:async()=>{touched++;return {ok:true};}};
 assert.equal((await createNeonFunctionsHandler({...options,env})(r())).status,503);
 assert.equal((await createNeonFunctionsHandler({...options,env:{...env,SST_LEGACY_READ_QA:'true'}})(r())).status,401);
 assert.equal(touched,0);
});

test('original technical library hosted read is authenticated, independently gated and never writes',async()=>{
 const path='/api/v1/knowledge/models?cursor=0&limit=20';
 let calls=[],closed=0;
 const settings={env:{...env,SST_KNOWLEDGE_READ_QA:'true'},makeAuth,preflight:async()=>({ok:true}),
 Pool:class{async end(){closed++;}},makeDatabase:()=>({transaction:async(s,fn)=>{assert.equal(s,'synthetic-subject');return fn(async(sql,args)=>{
 calls.push(sql);
 if(sql==='SET TRANSACTION READ ONLY')return {rows:[]};
 if(sql.includes('panel_session_v1'))return {rows:[{result:{ok:true,role:'tecnico'}}]};
 assert.match(sql,/knowledge_sync/);assert.deepEqual(JSON.parse(args[0]),{cursor:0,limit:20,changes:[]});
 return {rows:[{result:{ok:true,items:[],accepted:[],conflicts:[],nextCursor:null}}]};
 });}})};
 const h=createNeonFunctionsHandler(settings);
 assert.equal((await createNeonFunctionsHandler({...settings,env})(req(path))).status,503);
 assert.equal((await h(req(path,'invalid'))).status,401);
 assert.equal((await h(req(path+'&cursor=1'))).status,400);
 assert.equal((await h(req(path+'&extra=1'))).status,400);
 assert.equal((await h(new Request(origin+path,{method:'POST',headers:{Authorization:'Bearer a.b.c'}}))).status,405);
 assert.equal(calls.length,0);
 const r=await h(req(path));assert.equal(r.status,200);assert.deepEqual((await r.json()).data.items,[]);
 assert.deepEqual(calls,['SET TRANSACTION READ ONLY','SELECT auditar_sst.panel_session_v1() AS result','SELECT auditar_sst.knowledge_sync($1::jsonb) AS result']);assert.equal(closed,1);
});

test('hosted sync remains off without independent QA company configuration',async()=>{
 const c='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa',other='bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb';
 const path='/api/v1/companies/'+c+'/sync/pull?epoch=sst-qa-test-20261208&sinceVersion=0';
 let touched=0,closed=0;
 const opts={makeAuth,Pool:class{constructor(){touched++;}async end(){closed++;}},preflight:async()=>({ok:true}),makeRuntime:()=>async()=>Response.json({ok:true})};
 assert.equal((await createNeonFunctionsHandler({...opts,env})(req(path))).status,503);
 const h=createNeonFunctionsHandler({...opts,env:{...env,SST_SYNC_HOST_QA:'true',SST_SYNC_QA_COMPANY:c}});
 assert.equal((await h(req(path.replace(c,other)))).status,503);
 assert.equal((await h(req(path+'&epoch=duplicate'))).status,400);
 assert.equal((await h(req(path+'&other=1'))).status,400);
 assert.equal((await h(req(path,'invalid'))).status,401);
 assert.equal(touched,0);
 assert.equal((await h(req(path))).status,200);
 assert.equal(touched,1);assert.equal(closed,1);
});

test('hosted Ronda photo route requires independent scope, flag, epoch and token before opening DB',async()=>{
 const c='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa',r='ronda-cccccccc-cccc-4ccc-8ccc-cccccccccccc',a='bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb',e='sst-qa-test-20261208';
 const path='/api/v1/companies/'+c+'/media/photo/'+r+'/'+a+'?epoch='+e;
 let touched=0,closed=0,dbCalls=0;
 const opts={makeAuth,Pool:class{constructor(){touched++;}async end(){closed++;}},preflight:async()=>({ok:true}),makeDatabase:()=>({transaction:async(subject,fn)=>fn(async(sql,args)=>{
  dbCalls++;assert.equal(subject,'synthetic-subject');assert.ok(sql.includes('ronda_photo_get_v1'));assert.deepEqual(args,[c,r,a]);
  throw Object.assign(Error('revoked'),{code:'42501'});
 })})};
 const disabled=createNeonFunctionsHandler({...opts,env});
 assert.equal((await disabled(req(path))).status,503);
 const h=createNeonFunctionsHandler({...opts,env:{...env,SST_RONDA_PHOTO_QA:'true',SST_SYNC_QA_COMPANY:c,SST_SYNC_EPOCH:e}});
 assert.equal((await h(req(path.replace(c,a)))).status,503);
 assert.equal((await h(req(path+'&epoch='+e))).status,400);
 assert.equal((await h(req(path+'&extra=1'))).status,400);
 assert.equal((await h(req(path,'invalid'))).status,401);
 assert.equal(touched,0);
 assert.equal((await h(req(path))).status,403);
 assert.deepEqual([touched,closed,dbCalls],[1,1,1]);
});

test('hosted email history has separate opt-in, no provider, and scoped read',async()=>{
 const c='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',path='/api/v1/companies/'+c+'/reports/email/history';
 let queried=0,closed=0;
 const opts={makeAuth,Pool:class{async end(){closed++;}},preflight:async()=>({ok:true}),makeDatabase:()=>({transaction:async(subject,fn)=>fn(async(sql,args)=>{
  if(sql.includes('device_session'))return {rows:[{result:{ok:true,account:subject,role:'tecnico',companies:[{id:c,role:'technician'}]}}]};
  assert.match(sql,/original_report_email_history_v1/);assert.deepEqual(args,[c]);queried++;
  return {rows:[{result:{ok:true,companyId:c,items:[]}}]};
 })})};
 assert.equal((await createNeonFunctionsHandler({...opts,env})(req(path))).status,503);
 const h=createNeonFunctionsHandler({...opts,env:{...env,SST_ORIGINAL_REPORT_EMAIL_HISTORY_QA:'true'}});
 assert.equal((await h(req(path,'invalid'))).status,401);
 assert.equal((await h(req(path+'?extra=1'))).status,404);
 assert.equal((await h(req(path))).status,200);
 assert.deepEqual([queried,closed],[1,1]);
});
