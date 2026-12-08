import test from 'node:test';
import assert from 'node:assert/strict';
import {ORIGINAL_AI_MODES,aiOutputSchema_} from './original-ai-service-v2.mjs';
import {createOriginalAiSyntheticPolicy,syntheticAiPayload} from './original-ai-synthetic-policy-v1.mjs';
import {createOriginalAiHost} from './original-ai-host-v2.mjs';
const company='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa',subject='qa-only';
const env={NEON_BRANCH_ID:'br-noisy-mode-bess53yc',SST_ENVIRONMENT:'homologacao',SST_AI_SYNTHETIC_QA:'true',SST_SYNC_QA_COMPANY:company,SST_AI_QA_SUBJECT:subject,SST_ORIGINAL_AI_QA:'true',SST_AI_DAILY_GLOBAL_BUDGET:'80',SST_AI_DAILY_USER_BUDGET:'64',GEMINI_API_KEY:'synthetic',AUDITAR_AI_MODEL:'gemini-3.5-flash-lite',AUDITAR_AI_FAST_MODEL:'gemini-3.5-flash'};
test('policy disabled unless explicit environment and scope configured',()=>{
 for(const bad of [{},{...env,SST_AI_SYNTHETIC_QA:'false'},{...env,SST_AI_QA_SUBJECT:''},{...env,NEON_BRANCH_ID:'other'}])assert.equal(createOriginalAiSyntheticPolicy(bad),null);
});
function sample(s){if(s.enum)return s.enum[0];if(s.type==='object')return Object.fromEntries((s.required??[]).map(k=>[k,sample(s.properties[k])]));if(s.type==='array')return [];if(['integer','number'].includes(s.type))return s.minimum??0;if(s.type==='boolean')return false;return 'QA synthetic';}
for(const mode of ORIGINAL_AI_MODES)test('hosted synthetic '+mode,async()=>{
 const policy=createOriginalAiSyntheticPolicy(env),payload=syntheticAiPayload(company,mode);
 const scope={subject,company,mode,payload};
 assert.equal(await policy.approvePayload(scope),true);
 assert.equal(await policy.approvePayload({...scope,subject:'other'}),false);
 assert.equal(await policy.approvePayload({...scope,payload:{...payload,notes:'unreviewed data'}}),false);
 let calls=0;
 const host=createOriginalAiHost({env,...policy,transaction:async()=>{},fetcher:async(url,opts)=>{
  calls++;const body=JSON.parse(opts.body);
  if(mode.startsWith('pgr_'))assert.equal(Buffer.from(body.contents[0].parts[1].inlineData.data,'base64').subarray(0,5).toString(),'%PDF-');
  return Response.json({candidates:[{content:{parts:[{text:JSON.stringify(sample(aiOutputSchema_(mode)))}]}}]});
 }});
 assert.equal(await host.approvePayload(scope),true);
 assert.equal((await host.runOriginal(scope)).ok,true);assert.equal(calls,1);
});
test('PGR resolver cannot resolve arbitrary real document IDs',async()=>{
 const p=createOriginalAiSyntheticPolicy(env);
 await assert.rejects(p.resolvePgr({subject,company,fileId:'real-document'}));
 await assert.rejects(p.resolvePgr({subject:'other',company,fileId:'qa-synthetic-pgr-v1'}));
});
