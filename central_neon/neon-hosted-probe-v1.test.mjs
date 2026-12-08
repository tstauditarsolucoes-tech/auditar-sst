import test from 'node:test';
import assert from 'node:assert/strict';
import {createHostedProbe} from './neon-hosted-probe-v1.mjs';
const t=1796746500000;
const env={NEON_BRANCH_ID:'br-noisy-mode-bess53yc',SST_ENVIRONMENT:'homologacao',SST_NATIVE_ENABLED:'false',SST_NEON_FUNCTIONS_ENABLED:'false',SST_QA_PROBE_ENABLED:'true',SST_QA_PROBE_UNTIL_MS:String(t+60000),AWS_ENDPOINT_URL_S3:'https://br-noisy-mode-bess53yc.storage.c-9.us-east-2.aws.neon.tech',AWS_REGION:'us-east-2',AWS_ACCESS_KEY_ID:'fake',AWS_SECRET_ACCESS_KEY:'fake'};
const req=()=>new Request('https://example.test/api/qa/infrastructure');
test('closed by default, expired, wrong branch and operational flags',async()=>{
 for(const override of [{SST_QA_PROBE_ENABLED:'false'},{SST_QA_PROBE_UNTIL_MS:String(t-1)},{SST_QA_PROBE_UNTIL_MS:String(t+600001)},{NEON_BRANCH_ID:'wrong'},{SST_NATIVE_ENABLED:'true'}]){
  const p=createHostedProbe({env:{...env,...override},now:()=>t,preflight:()=>{throw Error('unexpected');}});
  assert.equal((await p(req())).status,404);
 }
});
test('single synthetic object with digest verification and cached result',async()=>{
 let calls=0,stored;
 const p=createHostedProbe({env,now:()=>t,preflight:async()=>({ok:true}),makeStorage:()=>({async put(o){calls++;assert.equal(o.bucket,'auditar-sst-homologacao');assert.equal(o.key,'qa/infrastructure-probe-v1.txt');assert.equal(o.ifNoneMatch,'*');stored=o.body;},async get(){return stored;}})});
 const a=await p(req());assert.equal(a.status,200);assert.deepEqual(a.data,{ok:true,database:true,storage:true,syntheticOnly:true});await p(req());assert.equal(calls,1);
});
test('no storage if database fails; mismatch fails safely',async()=>{
 const p=createHostedProbe({env,now:()=>t,preflight:async()=>({ok:false}),makeStorage:()=>{throw Error('unexpected');}});
 assert.deepEqual((await p(req())).data,{ok:false,database:false,storage:false,syntheticOnly:true});
 const q=createHostedProbe({env,now:()=>t,preflight:async()=>({ok:true}),makeStorage:()=>({async put(){},async get(){return Buffer.from('wrong');}})});
 assert.equal((await q(req())).status,503);
});
