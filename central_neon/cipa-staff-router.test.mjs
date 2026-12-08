import test from 'node:test';
import assert from 'node:assert/strict';
import {createCipaStaffRouter} from './cipa-staff-router.mjs';
const c='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa',p='/api/v1/companies/'+c+'/cipa/overview';
test('CIPA overview restricted to active technical scope; no ballots',async()=>{
 let denied=false;
 const h=createCipaStaffRouter({verify:async t=>{if(t!=='qa.qa.qa')throw Error();return 'qa';},transaction:async(s,fn)=>fn(async(sql,args)=>{
  assert.equal(s,'qa');assert.equal(args[0],c);assert.match(sql,/cipa_staff_overview_v1/);
  if(denied)throw Object.assign(Error(),{code:'42501'});
  return {rows:[{result:{ok:true,elections:[{id:c,status:'open',candidates:2}],mandateLinks:[],secret:'not returned'}}]};
 })});
 const req=(m='GET',t='qa.qa.qa')=>new Request('https://qa.example'+p,{method:m,headers:{authorization:'Bearer '+t}});
 const r=await h(req());assert.equal(r.status,200);const d=await r.json();assert.equal(d.elections[0].status,'open');assert.equal(d.secret,undefined);
 assert.equal((await h(req('POST'))).status,405);
 denied=true;assert.equal((await h(req())).status,403);
 assert.equal((await h(req('GET','bad.bad.bad'))).status,401);
});

test('mandate list/save use scoped SQL, optimistic revision and conflict',async()=>{
 const id='bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb',base='/api/v1/companies/'+c+'/cipa/mandates';
 let conflict=false;
 const h=createCipaStaffRouter({verify:async()=> 'qa',transaction:async(s,fn)=>fn(async(sql,args)=>{
  assert.match(sql,/cipa_mandates_v1/);assert.equal(args[0],c);
  if(conflict)throw Object.assign(Error(),{code:'23514'});
  return {rows:[{result:args[1]==='list'?{ok:true,items:[]}:{ok:true,item:{id:args[2],revision:1}}}]};
 })});
 const req=(p,method='GET',data)=>new Request('https://qa.example'+p,{method,headers:{authorization:'Bearer qa.qa.qa',...(data?{'content-type':'application/json'}:{})},...(data?{body:JSON.stringify(data)}:{})});
 const data={baseVersion:0,establishmentKey:'qa-unit',title:'QA',startsOn:'2026-12-08',endsOn:'2027-12-07',status:'planned'};
 assert.equal((await h(req(base))).status,200);
 assert.equal((await h(req(base+'/'+id,'PUT',data))).status,200);
 assert.equal((await h(req(base+'/'+id,'PUT',{...data,baseVersion:-1}))).status,400);
 conflict=true;assert.equal((await h(req(base+'/'+id,'PUT',data))).status,409);
});

test('dimensioning requires technical authorization and is read-only',async()=>{
 let denied=false;
 const h=createCipaStaffRouter({verify:async()=> 'qa',transaction:async(s,fn)=>fn(async(sql,args)=>{
  assert.match(sql,/cipa_staff_overview_v1/);assert.equal(args[0],c);
  if(denied)throw Object.assign(Error(),{code:'42501'});
  return {rows:[{result:{ok:true}}]};
 })});
 const req=(risk=3)=>new Request('https://qa.example/api/v1/companies/'+c+'/cipa/dimensioning',{method:'POST',headers:{authorization:'Bearer qa.qa.qa','content-type':'application/json'},body:JSON.stringify({risk,employees:50,sesmt:'no'})});
 const r=await h(req());assert.equal(r.status,200);assert.deepEqual((await r.json()).perRepresentation,{effective:1,alternate:1,total:2});
 assert.equal((await h(req(5))).status,400);
 denied=true;assert.equal((await h(req())).status,403);
});

test('meeting list/save with scoped mandate and safe URL handled by SQL',async()=>{
 const mandate='bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb',id='cccccccc-cccc-4ccc-cccc-cccccccccccc';
 const path='/api/v1/companies/'+c+'/cipa/mandates/'+mandate+'/meetings';
 let conflict=false;
 const h=createCipaStaffRouter({verify:async()=> 'qa',transaction:async(s,fn)=>fn(async(sql,args)=>{
  assert.match(sql,/cipa_meetings_v1/);assert.equal(args[0],c);assert.equal(args[1],mandate);
  if(conflict)throw Object.assign(Error(),{code:'23514'});
  return {rows:[{result:args[2]==='list'?{ok:true,items:[]}:{ok:true,item:{id:args[3],revision:1}}}]};
 })});
 const req=(p,method='GET',data)=>new Request('https://qa.example'+p,{method,headers:{authorization:'Bearer qa.qa.qa',...(data?{'content-type':'application/json'}:{})},...(data?{body:JSON.stringify(data)}:{})});
 const data={baseVersion:0,title:'QA',startsAt:'2026-12-09T10:00:00-03:00',endsAt:'2026-12-09T11:00:00-03:00',kind:'ordinary',format:'hybrid',location:'QA',meetUrl:'https://meet.google.com/abc-defg-hij',status:'scheduled'};
 assert.equal((await h(req(path))).status,200);
 assert.equal((await h(req(path+'/'+id,'PUT',data))).status,200);
 assert.equal((await h(req(path+'/'+id,'PUT',{...data,presentIds:[]}))).status,400);
 conflict=true;const r=await h(req(path+'/'+id,'PUT',data));assert.equal(r.status,409);assert.equal((await r.json()).error,'meeting_conflict');
});

test('manual attendance scope, explicit status and optimistic revision',async()=>{
 const meeting='bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb',member='cccccccc-cccc-4ccc-cccc-cccccccccccc';
 const path='/api/v1/companies/'+c+'/cipa/meetings/'+meeting+'/attendance';
 let conflict=false;
 const h=createCipaStaffRouter({verify:async()=> 'qa',transaction:async(s,fn)=>fn(async(sql,args)=>{
  assert.match(sql,/cipa_attendance_v1/);assert.equal(args[0],c);assert.equal(args[1],meeting);
  if(conflict)throw Object.assign(Error(),{code:'23514'});
  return {rows:[{result:args[2]==='list'?{ok:true,roster:[],recorded:[],automaticAttendance:false}:{ok:true,item:{member_id:args[3],revision:1}}}]};
 })});
 const req=(p,method='GET',data)=>new Request('https://qa.example'+p,{method,headers:{authorization:'Bearer qa.qa.qa',...(data?{'content-type':'application/json'}:{})},...(data?{body:JSON.stringify(data)}:{})});
 const data={baseVersion:0,status:'present',participation:'online'};
 assert.equal((await h(req(path))).status,200);
 assert.equal((await h(req(path+'/'+member,'PUT',data))).status,200);
 assert.equal((await h(req(path+'/'+member,'PUT',{...data,automaticAttendance:true}))).status,400);
 conflict=true;const r=await h(req(path+'/'+member,'PUT',data));assert.equal(r.status,409);assert.equal((await r.json()).error,'attendance_conflict');
});

test('designated member assignment and explicit meeting confirmation use scoped DB',async()=>{
 const meeting='bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb',member='cccccccc-cccc-4ccc-cccc-cccccccccccc';
 const path='/api/v1/companies/'+c+'/cipa/meetings/'+meeting+'/attendance-validator';
 let denied=false;
 const h=createCipaStaffRouter({verify:async()=> 'qa',transaction:async(s,fn)=>fn(async(sql,args)=>{
  assert.match(sql,/cipa_attendance_validator_v1/);assert.equal(args[0],c);assert.equal(args[1],meeting);
  if(denied)throw Object.assign(Error(),{code:'42501'});
  return {rows:[{result:{ok:true,mode:args[2]}}]};
 })});
 const req=(p,method='GET',data)=>new Request('https://qa.example'+p,{method,headers:{authorization:'Bearer qa.qa.qa',...(data?{'content-type':'application/json'}:{})},...(data?{body:JSON.stringify(data)}:{})});
 assert.equal((await h(req(path))).status,200);
 assert.equal((await h(req(path,'PUT',{memberId:member,baseVersion:0}))).status,200);
 assert.equal((await h(req(path+'/confirm-held','POST',{confirmed:false}))).status,400);
 const r=await h(req(path+'/confirm-held','POST',{confirmed:true}));assert.equal(r.status,200);assert.equal((await r.json()).mode,'confirm_held');
 denied=true;assert.equal((await h(req(path+'/confirm-held','POST',{confirmed:true}))).status,403);
});

test('meeting minutes draft and explicit validation through scoped DB',async()=>{
 const meeting='bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb',path='/api/v1/companies/'+c+'/cipa/meetings/'+meeting+'/minutes';
 let conflict=false;
 const h=createCipaStaffRouter({verify:async()=> 'qa',transaction:async(s,fn)=>fn(async(sql,args)=>{
  assert.match(sql,/cipa_minutes_v1/);assert.equal(args[0],c);assert.equal(args[1],meeting);
  if(conflict)throw Object.assign(Error(),{code:'23514'});
  return {rows:[{result:{ok:true,mode:args[2]}}]};
 })});
 const req=(p,method='GET',data)=>new Request('https://qa.example'+p,{method,headers:{authorization:'Bearer qa.qa.qa',...(data?{'content-type':'application/json'}:{})},...(data?{body:JSON.stringify(data)}:{})});
 assert.equal((await h(req(path))).status,200);
 assert.equal((await h(req(path,'PUT',{baseVersion:0,content:'QA'}))).status,200);
 assert.equal((await h(req(path+'/validate','POST',{baseVersion:1,attendanceFingerprint:'a'.repeat(64),confirmed:false}))).status,400);
 assert.equal((await h(req(path+'/validate','POST',{baseVersion:1,attendanceFingerprint:'a'.repeat(64),confirmed:true}))).status,200);
 conflict=true;assert.equal((await h(req(path,'PUT',{baseVersion:1,content:'QA changed'}))).status,409);
});

test('work action progress and review use distinct scoped operations',async()=>{
 const mandate='bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb',id='cccccccc-cccc-4ccc-cccc-cccccccccccc',path='/api/v1/companies/'+c+'/cipa/mandates/'+mandate+'/work-actions';
 let denied=false;
 const h=createCipaStaffRouter({verify:async()=> 'qa',transaction:async(s,fn)=>fn(async(sql,args)=>{
  assert.match(sql,/cipa_work_actions_v1/);assert.equal(args[0],c);assert.equal(args[1],mandate);
  if(denied)throw Object.assign(Error(),{code:'42501'});
  return {rows:[{result:{ok:true,mode:args[2]}}]};
 })});
 const req=(p,method='GET',data)=>new Request('https://qa.example'+p,{method,headers:{authorization:'Bearer qa.qa.qa',...(data?{'content-type':'application/json'}:{})},...(data?{body:JSON.stringify(data)}:{})});
 assert.equal((await h(req(path))).status,200);
 assert.equal((await h(req(path+'/'+id+'/create','PUT',{baseVersion:0,meetingId:id,minutesRevision:2,title:'QA',description:'QA',responsible:'QA',dueOn:'2027-01-01',priority:'high'}))).status,200);
 assert.equal((await h(req(path+'/'+id+'/progress','PUT',{baseVersion:1,status:'review_requested',evidenceNote:'QA'}))).status,200);
 denied=true;assert.equal((await h(req(path+'/'+id+'/review','PUT',{baseVersion:2,decision:'verify',reviewNote:'QA'}))).status,403);
});

test('inspection scheduling and assigned member report use scoped DB',async()=>{
 const mandate='bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb',id='cccccccc-cccc-4ccc-cccc-cccccccccccc',path='/api/v1/companies/'+c+'/cipa/mandates/'+mandate+'/inspection-schedules';
 let denied=false;
 const h=createCipaStaffRouter({verify:async()=> 'qa',transaction:async(s,fn)=>fn(async(sql,args)=>{
  assert.match(sql,/cipa_inspection_schedules_v1/);assert.equal(args[0],c);assert.equal(args[1],mandate);
  if(denied)throw Object.assign(Error(),{code:'42501'});
  return {rows:[{result:{ok:true,mode:args[2]}}]};
 })});
 const req=(p,method='GET',data)=>new Request('https://qa.example'+p,{method,headers:{authorization:'Bearer qa.qa.qa',...(data?{'content-type':'application/json'}:{})},...(data?{body:JSON.stringify(data)}:{})});
 assert.equal((await h(req(path))).status,200);
 assert.equal((await h(req(path+'/'+id+'/create','PUT',{baseVersion:0,memberId:id,sector:'Panificação',dueOn:'2027-01-01',note:''}))).status,200);
 assert.equal((await h(req(path+'/'+id+'/submit','PUT',{baseVersion:1,location:'QA',detail:'QA observation'}))).status,200);
 assert.equal((await h(req(path+'/'+id+'/submit','PUT',{baseVersion:1,location:'QA',detail:'QA observation',status:'Validado'}))).status,400);
 denied=true;assert.equal((await h(req(path+'/'+id+'/submit','PUT',{baseVersion:1,location:'QA',detail:'QA observation'}))).status,403);
});

test('recommendation read, acknowledgement, correction and review use scoped SQL',async()=>{
 const id='bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb',path='/api/v1/companies/'+c+'/cipa/observations/'+id+'/recommendation';
 let conflict=false;
 const h=createCipaStaffRouter({verify:async()=> 'qa',transaction:async(s,fn)=>fn(async(sql,args)=>{
  assert.match(sql,/cipa_recommendation_v1/);assert.equal(args[0],c);assert.equal(args[1],id);
  if(conflict)throw Object.assign(Error(),{code:'23514'});
  return {rows:[{result:{ok:true,mode:args[2]}}]};
 })});
 const req=(p,method='GET',data)=>new Request('https://qa.example'+p,{method,headers:{authorization:'Bearer qa.qa.qa',...(data?{'content-type':'application/json'}:{})},...(data?{body:JSON.stringify(data)}:{})});
 assert.equal((await h(req(path))).status,200);
 assert.equal((await h(req(path+'/ack','POST',{reviewId:id}))).status,200);
 assert.equal((await h(req(path+'/submit','POST',{reviewId:id,beforeNote:'QA before',afterNote:'QA after'}))).status,200);
 assert.equal((await h(req(path+'/submit','POST',{reviewId:id,beforeNote:'QA before',afterNote:'QA after',status:'Validado'}))).status,400);
 assert.equal((await h(req(path+'/review','POST',{status:'Validado',feedback:'QA feedback',expectedReviewId:id,expectedEvidenceId:id}))).status,200);
 conflict=true;assert.equal((await h(req(path+'/review','POST',{status:'Validado',feedback:'QA feedback',expectedReviewId:id,expectedEvidenceId:id}))).status,409);
});

test('member profile mapping needs explicit confirmation and scoped technical access',async()=>{
 const mandate='bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb',member='cccccccc-cccc-4ccc-cccc-cccccccccccc',path='/api/v1/companies/'+c+'/cipa/mandates/'+mandate+'/member-profiles';
 let denied=false;
 const h=createCipaStaffRouter({verify:async()=> 'qa',transaction:async(s,fn)=>fn(async(sql,args)=>{
  assert.match(sql,/cipa_member_profiles_v1/);assert.equal(args[0],c);assert.equal(args[1],mandate);
  if(denied)throw Object.assign(Error(),{code:'42501'});
  return {rows:[{result:{ok:true,mode:args[2]}}]};
 })});
 const req=(p,method='GET',data)=>new Request('https://qa.example'+p,{method,headers:{authorization:'Bearer qa.qa.qa',...(data?{'content-type':'application/json'}:{})},...(data?{body:JSON.stringify(data)}:{})});
 const data={baseVersion:0,workerId:'qa-worker',representation:'Empregados',jobTitle:'QA',confirmed:true};
 assert.equal((await h(req(path))).status,200);
 assert.equal((await h(req(path+'/'+member,'PUT',{...data,confirmed:false}))).status,400);
 assert.equal((await h(req(path+'/'+member,'PUT',data))).status,200);
 denied=true;assert.equal((await h(req(path+'/'+member,'PUT',data))).status,403);
});

test('minutes publication uses authenticated read, explicit privacy review and private PDF',async()=>{
 const meeting='bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb',path='/api/v1/companies/'+c+'/cipa/meetings/'+meeting+'/minutes-publication';
 let denied=false;
 const h=createCipaStaffRouter({verify:async()=> 'qa',transaction:async(s,fn)=>fn(async(sql,args)=>{
  assert.match(sql,/cipa_minutes_(publication|export)_v1/);assert.equal(args[0],c);assert.equal(args[1],meeting);
  if(denied)throw Object.assign(Error(),{code:'42501'});
  return {rows:[{result:{ok:true,companyId:c,meetingId:meeting,companyName:'QA',mandateTitle:'QA',title:'QA',startsAt:'2026-12-08T09:00:00-03:00',endsAt:'2026-12-08T10:00:00-03:00',format:'online',kind:'ordinary',content:'QA decision',participants:[{name:'QA',role:'Titular',status:'present',participation:'online'}],revision:2,validatedBy:'QA',validatedAt:'2026-12-08T10:01:00-03:00',attendanceFingerprint:'a'.repeat(64),certifiedSignature:false,attendanceNotesOmitted:true,documentFingerprint:'b'.repeat(64),exportedAt:'2026-12-08T10:03:00-03:00',signatureMethod:'authenticated_explicit_acceptance',signatures:[{memberName:'QA',role:'Titular',signed:false,signedAt:null}]}}]};
 })});
 const req=(p,method='GET',data)=>new Request('https://qa.example'+p,{method,headers:{authorization:'Bearer qa.qa.qa',...(data?{'content-type':'application/json'}:{})},...(data?{body:JSON.stringify(data)}:{})});
 assert.equal((await h(req(path))).status,200);
 assert.equal((await h(req(path+'/share','PUT',{baseVersion:0,shared:true}))).status,400);
 assert.equal((await h(req(path+'/share','PUT',{baseVersion:0,shared:true,confirmedPrivacyReview:true}))).status,200);
 const r=await h(req(path+'/pdf'));assert.equal(r.status,200);assert.equal(r.headers.get('content-type'),'application/pdf');assert.match(r.headers.get('cache-control'),/no-store/);assert.match(await r.text(),/^%PDF/);
 denied=true;assert.equal((await h(req(path+'/pdf'))).status,403);
});

test('individual signature requires explicit declaration and separate summary authorization',async()=>{
 const meeting='bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb',path='/api/v1/companies/'+c+'/cipa/meetings/'+meeting+'/minutes-publication';
 let denied=false;
 const h=createCipaStaffRouter({verify:async()=> 'qa',transaction:async(s,fn)=>fn(async(sql,args)=>{
  assert.match(sql,/cipa_minutes_signature_v1/);assert.equal(args[0],c);assert.equal(args[1],meeting);
  if(denied)throw Object.assign(Error(),{code:'42501'});
  return {rows:[{result:{ok:true,mode:args[2]}}]};
 })});
 const req=(p,method='GET',data)=>new Request('https://qa.example'+p,{method,headers:{authorization:'Bearer qa.qa.qa',...(data?{'content-type':'application/json'}:{})},...(data?{body:JSON.stringify(data)}:{})});
 const p={revision:2,documentFingerprint:'a'.repeat(64),declarationVersion:'cipa-minutes-agreement-v1',confirmed:true};
 assert.equal((await h(req(path+'/signature'))).status,200);
 assert.equal((await h(req(path+'/sign','POST',{...p,confirmed:false}))).status,400);
 const signed=await h(req(path+'/sign','POST',p));assert.equal(signed.status,200);assert.equal((await signed.json()).mode,'sign');
 const summary=await h(req(path+'/signatures'));assert.equal((await summary.json()).mode,'summary');
 denied=true;assert.equal((await h(req(path+'/signatures'))).status,403);
});

test('private correction photo pair requires consent, scoped access and verified bytes',async()=>{
 const oid='bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb',rid='cccccccc-cccc-4ccc-cccc-cccccccccccc',path='/api/v1/companies/'+c+'/cipa/observations/'+oid+'/corrections/'+rid+'/photos';
 const before='iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAIAAAD91JpzAAAAFklEQVR4nGP8z8DAwMDAxMDAwMDAAAANHQEDasKb6QAAAABJRU5ErkJggg==';
 const after='iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAIAAAD91JpzAAAAFklEQVR4nGNk+M/AwMDAxMDAwMDAAAAMHgEDBINhkwAAAABJRU5ErkJggg==';
 const {createHash}=await import('node:crypto');const hash=createHash('sha256').update(Buffer.from(before,'base64')).digest('hex');
 let denied=false,corrupt=false;
 const h=createCipaStaffRouter({verify:async()=> 'qa',transaction:async(s,fn)=>fn(async(sql,args)=>{
  assert.match(sql,/cipa_correction_photos_v1/);assert.deepEqual(args.slice(0,3),[c,oid,rid]);
  if(denied)throw Object.assign(Error(),{code:'42501'});
  return {rows:[{result:args[3]==='get'?{ok:true,reportId:rid,phase:'before',mime:'image/png',base64:before,sha256:corrupt?'0'.repeat(64):hash}:{ok:true,reportId:rid,saved:2}}]};
 })});
 const req=(p,method='GET',data)=>new Request('https://qa.example'+p,{method,headers:{authorization:'Bearer qa.qa.qa',...(data?{'content-type':'application/json'}:{})},...(data?{body:JSON.stringify(data)}:{})});
 const p={before:{mime:'image/png',base64:before},after:{mime:'image/png',base64:after},confirmedPrivacyReview:true};
 assert.equal((await h(req(path,'PUT',{...p,confirmedPrivacyReview:false}))).status,400);
 assert.equal((await h(req(path,'PUT',p))).status,200);
 assert.equal((await h(req(path))).status,200);
 const r=await h(req(path+'/before'));assert.equal(r.status,200);assert.equal(r.headers.get('content-type'),'image/png');assert.match(r.headers.get('cache-control'),/no-store/);assert.equal(Buffer.from(await r.arrayBuffer()).toString('base64'),before);
 corrupt=true;assert.equal((await h(req(path+'/before'))).status,503);
 denied=true;assert.equal((await h(req(path+'/before'))).status,403);
});

test('private profile photo uses scoped operations and explicit confirmation',async()=>{
 const m='bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb',id='cccccccc-cccc-4ccc-cccc-cccccccccccc',path='/api/v1/companies/'+c+'/cipa/mandates/'+m+'/members/'+id+'/profile-photo';
 let denied=false;
 const h=createCipaStaffRouter({verify:async()=> 'qa',transaction:async(s,fn)=>fn(async(sql,args)=>{
  assert.match(sql,/cipa_profile_photo_v1/);assert.deepEqual(args.slice(0,3),[c,m,id]);
  if(denied)throw Object.assign(Error(),{code:'42501'});
  return {rows:[{result:{ok:true,memberId:id,revision:1,hasPhoto:args[3]==='save',canEdit:true}}]};
 })});
 const req=(p,method='GET',data)=>new Request('https://qa.example'+p,{method,headers:{authorization:'Bearer qa.qa.qa',...(data?{'content-type':'application/json'}:{})},...(data?{body:JSON.stringify(data)}:{})});
 assert.equal((await h(req(path))).status,200);
 const data={baseVersion:0,base64:Buffer.from('ffd8ffe000104a46494600010100000100010000ffd9','hex').toString('base64'),confirmed:true};
 assert.equal((await h(req(path,'PUT',{...data,confirmed:false}))).status,400);
 assert.equal((await h(req(path,'PUT',data))).status,200);
 assert.equal((await h(req(path+'/remove','POST',{baseVersion:1,confirmed:true}))).status,200);
 denied=true;assert.equal((await h(req(path))).status,403);
});
