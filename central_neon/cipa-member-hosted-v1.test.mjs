import test from 'node:test';
import assert from 'node:assert/strict';
import {createHostedCipaMember} from './cipa-member-hosted-v1.mjs';
const origin='https://br-noisy-mode-bess53yc-auditarsst.compute.c-9.us-east-2.aws.neon.tech';
const ids=['aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','cccccccc-cccc-4ccc-8ccc-cccccccccccc'];
const env={SST_CIPA_MEMBER_HOST_QA:'true',SST_NATIVE_ENABLED:'true',SST_ENVIRONMENT:'homologacao',NEON_BRANCH_ID:'br-noisy-mode-bess53yc',SST_CIPA_QA_COMPANY:ids[0],SST_CIPA_QA_MANDATE:ids[1],SST_CIPA_QA_MEMBER:ids[2],SST_CIPA_QA_EMAIL:'qa@example.com',SST_LOGIN_LIMIT_SECRET:'x'.repeat(32),SST_DATABASE_URL:'postgresql://auditar_sst_native_login:qa@ep-divine-butterfly-bea0o7k0.c-9.us-east-2.aws.neon.tech/neondb'};
const dashboard=(token='qa.qa.qa',base=origin)=>new Request(base+'/api/v1/cipa/member/dashboard',{headers:{authorization:'Bearer '+token}});
const login=(email='qa@example.com')=>new Request(origin+'/api/v1/cipa/member/login',{method:'POST',headers:{'content-type':'application/json'},body:JSON.stringify({email,password:'synthetic'})});
function setup(overrides={}){
 let opened=0,closed=0,logins=0,limits=0,reads=0;
 const profile={profileReady:true,companyId:ids[0],mandateId:ids[1],memberId:ids[2],...overrides.profile};
 const opts={env,Pool:class{constructor(){opened++;}async end(){closed++;}},preflight:async()=>({ok:true}),makeAuth:()=>({verify:async t=>{if(t!=='qa.qa.qa')throw Error();return 'qa-sub';},login:async()=>{logins++;return {token:'qa.qa.qa',subject:'qa-sub'};}}),makeDatabase:()=>({transaction:async(s,fn)=>fn(async(sql,args)=>{
  if(sql.includes('native_login_allow_v1')){assert.equal(s,'');assert.ok(args.every(a=>/^[a-f0-9]{64}$/.test(a)));limits++;return {rows:[{allowed:overrides.allowed!==false}]};}
  assert.equal(s,'qa-sub');assert.match(sql,/cipa_member_portal_reminders_v1/);reads++;
  return {rows:[{result:{ok:true,protocol:'cipa-member-v2',memberOnly:true,profile,meetings:[]}}]};
 })}),...overrides.opts};
 return {h:createHostedCipaMember(opts),counts:()=>({opened,closed,logins,limits,reads})};
}
test('default closed, wrong origin, invalid JWT, no other routes',async()=>{
 const {h,counts}=setup({opts:{env:{...env,SST_CIPA_MEMBER_HOST_QA:'false'}}});
 assert.equal((await h(dashboard())).status,503);
 assert.equal((await h(dashboard('qa.qa.qa','https://other.example'))).status,403);
 assert.equal(await h(new Request(origin+'/api/v1/device/session')),null);
 const active=setup();
 assert.equal((await active.h(dashboard('bad.bad.bad'))).status,401);
 assert.equal(active.counts().opened,0);assert.equal(counts().opened,0);
});
test('same member contract login and dashboard',async()=>{
 const {h,counts}=setup();
 const a=await h(login());assert.equal(a.status,200);assert.equal((await a.json()).token,'qa.qa.qa');
 const b=await h(dashboard());assert.equal(b.status,200);assert.equal((await b.json()).profile.companyId,ids[0]);
 assert.deepEqual(counts(),{opened:2,closed:2,logins:1,limits:1,reads:2});
});
test('cross-company, changed mandate and incomplete member denied',async()=>{
 for(const profile of [{companyId:ids[1]},{mandateId:ids[0]},{memberId:ids[0]},{profileReady:false}]){
  const {h,counts}=setup({profile});
  const a=await h(login());assert.equal(a.status,403);assert.equal((await a.json()).token,undefined);
  assert.equal((await h(dashboard())).status,403);assert.equal(counts().closed,2);
 }
});
test('other email and exhausted limit cannot call identity provider',async()=>{
 const a=setup();assert.equal((await a.h(login('other@example.com'))).status,429);assert.equal(a.counts().logins,0);
 const b=setup({allowed:false});assert.equal((await b.h(login())).status,429);assert.equal(b.counts().logins,0);
});

const meetingId='dddddddd-dddd-4ddd-8ddd-dddddddddddd';
const meetingBase=origin+'/api/v1/companies/'+ids[0]+'/cipa/meetings/'+meetingId;
const meetingReq=(suffix,method='GET',body=null)=>new Request(meetingBase+suffix,{method,headers:{authorization:'Bearer qa.qa.qa','content-type':'application/json'},...(body===null?{}:{body:JSON.stringify(body)})});
function meetingSetup({flag=true,write=false,validator=true,revoked=false}={}){
 let opened=0,closed=0,operations=[];
 const settings={...env,SST_CIPA_MEETING_HOST_QA:String(flag),SST_CIPA_MEETING_WRITE_QA:String(write),SST_CIPA_QA_MEETING:meetingId};
 const h=createHostedCipaMember({env:settings,Pool:class{constructor(){opened++;}async end(){closed++;}},preflight:async()=>({ok:true}),makeAuth:()=>({verify:async()=> 'qa-sub'}),makeDatabase:()=>({transaction:async(s,fn)=>fn(async(sql,args)=>{
  assert.equal(s,'qa-sub');
  if(sql.includes('cipa_member_portal_reminders_v1'))return {rows:[{result:{ok:true,memberOnly:true,profile:{profileReady:!revoked,companyId:ids[0],mandateId:ids[1],memberId:ids[2]},meetings:[{id:meetingId,companyId:ids[0],mandateId:ids[1],assignedMemberId:ids[2],canValidate:validator}]}}]};
  assert.equal(args[0],ids[0]);assert.equal(args[1],meetingId);
  operations.push({sql,mode:args[2]});
  return {rows:[{result:{ok:true,meetingId,mandateId:ids[1],canValidate:true}}]};
 })})});
 return {h,operations,counts:()=>({opened,closed})};
}
test('meeting read and write independently disabled, cross-company blocked',async()=>{
 const a=meetingSetup({flag:false});assert.equal((await a.h(meetingReq('/attendance'))).status,503);assert.equal(a.counts().opened,0);
 const b=meetingSetup();assert.equal((await b.h(meetingReq('/minutes','PUT',{baseVersion:0,content:'QA'}))).status,503);
 assert.equal((await b.h(new Request(meetingBase.replace(ids[0],ids[1])+'/attendance',{headers:{authorization:'Bearer qa.qa.qa'}}))).status,403);
 assert.equal(b.counts().opened,0);
});
test('only designated active member reads attendance and minutes',async()=>{
 const a=meetingSetup();for(const p of ['/attendance','/minutes'])assert.equal((await a.h(meetingReq(p))).status,200);
 assert.deepEqual(a.operations.map(x=>x.mode),['list','read']);assert.deepEqual(a.counts(),{opened:2,closed:2});
 for(const opts of [{validator:false},{revoked:true}]){const b=meetingSetup(opts);assert.equal((await b.h(meetingReq('/attendance'))).status,403);assert.equal(b.operations.length,0);}
});
test('opt-in member writes use original meeting SQL and reject unconfirmed validation',async()=>{
 const a=meetingSetup({write:true});
 assert.equal((await a.h(meetingReq('/attendance-validator/confirm-held','POST',{confirmed:true}))).status,200);
 assert.equal((await a.h(meetingReq('/attendance/'+ids[2],'PUT',{baseVersion:0,status:'present',participation:'in_person',note:''}))).status,200);
 assert.equal((await a.h(meetingReq('/minutes','PUT',{baseVersion:0,content:'QA'}))).status,200);
 assert.equal((await a.h(meetingReq('/minutes/validate','POST',{baseVersion:1,attendanceFingerprint:'a'.repeat(64),confirmed:false}))).status,400);
 assert.equal((await a.h(meetingReq('/minutes/validate','POST',{baseVersion:1,attendanceFingerprint:'a'.repeat(64),confirmed:true}))).status,200);
 assert.deepEqual(a.operations.map(x=>x.mode),['confirm_held','save','save','validate']);
});

const docReq=(suffix='',method='GET',body=null)=>meetingReq('/minutes-publication'+suffix,method,body);
function documentSetup({flag=true,write=false,shared=true,manager=false,revoked=false,exportable=true,wrongScope=false}={}){
 let opened=0,closed=0,operations=[];
 const settings={...env,SST_CIPA_DOCUMENT_HOST_QA:String(flag),SST_CIPA_DOCUMENT_WRITE_QA:String(write),SST_CIPA_QA_MEETING:meetingId};
 const h=createHostedCipaMember({env:settings,Pool:class{constructor(){opened++;}async end(){closed++;}},preflight:async()=>({ok:true}),makeAuth:()=>({verify:async()=> 'qa-sub'}),makeDatabase:()=>({transaction:async(s,fn)=>fn(async(sql,args)=>{
  assert.equal(s,'qa-sub');
  if(sql.includes('cipa_member_portal_reminders_v1'))return {rows:[{result:{ok:true,memberOnly:true,profile:{profileReady:!revoked,companyId:ids[0],mandateId:ids[1],memberId:ids[2]},documents:[{id:meetingId,companyId:ids[0],mandateId:wrongScope?ids[0]:ids[1],assignedMemberId:ids[2],canExport:exportable,shared,canManageShare:manager}]}}]};
  assert.equal(args[0],ids[0]);assert.equal(args[1],meetingId);
  operations.push({sql,mode:args[2]});
  return {rows:[{result:{ok:true,meetingId,companyId:ids[0],mandateId:ids[1],certifiedSignature:false,attendanceNotesOmitted:true,companyName:'Empresa QA',mandateTitle:'2026/2027',title:'Reunião QA',startsAt:'2026-12-08T09:00:00-03:00',endsAt:'2026-12-08T10:00:00-03:00',format:'online',kind:'ordinary',content:'Ata sintética',participants:[{name:'João',role:'Titular',status:'present',participation:'online'}],revision:2,validatedBy:'João',validatedAt:'2026-12-08T10:01:00-03:00',attendanceFingerprint:'a'.repeat(64),documentFingerprint:'b'.repeat(64),exportedAt:'2026-12-08T10:03:00-03:00',signatureMethod:'authenticated_explicit_acceptance',signatures:[{memberName:'João',role:'Titular',signed:true,signedAt:'2026-12-08T10:02:00-03:00'}]}}]};
 })})});
 return {h,operations,counts:()=>({opened,closed})};
}
test('document gate is independent and write defaults closed',async()=>{
 const a=documentSetup({flag:false});assert.equal((await a.h(docReq())).status,503);assert.equal(a.counts().opened,0);
 const b=documentSetup();assert.equal((await b.h(docReq('/ack','POST',{revision:2,documentFingerprint:'b'.repeat(64),confirmed:true}))).status,503);assert.equal(b.counts().opened,0);
});
test('shared validated minutes, individual receipt/signature and PDF use existing SQL',async()=>{
 const a=documentSetup();
 for(const p of ['', '/receipt','/signature'])assert.equal((await a.h(docReq(p))).status,200);
 const pdf=await a.h(docReq('/pdf'));assert.equal(pdf.status,200);assert.equal(pdf.headers.get('content-type'),'application/pdf');assert.equal(Buffer.from(await pdf.arrayBuffer()).subarray(0,8).toString(),'%PDF-1.4');
 assert.equal(a.operations.length,4);assert.deepEqual(a.counts(),{opened:4,closed:4});
});
test('revoked member, wrong mandate, draft or unshared minutes denied',async()=>{
 for(const opts of [{shared:false},{revoked:true},{wrongScope:true},{exportable:false}]){
  const a=documentSetup(opts);assert.equal((await a.h(docReq())).status,403);assert.equal(a.operations.length,0);
 }
});
test('only manager shares minutes and reads summary, individual acceptance requires explicit confirmation',async()=>{
 const a=documentSetup({write:true});
 const share={baseVersion:0,shared:true,confirmedPrivacyReview:true};
 assert.equal((await a.h(docReq('/share','PUT',share))).status,403);
 assert.equal((await a.h(docReq('/signatures'))).status,403);
 const ack={revision:2,documentFingerprint:'b'.repeat(64),confirmed:true};
 assert.equal((await a.h(docReq('/ack','POST',{...ack,confirmed:false}))).status,400);
 assert.equal((await a.h(docReq('/ack','POST',ack))).status,200);
 assert.equal((await a.h(docReq('/sign','POST',{...ack,declarationVersion:'cipa-minutes-agreement-v1'}))).status,200);
 assert.deepEqual(a.operations.map(x=>x.mode),['ack','sign']);
 const b=documentSetup({write:true,manager:true,shared:false});
 assert.equal((await b.h(docReq('/share','PUT',share))).status,200);
 assert.equal((await b.h(docReq('/signatures'))).status,200);
 assert.equal((await b.h(docReq('/receipt'))).status,403);
 assert.deepEqual(b.operations.map(x=>x.mode),['share','summary']);
});

const scheduleId='eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee',actionId='ffffffff-ffff-4fff-8fff-ffffffffffff',observationId='11111111-1111-4111-8111-111111111111';
const activityBase=origin+'/api/v1/companies/'+ids[0]+'/cipa';
const schedulePath='/mandates/'+ids[1]+'/inspection-schedules/'+scheduleId+'/submit';
const actionPath='/mandates/'+ids[1]+'/work-actions/'+actionId+'/progress';
const recommendationPath='/observations/'+observationId+'/recommendation';
const activityReq=(suffix,method='GET',body=null)=>new Request(activityBase+suffix,{method,headers:{authorization:'Bearer qa.qa.qa','content-type':'application/json'},...(body===null?{}:{body:JSON.stringify(body)})});
function activitySetup({flag=true,write=false,revoked=false,wrongMember=false,wrongMandate=false,scheduled=true}={}){
 let opened=0,closed=0,operations=[];
 const settings={...env,SST_CIPA_ACTIVITY_HOST_QA:String(flag),SST_CIPA_ACTIVITY_WRITE_QA:String(write),SST_CIPA_QA_SCHEDULE:scheduleId,SST_CIPA_QA_ACTION:actionId,SST_CIPA_QA_OBSERVATION:observationId};
 const item=id=>({id,companyId:ids[0],mandateId:wrongMandate?ids[0]:ids[1],assignedMemberId:wrongMember?ids[0]:ids[2],hasScheduledRecommendation:scheduled});
 const h=createHostedCipaMember({env:settings,Pool:class{constructor(){opened++;}async end(){closed++;}},preflight:async()=>({ok:true}),makeAuth:()=>({verify:async()=> 'qa-sub'}),makeDatabase:()=>({transaction:async(s,fn)=>fn(async(sql,args)=>{
  assert.equal(s,'qa-sub');
  if(sql.includes('cipa_member_portal_reminders_v1'))return {rows:[{result:{ok:true,memberOnly:true,profile:{profileReady:!revoked,companyId:ids[0],mandateId:ids[1],memberId:ids[2]},scheduledInspections:[item(scheduleId)],actions:[item(actionId)],observations:[item(observationId)]}}]};
  assert.equal(args[0],ids[0]);operations.push({sql,args,mode:args[2]});
  return {rows:[{result:{ok:true,id:observationId}}]};
 })})});
 return {h,operations,counts:()=>({opened,closed})};
}
test('activity flags, cross-mandate and unrelated records are blocked before DB',async()=>{
 const a=activitySetup({flag:false});assert.equal((await a.h(activityReq(recommendationPath))).status,503);assert.equal(a.counts().opened,0);
 const b=activitySetup();assert.equal((await b.h(activityReq(schedulePath,'PUT',{baseVersion:1,location:'QA',detail:'QA synthetic report'}))).status,503);
 assert.equal((await b.h(activityReq(schedulePath.replace(ids[1],ids[0]),'PUT',{}))).status,403);
 assert.equal((await b.h(activityReq(recommendationPath.replace(observationId,actionId)))).status,403);
 assert.equal(b.counts().opened,0);
});
test('assigned member submits scheduled report, action progress and correction notes',async()=>{
 const a=activitySetup({write:true});
 assert.equal((await a.h(activityReq(schedulePath,'PUT',{baseVersion:1,location:'QA',detail:'QA synthetic report'}))).status,200);
 assert.equal((await a.h(activityReq(actionPath,'PUT',{baseVersion:1,status:'in_progress',evidenceNote:'QA'}))).status,200);
 assert.equal((await a.h(activityReq(recommendationPath))).status,200);
 assert.equal((await a.h(activityReq(recommendationPath+'/ack','POST',{reviewId:observationId}))).status,200);
 assert.equal((await a.h(activityReq(recommendationPath+'/submit','POST',{reviewId:observationId,beforeNote:'QA before',afterNote:'QA after'}))).status,200);
 assert.deepEqual(a.operations.map(x=>x.mode),['submit','progress','read','ack','submit']);
 assert.deepEqual(a.operations.slice(0,2).map(x=>x.args[3]),[scheduleId,actionId]);
 assert.deepEqual(a.counts(),{opened:5,closed:5});
});
test('revoked member, wrong member or mandate, and non-scheduled guidance denied',async()=>{
 for(const opts of [{revoked:true},{wrongMember:true},{wrongMandate:true},{scheduled:false}]){
  const a=activitySetup(opts);assert.equal((await a.h(activityReq(recommendationPath))).status,403);assert.equal(a.operations.length,0);
 }
});
test('technical review, action creation and schedule cancellation never enter member pilot',async()=>{
 const a=activitySetup({write:true});
 for(const suffix of [recommendationPath+'/review',actionPath.replace('/progress','/create'),schedulePath.replace('/submit','/cancel')]){
  assert.equal(await a.h(activityReq(suffix,'POST',{})),null);
 }
 assert.equal(a.counts().opened,0);
});

const correctionId='22222222-2222-4222-8222-222222222222';
const photoPath='/observations/'+observationId+'/corrections/'+correctionId+'/photos';
const profilePath='/mandates/'+ids[1]+'/members/'+ids[2]+'/profile-photo';
const jpeg=Buffer.from('ffd8ffe000104a46494600010100000100010000ffd9','hex');
const jpeg64=jpeg.toString('base64');
function photoSetup({flag=true,write=false,revoked=false,wrongMember=false,corrupt=false}={}){
 let opened=0,closed=0,operations=[];
 const settings={...env,SST_CIPA_PHOTO_HOST_QA:String(flag),SST_CIPA_PHOTO_WRITE_QA:String(write),SST_CIPA_QA_OBSERVATION:observationId,SST_CIPA_QA_CORRECTION:correctionId};
 const h=createHostedCipaMember({env:settings,Pool:class{constructor(){opened++;}async end(){closed++;}},preflight:async()=>({ok:true}),makeAuth:()=>({verify:async()=> 'qa-sub'}),makeDatabase:()=>({transaction:async(s,fn)=>fn(async(sql,args)=>{
  assert.equal(s,'qa-sub');
  if(sql.includes('cipa_member_portal_reminders_v1'))return {rows:[{result:{ok:true,memberOnly:true,profile:{profileReady:!revoked,companyId:ids[0],mandateId:ids[1],memberId:wrongMember?ids[0]:ids[2]},observations:[{id:observationId,companyId:ids[0],mandateId:ids[1],assignedMemberId:ids[2],hasScheduledRecommendation:true}]}}]};
  assert.equal(args[0],ids[0]);
  const {createHash}=await import('node:crypto');
  const sha256=corrupt?'0'.repeat(64):createHash('sha256').update(jpeg).digest('hex');
  operations.push({sql,args,mode:args[3]});
  if(sql.includes('cipa_profile_photo_v1')){
   assert.equal(args[1],ids[1]);assert.equal(args[2],ids[2]);
   return {rows:[{result:{ok:true,memberId:ids[2],revision:1,hasPhoto:args[3]!=='remove',base64:jpeg64,sha256}}]};
  }
  assert.equal(args[1],observationId);assert.equal(args[2],correctionId);
  const phase=args[3]==='get'?JSON.parse(args[4]).phase:null;
  return {rows:[{result:{ok:true,reportId:correctionId,phase,mime:'image/jpeg',base64:jpeg64,sha256,photos:[],saved:2}}]};
 })})});
 return {h,operations,counts:()=>({opened,closed})};
}
test('photos default closed; unrelated member or correction rejected before DB',async()=>{
 const a=photoSetup({flag:false});assert.equal((await a.h(activityReq(profilePath))).status,503);
 const b=photoSetup();assert.equal((await b.h(activityReq(profilePath.replace(ids[2],ids[0])))).status,403);
 assert.equal((await b.h(activityReq(photoPath.replace(correctionId,actionId)))).status,403);
 assert.equal((await b.h(activityReq(profilePath,'PUT',{baseVersion:0,base64:jpeg64,confirmed:true}))).status,503);
 assert.equal(b.counts().opened,0);
});
test('profile and private correction photo reads retain original routes and integrity checks',async()=>{
 const a=photoSetup();
 const profile=await a.h(activityReq(profilePath));assert.equal(profile.status,200);assert.equal((await profile.json()).base64,jpeg64);
 assert.equal((await a.h(activityReq(photoPath))).status,200);
 for(const phase of ['before','after']){
  const r=await a.h(activityReq(photoPath+'/'+phase));assert.equal(r.status,200);
  assert.equal(r.headers.get('content-type'),'image/jpeg');assert.deepEqual(Buffer.from(await r.arrayBuffer()),jpeg);
 }
 assert.deepEqual(a.operations.map(x=>x.mode),['read','list','get','get']);assert.deepEqual(a.counts(),{opened:4,closed:4});
 const b=photoSetup({corrupt:true});assert.equal((await b.h(activityReq(profilePath))).status,503);assert.equal((await b.h(activityReq(photoPath+'/before'))).status,503);
});
test('own photo save/remove and correction pair require explicit confirmation',async()=>{
 const a=photoSetup({write:true});
 assert.equal((await a.h(activityReq(profilePath,'PUT',{baseVersion:0,base64:jpeg64,confirmed:false}))).status,400);
 assert.equal((await a.h(activityReq(profilePath,'PUT',{baseVersion:0,base64:jpeg64,confirmed:true}))).status,200);
 assert.equal((await a.h(activityReq(profilePath+'/remove','POST',{baseVersion:1,confirmed:true}))).status,200);
 const pair={before:{mime:'image/jpeg',base64:jpeg64},after:{mime:'image/jpeg',base64:Buffer.concat([jpeg.subarray(0,-2),Buffer.from([1]),jpeg.subarray(-2)]).toString('base64')}};
 assert.equal((await a.h(activityReq(photoPath,'PUT',{...pair,confirmedPrivacyReview:false}))).status,400);
 assert.equal((await a.h(activityReq(photoPath,'PUT',{...pair,confirmedPrivacyReview:true}))).status,200);
 assert.deepEqual(a.operations.map(x=>x.mode),['save','remove','save']);
});
test('revoked or mismatched membership cannot access either photo route',async()=>{
 for(const opts of [{revoked:true},{wrongMember:true}]){
  const a=photoSetup(opts);assert.equal((await a.h(activityReq(profilePath))).status,403);assert.equal((await a.h(activityReq(photoPath))).status,403);assert.equal(a.operations.length,0);
 }
});
