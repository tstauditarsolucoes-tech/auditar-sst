import test from 'node:test';
import assert from 'node:assert/strict';
import {createCloudflareAdapter} from './cloudflare-worker-adapter.mjs';
const env={SST_CLOUDFLARE_ENABLED:'true',SST_NATIVE_ENABLED:'true',SST_ENVIRONMENT:'homologacao',SST_HYPERDRIVE_CACHE_DISABLED_CONFIRMED:'true',SST_AUTH_ORIGIN:'https://qa.example',SST_DB:{connectionString:'synthetic'}};
const req=(path,method='GET',extra={})=>new Request('https://qa.example'+path,{method,headers:{'CF-Connecting-IP':'192.0.2.10',...extra}});
test('pilot closed by default and never serves unapproved routes',async()=>{
 const handle=createCloudflareAdapter({Pool:class{constructor(){throw Error('unexpected connection');}}});
 assert.equal((await handle(req('/api/v1/device/session'),{})).status,503);
 assert.equal((await handle(req('/api/v1/device/session'),{...env,SST_HYPERDRIVE_CACHE_DISABLED_CONFIRMED:'false'})).status,503);
 assert.equal((await handle(req('/api/v1/sync/push','POST'),env)).status,404);
 assert.equal((await handle(req('/'),env)).status,404);
 assert.equal((await handle(req('/api/v1/device/session','GET',{origin:'https://other.example'}),env)).status,403);
});
test('reuses API with scoped connection and releases per-request pool',async()=>{
 let closed=0,released=0;
 class Pool{async connect(){return {query:async()=>({rows:[{expected_login:true,expected_db:true,restricted:true}]}),release(){released++;}}}async end(){closed++;}}
 const handle=createCloudflareAdapter({Pool,makeRuntime:({env,trustedClientIp,extractPdf})=>async r=>{
  assert.equal(env.SST_MANAGEMENT_DRAFT,'false');assert.equal(extractPdf,null);assert.equal(trustedClientIp(r),'192.0.2.10');
  return Response.json({ok:true});
 }});
 assert.equal((await handle(req('/api/v1/device/session'),env)).status,200);
 assert.equal(closed,1);assert.equal(released,1);
});
test('denies privileged or unexpected DB role',async()=>{
 let closed=false;
 class Pool{async connect(){return {query:async()=>({rows:[{expected_login:false,expected_db:true,restricted:false}]}),release(){}}}async end(){closed=true;}}
 const handle=createCloudflareAdapter({Pool,makeRuntime:()=>{throw Error('must not start');}});
 assert.equal((await handle(req('/api/v1/device/session'),env)).status,503);
 assert.equal(closed,true);
});

const co='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',asset='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb';
const mediaPath='/api/v1/companies/'+co+'/media/photo/inspection-1/'+asset+'?epoch=qa-epoch-1234567890';
const externalPath='/api/v1/companies/'+co+'/external-reports/'+asset+'/file';
const r2env={...env,SST_R2_MEDIA_HTTP_QA:'true',SST_R2_SHADOW_ENABLED:'true',SST_R2_PROVIDER_RECEIPTS_QA:'true',SST_R2_EXTERNAL_QA:'true',SST_R2_QA_COMPANY_ID:co,SST_R2_QA_NEON_BRANCH_ID:'br-qa-test',SST_R2_QA_NEON_PROJECT_ID:'project-qa',SST_R2_QA_NEON_ENDPOINT_ID:'ep-qa-test',SST_MEDIA:{get(){},put(){}}};
const good={expected_branch:true,expected_project:true,expected_endpoint:true,provider_settings:true,api_member:true,receipt_execute:true};
test('media preflight rejects absent R2 binding and branch identity before database access',async()=>{
 const handle=createCloudflareAdapter({Pool:class{constructor(){throw Error('unexpected DB');}}});
 for(const override of [{SST_MEDIA:null},{SST_R2_QA_NEON_BRANCH_ID:''},{SST_R2_QA_NEON_ENDPOINT_ID:''},{SST_R2_QA_NEON_PROJECT_ID:''}]){
  const res=await handle(req(mediaPath),{...r2env,...override});
  assert.equal(res.status,503);assert.equal((await res.json()).error,'media_preflight_failed');
 }
});
test('media requires actual Neon branch, project, endpoint, protected settings and receipt grant',async()=>{
 for(const path of [mediaPath,externalPath])for(const key of Object.keys(good)){
  let releases=0,closed=0,called=0;
  class Pool{async connect(){return {async query(sql,args){if(!args)return {rows:[{expected_login:true,expected_db:true,restricted:true}]};assert.deepEqual(args,['br-qa-test','project-qa','ep-qa-test']);return {rows:[{...good,[key]:false}]};},release(){releases++;}}}async end(){closed++;}}
  const handle=createCloudflareAdapter({Pool,makeRuntime:()=>{called++;return async()=>Response.json({ok:true});}});
  const res=await handle(req(path),r2env);assert.equal(res.status,503);assert.equal((await res.json()).error,'media_preflight_failed');assert.equal(called,0);assert.equal(releases,1);assert.equal(closed,1);
 }
});
test('media preflight passes only on matching verified configuration',async()=>{
 let checked=0,called=0;
 class Pool{async connect(){return {async query(sql,args){if(!args)return {rows:[{expected_login:true,expected_db:true,restricted:true}]};assert.ok(sql.includes("current_setting('neon.branch_id'"));checked++;return {rows:[good]};},release(){}}}async end(){}}
 const handle=createCloudflareAdapter({Pool,makeRuntime:()=>{called++;return async()=>Response.json({ok:true});}});
 for(const path of [mediaPath,externalPath])assert.equal((await handle(req(path),r2env)).status,200);
 assert.equal(checked,2);assert.equal(called,2);
});
