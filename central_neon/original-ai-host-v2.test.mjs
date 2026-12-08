import test from 'node:test';
import assert from 'node:assert/strict';
import {createOriginalAiHost} from './original-ai-host-v2.mjs';
const env={NEON_BRANCH_ID:'br-noisy-mode-bess53yc',SST_ENVIRONMENT:'homologacao',SST_ORIGINAL_AI_QA:'true',SST_AI_DAILY_GLOBAL_BUDGET:'40',SST_AI_DAILY_USER_BUDGET:'8',GEMINI_API_KEY:'qa-fake',AUDITAR_AI_MODEL:'gemini-3.5-flash-lite',AUDITAR_AI_FAST_MODEL:'gemini-3.5-flash'};
test('host is closed until the environment, policies, and budget are configured',()=>{
 const args={env,transaction:async()=>{},approvePayload:async()=>true,resolvePgr:async()=>{}};
 assert.ok(createOriginalAiHost(args));
 for(const e of [{SST_ORIGINAL_AI_QA:'false'},{NEON_BRANCH_ID:'other'},{SST_AI_DAILY_GLOBAL_BUDGET:'0'},{SST_AI_DAILY_USER_BUDGET:'41'},{GEMINI_API_KEY:''},{AUDITAR_AI_MODEL:'not-gemini'}])
  assert.equal(createOriginalAiHost({...args,env:{...env,...e}}),null);
 assert.equal(createOriginalAiHost({...args,approvePayload:null}),null);
 assert.equal(createOriginalAiHost({...args,resolvePgr:null}),null);
});
test('host uses existing module, four reserved attempts, and exact company scope',async()=>{
 const company='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa',subject='qa';
 let reserved=0,requests=0;
 const host=createOriginalAiHost({env,transaction:async(s,fn)=>{assert.equal(s,subject);return fn(async(sql,args)=>{assert.match(sql,/original_ai_reserve_v1/);assert.deepEqual(args,[company,4,40,8]);reserved++;return {rows:[{allowed:true}]};});},approvePayload:async p=>p.company===company,resolvePgr:async()=>{throw Error('not used')},fetcher:async(url,opts)=>{requests++;assert.match(url,/generativelanguage\.googleapis\.com/);assert.equal(opts.headers['x-goog-api-key'],'qa-fake');return Response.json({candidates:[{content:{parts:[{text:JSON.stringify({generalNotes:'QA',conclusion:'QA',criticalSummary:'QA',limitations:[]})}]}}]});}});
 assert.equal(await host.approvePayload({company,mode:'report_conclusion'}),true);
 assert.equal(await host.approvePayload({company,mode:'unknown'}),false);
 assert.equal(await host.allowRequest({company,subject}),true);
 const r=await host.runOriginal({subject,company,payload:{companyId:company,mode:'report_conclusion'}});assert.equal(r.ok,true);assert.equal(reserved,1);assert.equal(requests,1);
 const denied=await host.runOriginal({subject,company,payload:{companyId:'other',mode:'report_conclusion'}});assert.equal(denied.code,'AI_FORBIDDEN');assert.equal(requests,1);
});
