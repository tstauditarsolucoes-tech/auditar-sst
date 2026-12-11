import test from 'node:test';
import assert from 'node:assert/strict';
import {ORIGINAL_AI_MODES, aiOutputSchema_} from './original-ai-service-v2.mjs';
import {createOriginalAiRouter} from './original-ai-router-v2.mjs';
import {createOriginalAiHost} from './original-ai-host-v2.mjs';
import {createOriginalAiSyntheticPolicy, syntheticAiPayload} from './original-ai-synthetic-policy-v1.mjs';

const origin='https://br-noisy-mode-bess53yc-auditarsst.compute.c-9.us-east-2.aws.neon.tech';
const company='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa', other='bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb', subject='qa-ai-only';
const env={NEON_BRANCH_ID:'br-noisy-mode-bess53yc',SST_ENVIRONMENT:'homologacao',SST_ORIGINAL_AI_QA:'true',SST_AI_SYNTHETIC_QA:'true',SST_SYNC_QA_COMPANY:company,SST_AI_QA_SUBJECT:subject,SST_AI_DAILY_GLOBAL_BUDGET:'128',SST_AI_DAILY_USER_BUDGET:'64',GEMINI_API_KEY:'fake-qa-only',AUDITAR_AI_MODEL:'gemini-3.5-flash-lite',AUDITAR_AI_FAST_MODEL:'gemini-3.5-flash'};
const expectedModes=['checklist_photo','safety_observation_photo','report_conclusion','report_review_chat','report_template_import','company_priorities','training_management','training_document_import','employee_pdf_import','medical_pdf_import','pgr_extract','pgr_question','checklist_builder','dds_suggestions','dds_generate','prevention_suggestions'];
function sample(s){if(s.enum)return s.enum[0];if(s.type==='object')return Object.fromEntries((s.required??[]).map(k=>[k,sample(s.properties[k])]));if(s.type==='array')return [];if(['integer','number'].includes(s.type))return s.minimum??0;if(s.type==='boolean')return false;return 'QA synthetic';}
function setup(role='tecnico'){
 const state={role,companies:[{id:company,role:role==='admin'?'auditar_admin':'technician'}],allowed:true,attempts:0,provider:0,mode:null,events:[]};
 const policy=createOriginalAiSyntheticPolicy(env);
 const transaction=async(s,fn)=>{
  assert.equal(s,subject);
  return fn(async(sql,args)=>{
   if(sql.includes('SET TRANSACTION READ ONLY'))return {rows:[]};
   if(sql.includes('device_session')){state.events.push('membership');return {rows:[{result:{ok:true,account:subject,role:state.role,companies:state.companies}}]};}
   if(sql.includes('original_ai_reserve_v1')){assert.deepEqual(args,[company,4,128,64]);state.events.push('budget');state.attempts+=4;return {rows:[{allowed:state.allowed}]};}
   throw Error('unexpected database query');
  });
 };
 const host=createOriginalAiHost({env,transaction,resolvePgr:policy.resolvePgr,approvePayload:async q=>{state.events.push('privacy');return policy.approvePayload(q);},fetcher:async(url,opts)=>{
  state.events.push('provider');state.provider++;
  assert.match(url,/^https:\/\/generativelanguage\.googleapis\.com\/v1beta\/models\/gemini-/);
  assert.equal(opts.headers['x-goog-api-key'],'fake-qa-only');assert.equal(opts.redirect,'error');
  const body=JSON.parse(opts.body),parts=body.contents[0].parts;
  if(state.mode.startsWith('pgr_'))assert.equal(Buffer.from(parts[1].inlineData.data,'base64').subarray(0,5).toString(),'%PDF-');
  return Response.json({candidates:[{content:{parts:[{text:JSON.stringify(sample(aiOutputSchema_(state.mode)))}]}}]});
 }});
 assert.ok(host);
 const router=createOriginalAiRouter({enabled:true,verify:async t=>{if(t!=='qa.qa.qa')throw Error('invalid');return subject;},transaction,...host});
 const req=(payload,token='qa.qa.qa')=>new Request(origin+'/api/v1/companies/'+company+'/ai/assistant',{method:'POST',headers:{'Content-Type':'application/json',Authorization:'Bearer '+token},body:JSON.stringify(payload)});
 return {state,router,req};
}
test('inventory preserves all 16 original modes',()=>assert.deepEqual([...ORIGINAL_AI_MODES].sort(),[...expectedModes].sort()));
for(const role of ['admin','tecnico'])test('complete synthetic route to original provider contract: '+role,async()=>{
 const {state,router,req}=setup(role);
 for(const mode of expectedModes){state.mode=mode;const r=await router(req(syntheticAiPayload(company,mode)));const d=await r.json();assert.equal(r.status,200,JSON.stringify(d));assert.equal(d.ok,true,JSON.stringify(d));assert.deepEqual(state.events.slice(-4),['membership','privacy','budget','provider']);assert.match(r.headers.get('Cache-Control'),/no-store/);}
 assert.equal(state.provider,16);assert.equal(state.attempts,64);
});
test('untrusted data and unauthorized accounts never reach provider; budget denial blocks it',async()=>{
 const {state,router,req}=setup();state.mode='dds_generate';const payload=syntheticAiPayload(company,state.mode);
 assert.equal((await router(req({...payload,notes:'unreviewed'}))).status,403);
 assert.equal((await router(req({...payload,companyId:other}))).status,400);
 assert.equal((await router(req(payload,'bad.bad.bad'))).status,401);
 state.companies=[];assert.equal((await router(req(payload))).status,403);
 state.companies=[{id:company,role:'technician'}];state.role='cliente';assert.equal((await router(req(payload))).status,403);
 assert.equal(state.attempts,0);state.role='tecnico';state.allowed=false;
 assert.equal((await router(req(payload))).status,429);assert.equal(state.provider,0);
});
