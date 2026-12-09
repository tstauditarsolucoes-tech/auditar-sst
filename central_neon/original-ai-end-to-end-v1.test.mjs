// End-to-end contract for the original GS AI: authenticated HTTP route,
// server privacy policy, committed budget, original prompts and provider
// transport. Synthetic data and mock provider only; no credentials or traffic.
import test from 'node:test';
import assert from 'node:assert/strict';
import {ORIGINAL_AI_MODES,aiOutputSchema_,aiSafetyInstructions_,aiUserPrompt_} from './original-ai-service-v2.mjs';
import {createOriginalAiHost} from './original-ai-host-v2.mjs';
import {createOriginalAiSyntheticPolicy,syntheticAiPayload} from './original-ai-synthetic-policy-v1.mjs';
import {createOriginalAiRouter} from './original-ai-router-v2.mjs';
const company='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa',subject='qa-only',other='bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb';
const env={NEON_BRANCH_ID:'br-noisy-mode-bess53yc',SST_ENVIRONMENT:'homologacao',SST_AI_SYNTHETIC_QA:'true',SST_SYNC_QA_COMPANY:company,SST_AI_QA_SUBJECT:subject,SST_ORIGINAL_AI_QA:'true',SST_AI_DAILY_GLOBAL_BUDGET:'80',SST_AI_DAILY_USER_BUDGET:'64',GEMINI_API_KEY:'qa-not-a-real-key',AUDITAR_AI_MODEL:'gemini-3.5-flash-lite',AUDITAR_AI_FAST_MODEL:'gemini-3.5-flash'};
function sample(s){if(s.enum)return s.enum[0];if(s.type==='object')return Object.fromEntries((s.required??[]).map(k=>[k,sample(s.properties[k])]));if(s.type==='array')return [];if(['integer','number'].includes(s.type))return s.minimum??0;if(s.type==='boolean')return false;return 'QA synthetic';}
function setup({budget=true,role='tecnico',mode='dds_generate'}={}){
 const events=[];let remaining=64;
 const transaction=async(s,fn)=>{
  assert.equal(s,subject);let reserved=false;
  const result=await fn(async(sql,args)=>{
   if(sql==='SET TRANSACTION READ ONLY')return {rows:[]};
   if(sql.includes('device_session'))return {rows:[{result:{ok:true,account:s,role,companies:[{id:company,role:'technician'}]}}]};
   assert.match(sql,/original_ai_reserve_v1/);assert.deepEqual(args,[company,4,80,64]);
   if(!budget||remaining<4)return {rows:[{allowed:false}]};
   remaining-=4;reserved=true;return {rows:[{allowed:true}]};
  });
  if(reserved)events.push('budget committed');
  return result;
 };
 const policy=createOriginalAiSyntheticPolicy(env);
 const payload=syntheticAiPayload(company,mode);
 const host=createOriginalAiHost({env,transaction,...policy,fetcher:async(url,opts)=>{
  assert.equal(events.at(-1),'budget committed');events.push('provider');
  const schema=aiOutputSchema_(mode),b=JSON.parse(opts.body);
  assert.equal(b.contents[0].parts[0].text,aiSafetyInstructions_()+'\n\n'+aiUserPrompt_(mode,payload));
  assert.deepEqual(b.generationConfig.responseFormat.text.schema,schema);
  assert.equal(b.contents[0].parts.length,mode.endsWith('_photo')||mode.startsWith('pgr_')||payload.document?2:1);
  if(mode.startsWith('pgr_'))assert.equal(Buffer.from(b.contents[0].parts[1].inlineData.data,'base64').subarray(0,5).toString(),'%PDF-');
  assert.equal(opts.redirect,'error');
  return Response.json({candidates:[{content:{parts:[{text:JSON.stringify(sample(schema))}]}}]});
 }});
 const router=createOriginalAiRouter({enabled:true,verify:async token=>{if(token!=='qa.qa.qa')throw Error('bad token');return subject;},transaction,...host});
 const req=(p=payload,c=company,token='qa.qa.qa')=>new Request(host.origin+'/api/v1/companies/'+c+'/ai/assistant',{method:'POST',headers:{'Content-Type':'application/json',Authorization:'Bearer '+token},body:JSON.stringify(p)});
 return {router,req,payload,events};
}
for(const mode of ORIGINAL_AI_MODES)test('complete original AI path: '+mode,async()=>{
 const x=setup({mode});const response=await x.router(x.req());
 assert.equal(response.status,200);
 const result=await response.json();assert.equal(result.ok,true,JSON.stringify(result));
 assert.equal(typeof result.result,'object');
 assert.deepEqual(x.events,['budget committed','provider']);
 assert.match(response.headers.get('Cache-Control'),/no-store/);
});
test('cross-company, unreviewed data, revoked role and exhausted budget never call provider',async()=>{
 const x=setup();
 for(const [req,status] of [[x.req(x.payload,other),403],[x.req({...x.payload,notes:'unreviewed'}),403],[x.req(x.payload,company,'invalid.bad.token'),401]]){
  assert.equal((await x.router(req)).status,status);
 }
 assert.deepEqual(x.events,[]);
 const c=setup({role:'cliente'});assert.equal((await c.router(c.req())).status,403);assert.deepEqual(c.events,[]);
 const b=setup({budget:false});assert.equal((await b.router(b.req())).status,429);assert.deepEqual(b.events,[]);
});
