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
