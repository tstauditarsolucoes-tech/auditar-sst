import test from 'node:test';
import assert from 'node:assert/strict';
import {createHostedCipaStaff} from './cipa-staff-hosted-v1.mjs';
const origin='https://br-noisy-mode-bess53yc-auditarsst.compute.c-9.us-east-2.aws.neon.tech';
const c='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',m='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',member='cccccccc-cccc-4ccc-8ccc-cccccccccccc',meeting='dddddddd-dddd-4ddd-8ddd-dddddddddddd';
const env={SST_CIPA_STAFF_HOST_QA:'true',SST_NATIVE_ENABLED:'true',SST_ENVIRONMENT:'homologacao',NEON_BRANCH_ID:'br-noisy-mode-bess53yc',SST_CIPA_QA_COMPANY:c,SST_CIPA_QA_MANDATE:m,SST_CIPA_QA_MEETING:meeting,SST_DATABASE_URL:'postgresql://auditar_sst_native_login:qa@ep-divine-butterfly-bea0o7k0.c-9.us-east-2.aws.neon.tech/neondb'};
const path='/api/v1/cipa/staff/companies/'+c+'/';
const req=(tail,method='GET',data,token='qa.qa.qa')=>new Request(origin+path+tail,{method,headers:{authorization:'Bearer '+token,...(data?{'content-type':'application/json'}:{})},...(data?{body:JSON.stringify(data)}:{})});
function setup({settings=env,denied=false,photo=null,review=null,account=null}={}){
 let opened=0,closed=0;const operations=[];
 const h=createHostedCipaStaff({env:settings,Pool:class{constructor(){opened++;}async end(){closed++;}},preflight:async()=>({ok:true}),makeAuth:()=>({verify:async token=>{if(token!=='qa.qa.qa')throw Error();return 'qa-staff';}}),makeDatabase:()=>({transaction:async(s,fn)=>fn(async(sql,args)=>{
  assert.equal(s,'qa-staff');assert.equal(args[0],c);
  if(sql.includes('cipa_staff_overview_v1')){if(denied)throw Object.assign(Error(),{code:'42501'});return {rows:[{result:{ok:true,elections:[],mandateLinks:[]}}]};}
  operations.push({sql,args});return {rows:[{result:photo&&sql.includes('cipa_correction_photos_v1')?photo:review&&sql.includes('cipa_recommendation_v1')?review:account&&sql.includes('cipa_member_account_prepare_v1')?account:{ok:true,items:[]}}]};
 })})});
 return {h,operations,counts:()=>({opened,closed})};
}
test('staff default closed, member paths untouched, wrong scope blocked and bad token never opens DB',async()=>{
 const disabled=setup({settings:{...env,SST_CIPA_STAFF_HOST_QA:'false'}});
 assert.equal((await disabled.h(req('overview'))).status,503);
 const a=setup();
 assert.equal(await a.h(new Request(origin+'/api/v1/cipa/member/dashboard')),null);
 assert.equal((await a.h(req('mandates/'+member+'/meetings'))).status,403);
 assert.equal((await a.h(req('overview','GET',null,'bad.bad.bad'))).status,401);
 assert.equal((await a.h(req('meetings/'+meeting+'/minutes/validate','POST',{confirmed:true}))).status,404);
 assert.equal((await a.h(req('mandates/'+m+'/member-profiles/'+member,'PUT',{baseVersion:0}))).status,503);
 assert.deepEqual(a.counts(),{opened:0,closed:0});
});
test('scope revalidated in same transaction before each staff read',async()=>{
 const a=setup();
 for(const p of ['member-profiles','meetings','work-actions','inspection-schedules']){
  const r=await a.h(req('mandates/'+m+'/'+p));assert.equal(r.status,200);assert.equal(r.headers.get('cache-control'),'private, no-store');
 }
 assert.equal(a.operations.length,4);assert.deepEqual(a.counts(),{opened:4,closed:4});
 const b=setup({denied:true});
 assert.equal((await b.h(req('mandates/'+m+'/member-profiles'))).status,403);
 assert.equal(b.operations.length,0);assert.deepEqual(b.counts(),{opened:1,closed:1});
});
test('independently enabled profile mapping uses original SQL, not account creation',async()=>{
 const a=setup({settings:{...env,SST_CIPA_STAFF_WRITE_QA:'true'}});
 const tail='mandates/'+m+'/member-profiles/'+member;
 const body={baseVersion:0,workerId:'qa-worker',representation:'Empregados',jobTitle:'QA',confirmed:true};
 assert.equal((await a.h(req(tail,'PUT',{...body,confirmed:false}))).status,400);
 assert.equal((await a.h(req(tail,'PUT',body))).status,200);
 assert.equal(a.operations.length,1);assert.match(a.operations[0].sql,/cipa_member_profiles_v1/);assert.equal(a.operations[0].args[1],m);
});

test('staff photo content is scoped and integrity checked',async()=>{
 const bytes=Buffer.from('ffd8ff0000000000000000000000ffd9','hex');
 const {createHash}=await import('node:crypto');
 const photo={ok:true,reportId:member,phase:'before',mime:'image/jpeg',base64:bytes.toString('base64'),sha256:createHash('sha256').update(bytes).digest('hex')};
 const a=setup({settings:{...env,SST_CIPA_QA_OBSERVATION:meeting,SST_CIPA_QA_CORRECTION:member},photo});
 const r=await a.h(req('observations/'+meeting+'/corrections/'+member+'/photos/before/content'));
 assert.equal(r.status,200);assert.equal((await r.json()).sha256,photo.sha256);assert.equal(r.headers.get('cache-control'),'private, no-store');
 assert.equal((await a.h(req('observations/'+member+'/corrections/'+member+'/photos/before/content'))).status,403);
});

test('final photo validation closed by default and binds hashes before review',async()=>{
 const before='a'.repeat(64),after='b'.repeat(64);
 const settings={...env,SST_CIPA_STAFF_WRITE_QA:'true',SST_CIPA_QA_OBSERVATION:meeting,SST_CIPA_QA_CORRECTION:member};
 const body={status:'Validado',feedback:'Conferência QA',expectedReviewId:m,expectedEvidenceId:member,beforeSha256:before,afterSha256:after,confirmed:true};
 const tail='observations/'+meeting+'/recommendation/';
 const photo={ok:true,reportId:member,reviewId:m,photos:[{phase:'before',sha256:before},{phase:'after',sha256:after}]};
 const disabled=setup({settings,photo});assert.equal((await disabled.h(req(tail+'validate','POST',body))).status,503);
 const a=setup({settings:{...settings,SST_CIPA_STAFF_PHOTO_VALIDATE_QA:'true'},photo,review:{ok:true,id:meeting,status:'Validado',reviewId:c}});
 assert.equal((await a.h(req(tail+'review','POST',body))).status,400);
 assert.equal((await a.h(req(tail+'validate','POST',{...body,confirmed:false}))).status,400);
 assert.equal((await a.h(req(tail+'validate','POST',{...body,afterSha256:'c'.repeat(64)}))).status,409);
 assert.equal(a.operations.filter(x=>x.sql.includes('cipa_recommendation_v1')).length,0);
 assert.equal((await a.h(req(tail+'validate','POST',body))).status,200);
 const op=a.operations.find(x=>x.sql.includes('cipa_recommendation_v1'));assert.ok(op);assert.equal(JSON.parse(op.args[3]).expectedEvidenceId,member);
});

test('member access only explicit QA scope and separate activation gate',async()=>{
 const settings={...env,SST_CIPA_STAFF_WRITE_QA:'true',SST_CIPA_QA_ACCOUNT_MEMBER:member,SST_CIPA_QA_ACCOUNT_SUBJECT:meeting};
 const tail='mandates/'+m+'/member-access/'+member+'/activate';
 const body={subject:meeting,workerId:'qa-worker',role:'Titular',representation:'Empregados',jobTitle:'QA',confirmed:true};
 const closed=setup({settings});assert.equal((await closed.h(req(tail,'POST',body))).status,503);
 const a=setup({settings:{...settings,SST_CIPA_ACCOUNT_WRITE_QA:'true'},account:{ok:true,companyId:c,mandateId:m,memberId:member,active:true}});
 assert.equal((await a.h(req(tail,'POST',{...body,subject:c}))).status,400);
 assert.equal((await a.h(req(tail,'POST',{...body,confirmed:false}))).status,400);
 assert.equal((await a.h(req(tail,'POST',body))).status,200);
 assert.equal(a.operations.filter(x=>x.sql.includes('cipa_member_account_prepare_v1')).length,1);
});
