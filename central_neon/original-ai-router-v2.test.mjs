import test from 'node:test';
import assert from 'node:assert/strict';
import {createOriginalAiRouter} from './original-ai-router-v2.mjs';
const origin='https://central.example',company='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa',other='bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb',path='/api/v1/companies/'+company+'/ai/assistant';
function setup(overrides={}){
 let calls=[];
 const profile={ok:true,account:'qa',role:'tecnico',companies:[{id:company,role:'technician'}]};
 const router=createOriginalAiRouter({enabled:true,origin,verify:async t=>{if(t!=='qa.qa.qa')throw Error();return 'qa';},transaction:async(s,fn)=>{assert.equal(s,'qa');return fn(async(sql)=>{calls.push(sql);return {rows:[{result:profile}]};});},approvePayload:async()=>{calls.push('privacy');return true;},allowRequest:async()=>{calls.push('budget');return true;},runOriginal:async({subject,company:c,payload})=>{assert.equal(subject,'qa');assert.equal(c,company);calls.push('original');return {ok:true,result:{mode:payload.mode},model:'qa'};},...overrides});
 const req=(payload={companyId:company,mode:'checklist_photo'},opts={})=>new Request(origin+path,{method:'POST',headers:{'Content-Type':'application/json','Authorization':'Bearer qa.qa.qa'},body:JSON.stringify(payload),...opts});
 return {router,req,calls,profile};
}
test('all original modes reach the same service after authorization, privacy and budget',async()=>{
 const x=setup();
 for(const mode of ['checklist_photo','safety_observation_photo','report_conclusion','report_review_chat','report_template_import','company_priorities','training_management','training_document_import','employee_pdf_import','medical_pdf_import','pgr_extract','pgr_question','checklist_builder','dds_suggestions','dds_generate','prevention_suggestions']){
  const res=await x.router(x.req({companyId:company,mode}));assert.equal(res.status,200);assert.equal((await res.json()).result.mode,mode);
  assert.deepEqual(x.calls.slice(-3),['privacy','budget','original']);
 }
});
test('disabled, missing policies and wrong origin fail closed',async()=>{
 for(const opts of [{enabled:false},{approvePayload:null},{allowRequest:null},{runOriginal:null}]){
  const x=setup(opts);assert.equal((await x.router(x.req())).status,503);assert.equal(x.calls.length,0);
 }
 const x=setup();assert.equal((await x.router(x.req(undefined,{headers:{origin:'https://evil.example'}}))).status,403);assert.equal(x.calls.length,0);
});
test('invalid token, revoked company, client and untrusted payload never reach AI',async()=>{
 const x=setup();assert.equal((await x.router(x.req(undefined,{headers:{Authorization:'Bearer invalid.bad.jwt'}}))).status,401);
 assert.equal((await x.router(x.req({companyId:other,mode:'checklist_photo'}))).status,400);
 assert.equal((await x.router(x.req({companyId:company,mode:'unknown'}))).status,400);
 assert.equal((await x.router(x.req({companyId:company,mode:'dds_generate',context:{authToken:'secret'}}))).status,400);
 x.profile.companies=[];assert.equal((await x.router(x.req())).status,403);
 x.profile.companies=[{id:company,role:'technician'}];x.profile.role='cliente';assert.equal((await x.router(x.req())).status,403);
 assert.ok(!x.calls.includes('original'));
});
test('privacy refusal and rate limit block provider, response has no cache',async()=>{
 for(const [opts,status] of [[{approvePayload:async()=>false},403],[{allowRequest:async()=>false},429]]){
  const x=setup(opts);const r=await x.router(x.req());assert.equal(r.status,status);assert.ok(!x.calls.includes('original'));assert.match(r.headers.get('Cache-Control'),/no-store/);
 }
});
test('request size, malformed JSON, provider exceptions and unrelated paths',async()=>{
 const x=setup({maxBody:100});assert.equal((await x.router(x.req({companyId:company,mode:'dds_generate',context:'x'.repeat(300)}))).status,400);
 assert.equal(await x.router(new Request(origin+'/api/health')),null);
 const y=setup({runOriginal:async()=>{throw Error('private provider error');}});
 const r=await y.router(y.req());assert.equal(r.status,503);assert.ok(!(await r.text()).includes('private provider error'));
});
