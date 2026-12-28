import test from 'node:test';
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {createFlyCipaMember,cipaMemberConfiguration,cipaMemberPath,cipaMemberRouteMethod,cipaMemberBodyLimit,cipaMemberBinary,CIPA_MEMBER_DASHBOARD} from './cipa-member-runtime.mjs';

const origin='https://auditar-sst-qa.fly.dev';
const c='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',m='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',me='cccccccc-cccc-4ccc-8ccc-cccccccccccc';
const other='99999999-9999-4999-8999-999999999999',meeting='dddddddd-dddd-4ddd-8ddd-dddddddddddd',obs='eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee';
const report='ffffffff-ffff-4fff-8fff-ffffffffffff',sched='11111111-1111-4111-8111-111111111111',act='22222222-2222-4222-8222-222222222222';
const env={FLY_APP_NAME:'auditar-sst-qa',SST_ENVIRONMENT:'homologacao',SST_CIPA_MEMBER_QA:'true'};
const own={companyId:c,mandateId:m,assignedMemberId:me};
const jpeg=Buffer.concat([Buffer.from([0xff,0xd8,0xff,0xe0]),Buffer.alloc(60,7)]);
function dashboard({canValidate=true,shared=true,canManageShare=false,ready=true,scheduled=true}={}){
 return {ok:true,protocol:'cipa-member-v2',memberOnly:true,profile:{userId:'u',companyId:c,mandateId:m,memberId:me,profileReady:ready},
  meetings:[{id:meeting,...own,canValidate}],documents:[{id:meeting,...own,canExport:true,shared,canManageShare}],
  observations:[{id:obs,...own,hasScheduledRecommendation:scheduled}],scheduledInspections:[{id:sched,...own}],actions:[{id:act,...own}],reminders:[]};
}
function setup({allowWrite=true,view={}}={}){
 const calls=[];
 const transaction=async(subject,fn)=>{
  const tx=[];calls.push(tx);
  return fn(async(sql,args=[])=>{
   tx.push(sql);assert.equal(subject,'member-subject');
   if(sql.includes('cipa_member_portal_reminders_v1'))return {rows:[{result:dashboard(view)}]};
   if(sql.includes('cipa_profile_photo_v1'))return {rows:[{result:{ok:true,memberId:args[2],hasPhoto:false,revision:0}}]};
   if(sql.includes('cipa_correction_photos_v1'))return {rows:[{result:{ok:true,reportId:args[2],phase:'before',mime:'image/jpeg',base64:jpeg.toString('base64'),sha256:createHash('sha256').update(jpeg).digest('hex')}}]};
   return {rows:[{result:{ok:true,echo:sql.slice(0,60)}}]};
  });
 };
 const verify=async token=>{if(token!=='qa.qa.qa')throw Error('bad');return 'member-subject';};
 return {h:createFlyCipaMember({verify,transaction,origin,allowWrite}),calls};
}
const req=(path,{method='GET',data,token='qa.qa.qa'}={})=>new Request(origin+path,{method,headers:{authorization:'Bearer '+token,...(data?{'content-type':'application/json'}:{})},...(data?{body:JSON.stringify(data)}:{})});
const C='/api/v1/companies/'+c+'/cipa';

test('the member area is a QA-only switch, write only when asked',()=>{
 assert.equal(cipaMemberConfiguration({FLY_APP_NAME:'auditar-sst-qa',SST_ENVIRONMENT:'homologacao'},'auditar-sst-qa'),null);
 assert.deepEqual(cipaMemberConfiguration(env,'auditar-sst-qa'),{allowWrite:false});
 assert.deepEqual(cipaMemberConfiguration({...env,SST_CIPA_MEMBER_WRITE_QA:'true'},'auditar-sst-qa'),{allowWrite:true});
 for(const [e,app] of [[env,'auditar-sst-prod'],[{...env,SST_ENVIRONMENT:'producao'},'auditar-sst-qa'],[{...env,SST_CIPA_MEMBER_QA:'1'},'auditar-sst-qa'],
  [{...env,SST_CIPA_MEMBER_WRITE_QA:'yes'},'auditar-sst-qa'],[{FLY_APP_NAME:'auditar-sst-qa',SST_ENVIRONMENT:'homologacao',SST_CIPA_MEMBER_WRITE_QA:'true'},'auditar-sst-qa']])
  assert.throws(()=>cipaMemberConfiguration(e,app),/cipa_member_not_configured/);
});

test('the route table is closed and matches the original member client',()=>{
 const cases=[[CIPA_MEMBER_DASHBOARD,'GET','GET'],
  [C+'/meetings/'+meeting+'/attendance','GET','GET'],[C+'/meetings/'+meeting+'/attendance/'+me,'PUT','PUT'],
  [C+'/meetings/'+meeting+'/minutes','PUT','PUT'],[C+'/meetings/'+meeting+'/minutes/validate','POST','POST'],
  [C+'/meetings/'+meeting+'/attendance-validator/confirm-held','POST','POST'],
  [C+'/meetings/'+meeting+'/minutes-publication','GET','GET'],[C+'/meetings/'+meeting+'/minutes-publication/share','PUT','PUT'],
  [C+'/meetings/'+meeting+'/minutes-publication/pdf','GET','GET'],[C+'/meetings/'+meeting+'/minutes-publication/sign','POST','POST'],
  [C+'/mandates/'+m+'/inspection-schedules/'+sched+'/submit','PUT','PUT'],[C+'/mandates/'+m+'/work-actions/'+act+'/progress','PUT','PUT'],
  [C+'/observations/'+obs+'/recommendation','GET','GET'],[C+'/observations/'+obs+'/recommendation/ack','POST','POST'],
  [C+'/mandates/'+m+'/members/'+me+'/profile-photo','PUT','PUT'],[C+'/mandates/'+m+'/members/'+me+'/profile-photo/remove','POST','POST'],
  [C+'/observations/'+obs+'/corrections/'+report+'/photos','PUT','PUT'],[C+'/observations/'+obs+'/corrections/'+report+'/photos/after','GET','GET'],
  [C+'/meetings/'+meeting+'/minutes/validate','GET','POST']];
 for(const [path,requested,expected] of cases){assert.ok(cipaMemberPath(path),path);assert.equal(cipaMemberRouteMethod(path,requested),expected,path);}
 for(const path of [C+'/mandates/'+m+'/inspection-schedules/'+sched+'/progress',C+'/mandates/'+m+'/work-actions/'+act+'/submit',C+'/mandates/'+m+'/inspection-schedules/'+sched+'/create',
  C+'/overview','/api/v1/companies/not-a-uuid/cipa/meetings/'+meeting+'/minutes',C+'/meetings/'+meeting+'/minutes-publication/other','/api/v1/cipa/member/login'])
  assert.equal(cipaMemberRouteMethod(path,'GET'),null,path);
 assert.equal(cipaMemberBodyLimit(C+'/observations/'+obs+'/corrections/'+report+'/photos'),2800000);
 assert.equal(cipaMemberBodyLimit(C+'/mandates/'+m+'/members/'+me+'/profile-photo'),350000);
 assert.equal(cipaMemberBodyLimit(C+'/meetings/'+meeting+'/minutes'),32000);
 assert.ok(cipaMemberBinary(C+'/meetings/'+meeting+'/minutes-publication/pdf'));
 assert.ok(cipaMemberBinary(C+'/observations/'+obs+'/corrections/'+report+'/photos/before'));
 assert.ok(!cipaMemberBinary(C+'/observations/'+obs+'/corrections/'+report+'/photos'));
});

test('the dashboard comes from the signed-in member only',async()=>{
 const a=setup();
 let r=await a.h(req(CIPA_MEMBER_DASHBOARD));
 assert.equal(r.status,200);const d=await r.json();assert.equal(d.profile.memberId,me);assert.equal(d.memberOnly,true);
 r=await a.h(req(CIPA_MEMBER_DASHBOARD,{token:'bad.bad.bad'}));
 assert.equal(r.status,401);
 r=await a.h(new Request(origin+CIPA_MEMBER_DASHBOARD));
 assert.equal(r.status,401);
 assert.equal(a.calls.length,1);
 assert.equal(await a.h(new Request(origin+'/api/v1/cipa/member/login',{method:'POST'})),null);
});

test('every member request reads its own scope first in the same transaction',async()=>{
 const a=setup();
 for(const [path,options] of [
  [C+'/mandates/'+m+'/members/'+me+'/profile-photo',{}],
  [C+'/mandates/'+m+'/inspection-schedules/'+sched+'/submit',{method:'PUT',data:{baseVersion:1,location:'Galpão',detail:'Piso molhado sem sinalização'}}],
  [C+'/mandates/'+m+'/work-actions/'+act+'/progress',{method:'PUT',data:{baseVersion:1,status:'in_progress',evidenceNote:'Iniciado'}}],
  [C+'/observations/'+obs+'/recommendation',{}],
  [C+'/meetings/'+meeting+'/attendance',{}],
  [C+'/meetings/'+meeting+'/minutes-publication/receipt',{}]]){
  const r=await a.h(req(path,options));
  assert.equal(r.status,200,path);
 }
 assert.ok(a.calls.every(tx=>tx[0].includes('cipa_member_portal_reminders_v1')&&tx.length===2));
});

test('another member, company, mandate or unassigned item is refused before the original SQL',async()=>{
 const a=setup();
 for(const path of [
  C+'/mandates/'+m+'/members/'+other+'/profile-photo',
  C+'/mandates/'+other+'/members/'+me+'/profile-photo',
  '/api/v1/companies/'+other+'/cipa/observations/'+obs+'/recommendation',
  C+'/observations/'+other+'/recommendation',
  C+'/observations/'+other+'/corrections/'+report+'/photos/before',
  C+'/meetings/'+other+'/attendance',
  C+'/meetings/'+other+'/minutes-publication/pdf']){
  const r=await a.h(req(path));
  assert.equal(r.status,403,path);
 }
 for(const [path,data] of [[C+'/mandates/'+m+'/inspection-schedules/'+other+'/submit',{baseVersion:1,location:'x',detail:'y'}],[C+'/mandates/'+m+'/work-actions/'+other+'/progress',{baseVersion:1,status:'in_progress',evidenceNote:''}],[C+'/mandates/'+other+'/inspection-schedules/'+sched+'/submit',{baseVersion:1,location:'x',detail:'y'}]])
  assert.equal((await a.h(req(path,{method:'PUT',data}))).status,403,path);
 // A meeting the member does not validate, a share the member does not manage, an unready profile.
 assert.equal((await setup({view:{canValidate:false}}).h(req(C+'/meetings/'+meeting+'/minutes'))).status,403);
 assert.equal((await setup({view:{canManageShare:false}}).h(req(C+'/meetings/'+meeting+'/minutes-publication/share',{method:'PUT',data:{baseVersion:1,shared:true,confirmedPrivacyReview:true}}))).status,403);
 assert.equal((await setup({view:{shared:false}}).h(req(C+'/meetings/'+meeting+'/minutes-publication/sign',{method:'POST',data:{revision:1,documentFingerprint:'a'.repeat(64),declarationVersion:'cipa-minutes-agreement-v1',confirmed:true}}))).status,403);
 assert.equal((await setup({view:{ready:false}}).h(req(C+'/observations/'+obs+'/recommendation'))).status,403);
 assert.equal((await setup({view:{scheduled:false}}).h(req(C+'/observations/'+obs+'/corrections/'+report+'/photos'))).status,403);
 assert.ok(a.calls.every(tx=>tx.length===1));
});

test('writes stay off without the switch and closed requests never reach the database',async()=>{
 const a=setup({allowWrite:false});
 assert.equal((await a.h(req(C+'/mandates/'+m+'/inspection-schedules/'+sched+'/submit',{method:'PUT',data:{baseVersion:1,location:'x',detail:'y'}}))).status,503);
 assert.equal((await a.h(req(C+'/observations/'+obs+'/recommendation/ack',{method:'POST',data:{reviewId:obs}}))).status,503);
 assert.equal((await a.h(req(C+'/observations/'+obs+'/recommendation'))).status,200);
 const b=setup();
 assert.equal((await b.h(req(C+'/observations/'+obs+'/recommendation',{method:'POST',data:{}}))).status,405);
 assert.equal((await b.h(new Request(origin+C+'/observations/'+obs+'/recommendation?x=1',{headers:{authorization:'Bearer qa.qa.qa'}}))).status,403);
 assert.equal((await b.h(new Request('https://other.example'+C+'/observations/'+obs+'/recommendation',{headers:{authorization:'Bearer qa.qa.qa'}}))).status,403);
 assert.equal((await b.h(new Request(origin+C+'/observations/'+obs+'/recommendation',{headers:{authorization:'Bearer qa.qa.qa',origin:'https://evil.example'}}))).status,403);
 assert.equal((await b.h(req(C+'/observations/'+obs+'/recommendation',{token:'bad.bad.bad'}))).status,401);
 assert.equal(b.calls.length,0);
});

test('a correction photo comes back as checked image bytes',async()=>{
 const a=setup();
 const r=await a.h(req(C+'/observations/'+obs+'/corrections/'+report+'/photos/before'));
 assert.equal(r.status,200);assert.equal(r.headers.get('content-type'),'image/jpeg');
 assert.equal(r.headers.get('x-content-sha256'),createHash('sha256').update(jpeg).digest('hex'));
 assert.equal(r.headers.get('cache-control'),'private, no-store');
 assert.deepEqual(Buffer.from(await r.arrayBuffer()),jpeg);
});
