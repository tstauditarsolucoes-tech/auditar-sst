import test from 'node:test';
import assert from 'node:assert/strict';
import {originalAiConfiguration,createFlyOriginalAi,originalAiPath,APP_AI_MODES,ORIGINAL_AI_MAX_BODY} from './original-ai-runtime.mjs';

const origin='https://auditar-sst-qa.fly.dev';
const company='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
const env={FLY_APP_NAME:'auditar-sst-qa',SST_ENVIRONMENT:'homologacao',SST_IDENTITY_SYNC_STAGE:'true',SST_ORIGINAL_AI_QA:'true',
 SST_AI_MODES_QA:'checklist_photo,safety_observation_photo,report_conclusion',SST_AI_DAILY_GLOBAL_BUDGET:'200',SST_AI_DAILY_USER_BUDGET:'50',
 GEMINI_API_KEY:'qa-fake',AUDITAR_AI_MODEL:'gemini-3.5-flash-lite',AUDITAR_AI_FAST_MODEL:'gemini-3.5-flash',AUDITAR_AI_FALLBACK_MODELS:'gemini-2.5-flash'};
const url=origin+'/api/v1/companies/'+company+'/ai/assistant';
const post=(body,{token='qa.qa.qa',headers={}}={})=>new Request(url,{method:'POST',headers:{authorization:'Bearer '+token,'content-type':'application/json',...headers},body:JSON.stringify(body)});
const conclusion={generalNotes:'QA',conclusion:'QA',criticalSummary:'QA',limitations:[]};

function setup({environment=env,allowed=true,profile}={}){
 const calls=[],provider=[];
 const transaction=async(subject,fn)=>fn(async(sql,args)=>{
  calls.push({subject,sql,args});
  if(sql.startsWith('SET TRANSACTION'))return {rows:[]};
  if(sql.includes('device_session'))return {rows:[{result:profile??{ok:true,account:'qa-tech',role:'tecnico',companies:[{id:company,role:'technician'}]}}]};
  if(sql.includes('original_ai_reserve_v1'))return {rows:[{allowed}]};
  throw Error('unexpected sql '+sql);
 });
 const verify=async t=>{if(t!=='qa.qa.qa')throw Error('bad');return 'qa-tech';};
 const fetcher=async(u,opts)=>{provider.push({u,key:opts.headers['x-goog-api-key']});
  return Response.json({candidates:[{content:{parts:[{text:JSON.stringify(conclusion)}]}}]});};
 const config=originalAiConfiguration(environment,'auditar-sst-qa');
 return {h:createFlyOriginalAi({config,verify,transaction,origin,fetcher}),calls,provider};
}

test('the AI path is the existing app route, with its own body limit',()=>{
 assert.equal(originalAiPath('/api/v1/companies/'+company+'/ai/assistant'),true);
 for(const p of ['/api/v1/companies/'+company+'/ai','/api/v1/companies/x/ai/assistant','/api/v1/companies/'+company+'/ai/assistant/'])assert.equal(originalAiPath(p),false,p);
 assert.equal(ORIGINAL_AI_MAX_BODY,18050000);
 assert.deepEqual([...APP_AI_MODES].sort(),['checklist_builder','checklist_photo','company_priorities','dds_generate','dds_suggestions','prevention_suggestions','report_conclusion','report_review_chat','safety_observation_photo']);
});

test('configuration: off without the switch; QA only; app analyses only; budgets bounded',()=>{
 assert.equal(originalAiConfiguration({},'auditar-sst-qa'),null);
 const c=originalAiConfiguration(env,'auditar-sst-qa');
 assert.equal(c.ready,true);
 assert.deepEqual([...c.modes],['checklist_photo','safety_observation_photo','report_conclusion']);
 assert.deepEqual([c.globalCap,c.userCap],[200,50]);
 for(const bad of [{SST_ORIGINAL_AI_QA:'1'},{FLY_APP_NAME:'auditar-sst-prod'},{SST_ENVIRONMENT:'producao'},{SST_IDENTITY_SYNC_STAGE:'false'},
  {SST_AI_MODES_QA:''},{SST_AI_MODES_QA:'report_conclusion,medical_pdf_import'},{SST_AI_MODES_QA:'employee_pdf_import'},{SST_AI_MODES_QA:'pgr_question'},
  {SST_AI_MODES_QA:'report_conclusion,report_conclusion'},{SST_AI_DAILY_GLOBAL_BUDGET:'3'},{SST_AI_DAILY_USER_BUDGET:'300'},{SST_AI_DAILY_USER_BUDGET:'x'}])
  assert.throws(()=>originalAiConfiguration({...env,...bad},'auditar-sst-qa'),/original_ai_not_configured/,JSON.stringify(bad));
 assert.throws(()=>originalAiConfiguration(env,'auditar-sst-prod'),/original_ai_not_configured/);
 // A missing key or model keeps the server up: the route answers that AI is not ready.
 for(const missing of [{GEMINI_API_KEY:''},{GEMINI_API_KEY:undefined},{AUDITAR_AI_MODEL:undefined},{AUDITAR_AI_FAST_MODEL:'not-gemini'}])
  assert.equal(originalAiConfiguration({...env,...missing},'auditar-sst-qa').ready,false,JSON.stringify(missing));
});

test('an authorized analysis reserves the daily budget and calls the provider once, for that company',async()=>{
 const {h,calls,provider}=setup();
 const r=await h(post({companyId:company,mode:'report_conclusion',companyName:'Empresa QA'}));
 assert.equal(r.status,200);
 const body=await r.json();
 assert.equal(body.ok,true);
 const reserve=calls.find(c=>c.sql.includes('original_ai_reserve_v1'));
 assert.deepEqual(reserve.args,[company,4,200,50]);
 assert.equal(reserve.subject,'qa-tech');
 assert.equal(provider.length,1);
 assert.equal(provider[0].key,'qa-fake');
 assert.match(provider[0].u,/generativelanguage\.googleapis\.com/);
});

test('analyses not authorized by the owner are refused before any budget or provider call',async()=>{
 const {h,calls,provider}=setup();
 for(const mode of ['medical_pdf_import','employee_pdf_import','pgr_question','dds_generate']){
  const r=await h(post({companyId:company,mode}));
  assert.equal(r.status,403,mode);
  assert.equal((await r.json()).code,'AI_PRIVACY_REVIEW_REQUIRED',mode);
 }
 assert.equal(calls.some(c=>c.sql.includes('original_ai_reserve_v1')),false);
 assert.equal(provider.length,0);
});

test('without budget, another company or no session the provider is never called',async()=>{
 let s=setup({allowed:false});
 assert.equal((await s.h(post({companyId:company,mode:'report_conclusion'}))).status,429);
 assert.equal(s.provider.length,0);
 s=setup({profile:{ok:true,account:'qa-tech',role:'tecnico',companies:[{id:'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',role:'technician'}]}});
 assert.equal((await s.h(post({companyId:company,mode:'report_conclusion'}))).status,403);
 s=setup();
 assert.equal((await s.h(post({companyId:company,mode:'report_conclusion'},{token:'x'}))).status,401);
 assert.equal((await s.h(post({companyId:company,mode:'report_conclusion'},{headers:{origin:'https://example.com'}}))).status,403);
 assert.equal(s.provider.length,0);
});

test('switch on without a key: the route says AI is not ready and touches nothing',async()=>{
 const {h,calls,provider}=setup({environment:{...env,GEMINI_API_KEY:''}});
 const r=await h(post({companyId:company,mode:'report_conclusion'}));
 assert.equal(r.status,503);
 assert.equal((await r.json()).code,'AI_NOT_CONFIGURED');
 assert.equal(calls.length,0);
 assert.equal(provider.length,0);
});

test('other paths fall through',async()=>{
 const {h}=setup();
 assert.equal(await h(new Request(origin+'/api/v1/sync/pull',{method:'POST'})),null);
});
