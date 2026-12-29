import test from 'node:test';
import assert from 'node:assert/strict';
import {createIdentityRoutes,createProductionIdentityCandidate} from './identity-runtime.mjs';
import {APP,BRANCH,AUTH_BASE,ORIGIN,EPOCH} from './config.mjs';

const token='fixture.header.signature',company='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa';
const profile={ok:true,account:'staff-fixture',name:'QA',role:'admin',globalLegacyAccess:true,legacyUserId:'qa-user',requiresCompanyAssignment:false,companies:[{id:company,name:'QA',role:'auditar_admin',legacyId:'qa-company'}]};
const profiles={
 'staff-fixture':profile,
 'client-fixture':{ok:true,protocol:'client-panel-v1',profile:{role:'cliente',name:'QA client'},companies:[]},
 'cipa-fixture':{ok:true,protocol:'cipa-member-v2',memberOnly:true,profile:{memberId:'qa-member'}}
};
function make({limited=false,unknown=false}={}){
 const calls=[];
 const auth={login:async(email,pw)=>{calls.push('login');return pw==='fixture'&&!unknown?{subject:email.split('@')[0],token}:null;},
  verify:async(t)=>{calls.push('verify');if(t!==token)throw Error('bad');return make.subject;}};
 const transaction=async(subject,callback)=>callback(async sql=>{
  calls.push(sql);const p=profiles[subject];
  if(!p||sql.includes('device_session')&&subject!=='staff-fixture'||sql.includes('client_panel_catalog')&&subject!=='client-fixture'||sql.includes('cipa_member_portal')&&subject!=='cipa-fixture')throw Object.assign(Error('denied'),{code:'42501'});
  return {rows:[{result:sql.includes('account_status')?{registered:true,active:true,role:'admin'}:p}]};
 });
 const limitLogin=async()=>{calls.push('limit');return !limited;};
 const handle=createIdentityRoutes({auth,transaction,limitLogin,syncEpoch:EPOCH,origin:ORIGIN});
 const login=(path,subject,pw='fixture',extra={})=>{make.subject=subject;return handle(new Request(ORIGIN+path,{method:'POST',headers:{'content-type':'application/json',...extra},body:JSON.stringify({email:subject+'@example.invalid',password:pw})}));};
 const get=(path,subject,t=token)=>{make.subject=subject;return handle(new Request(ORIGIN+path,{headers:{authorization:'Bearer '+t}}));};
 return {handle,login,get,calls};
}
test('the original staff, client and CIPA login contracts are unchanged',async()=>{
 const {login,get}=make();
 const staff=await login('/api/v1/auth/device-login','staff-fixture');assert.equal(staff.status,200);
 const a=await staff.json();assert.equal(a.epoch,EPOCH);assert.equal(a.profile.account,'staff-fixture');assert.equal(a.token,token);
 assert.equal((await get('/api/v1/device/session','staff-fixture')).status,200);
 assert.equal((await get('/api/v1/sync/capabilities','staff-fixture')).status,200);
 const client=await login('/api/v1/panels/client/login','client-fixture');assert.equal(client.status,200);
 assert.equal((await client.json()).protocol,'client-panel-v1');
 const cipa=await login('/api/v1/cipa/member/login','cipa-fixture');assert.equal(cipa.status,200);
 assert.equal((await cipa.json()).protocol,'cipa-member-v2');
});
test('role crossover fails; anonymous, invalid tokens and rate-limited users remain denied',async()=>{
 const {login,get,handle}=make();
 assert.equal((await login('/api/v1/panels/client/login','staff-fixture')).status,403);
 assert.equal((await login('/api/v1/cipa/member/login','client-fixture')).status,403);
 assert.equal((await login('/api/v1/auth/device-login','cipa-fixture')).status,403);
 assert.equal((await get('/api/v1/device/session','staff-fixture','invalid.xyz.jwt')).status,401);
 assert.equal((await handle(new Request(ORIGIN+'/api/v1/device/session'))).status,401);
 assert.equal((await make({limited:true}).login('/api/v1/auth/device-login','staff-fixture')).status,429);
 assert.equal((await make({unknown:true}).login('/api/v1/auth/device-login','staff-fixture')).status,401);
});
test('sync writes, registration, customer records and AI/email remain closed before authentication',async()=>{
 const {handle,calls}=make();
 for(const path of ['/api/v1/device/companies','/api/v1/device/admin/company-directory','/api/v1/companies/'+company+'/sync/push','/api/v1/companies/'+company+'/sync/pull','/api/v1/panels/client/companies','/api/v1/cipa/member/dashboard','/api/v1/companies/'+company+'/ai/assistant','/api/v1/companies/'+company+'/reports/email']){
  assert.equal((await handle(new Request(ORIGIN+path))).status,503,path);
 }
 assert.equal(calls.length,0);
 assert.equal((await handle(new Request(ORIGIN+'/api/v1/auth/device-login'))).status,405);
 assert.equal((await handle(new Request(ORIGIN+'/api/v1/device/session?token=bad'))).status,400);
 assert.equal((await make().login('/api/v1/auth/device-login','staff-fixture','fixture',{origin:'https://other.example'})).status,403);
});
test('strict production private-candidate guards never start a pool for ambiguous settings',()=>{
 const env={FLY_APP_NAME:APP,SST_ENVIRONMENT:'producao',NEON_BRANCH_ID:BRANCH,SST_NATIVE_ENABLED:'false',
  SST_SYNC_EPOCH:EPOCH,SST_AUTH_BASE_URL:AUTH_BASE,SST_AUTH_JWKS_URL:AUTH_BASE+'/.well-known/jwks.json',SST_AUTH_ORIGIN:ORIGIN,
  SST_AUTH_ISSUER:new URL(AUTH_BASE).origin,SST_AUTH_AUDIENCE:new URL(AUTH_BASE).origin,SST_AUTH_ALGORITHMS:'EdDSA',
  SST_LOGIN_LIMIT_SECRET:'fixture-only-0000000000000000000000000000',SST_IDENTITY_PRIVATE_CANDIDATE:'true',
  SST_DATABASE_URL:'postgresql://auditar_sst_native_login:fixture@ep-shy-haze-bemmfxt1-pooler.c-9.us-east-2.aws.neon.tech/neondb'};
 class Pool{constructor(){throw Error('pool unexpectedly started');}}
 for(const change of [{SST_IDENTITY_PRIVATE_CANDIDATE:'false'},{SST_AUTH_ISSUER:'qa'},{SST_AUTH_AUDIENCE:'qa'},{SST_AUTH_ALGORITHMS:'RS256'},{SST_LOGIN_LIMIT_SECRET:''},{SST_NATIVE_ENABLED:'true'},{SST_DATABASE_URL:env.SST_DATABASE_URL.replace('ep-shy-haze-bemmfxt1','ep-divine-butterfly-bea0o7k0')}])
  assert.throws(()=>createProductionIdentityCandidate({env:{...env,...change},Pool}),e=>e.message!=='pool unexpectedly started');
});

test('CIPA staff paths stay closed by default and reach the CIPA stage only when it is configured',async()=>{
 const tail='/api/v1/cipa/staff/companies/'+company+'/overview';
 const closed=make();
 assert.equal((await closed.get(tail,'staff-fixture')).status,503);
 const seen=[];
 const handle=createIdentityRoutes({auth:{login:async()=>null,verify:async()=>'staff-fixture'},transaction:async()=>{throw Error('no db');},limitLogin:async()=>true,
  syncEpoch:EPOCH,origin:ORIGIN,cipaStaff:async request=>{seen.push(new URL(request.url).pathname);return Response.json({ok:true});}});
 assert.equal((await handle(new Request(ORIGIN+tail,{headers:{authorization:'Bearer '+token}}))).status,200);
 assert.deepEqual(seen,[tail]);
 // Other closed routes are unaffected and cross-origin is still refused first.
 assert.equal((await handle(new Request(ORIGIN+'/api/v1/companies/'+company+'/operational-drafts/apr/abcde',{headers:{authorization:'Bearer '+token}}))).status,503);
 assert.equal((await handle(new Request('https://other.example'+tail))).status,400);
 assert.equal(seen.length,1);
});

test('technical document paths stay closed by default and reach their stage only when configured',async()=>{
 const tail='/api/v1/technical-documents/companies/'+company+'/entries';
 const closed=make();
 assert.equal((await closed.get(tail+'?since=0','staff-fixture')).status,503);
 const seen=[];
 const handle=createIdentityRoutes({auth:{login:async()=>null,verify:async()=>'staff-fixture'},transaction:async()=>{throw Error('no db');},limitLogin:async()=>true,
  syncEpoch:EPOCH,origin:ORIGIN,technicalDocuments:async request=>{seen.push(new URL(request.url).pathname+new URL(request.url).search);return Response.json({ok:true});}});
 assert.equal((await handle(new Request(ORIGIN+tail+'?since=0',{headers:{authorization:'Bearer '+token}}))).status,200);
 assert.deepEqual(seen,[tail+'?since=0']);
 assert.equal((await handle(new Request(ORIGIN+'/api/v1/companies/'+company+'/operational-drafts/apr/abcde',{headers:{authorization:'Bearer '+token}}))).status,503);
 assert.equal((await handle(new Request('https://other.example'+tail))).status,400);
 assert.equal(seen.length,1);
});

test('technician legacy actions stay closed by default and reach their stage only when configured',async()=>{
 const tail='/api/v1/technician/legacy/agenda_tecnicos_v1';
 const closed=make();
 const post=(h,t='staff-fixture')=>h(new Request(ORIGIN+tail,{method:'POST',headers:{authorization:'Bearer '+token,'content-type':'application/json'},body:'{"operation":"list"}'}));
 make.subject='staff-fixture';
 assert.equal((await post(closed.handle)).status,503);
 const seen=[];
 const handle=createIdentityRoutes({auth:{login:async()=>null,verify:async()=>'staff-fixture'},transaction:async()=>{throw Error('no db');},limitLogin:async()=>true,
  syncEpoch:EPOCH,origin:ORIGIN,technicianLegacy:async request=>{seen.push(request.method+' '+new URL(request.url).pathname);return Response.json({ok:true});}});
 assert.equal((await post(handle)).status,200);
 assert.deepEqual(seen,['POST '+tail]);
 assert.equal((await handle(new Request('https://other.example'+tail,{method:'POST'}))).status,400);
 assert.equal(seen.length,1);
});

test('the app AI route stays closed by default and reaches its stage only when configured',async()=>{
 const tail='/api/v1/companies/'+company+'/ai/assistant';
 const closed=make();
 make.subject='staff-fixture';
 const post=h=>h(new Request(ORIGIN+tail,{method:'POST',headers:{authorization:'Bearer '+token,'content-type':'application/json'},body:'{"mode":"report_conclusion"}'}));
 assert.equal((await post(closed.handle)).status,503);
 const seen=[];
 const handle=createIdentityRoutes({auth:{login:async()=>null,verify:async()=>'staff-fixture'},transaction:async()=>{throw Error('no db');},limitLogin:async()=>true,
  syncEpoch:EPOCH,origin:ORIGIN,originalAi:async request=>{seen.push(request.method+' '+new URL(request.url).pathname);return Response.json({ok:true});}});
 assert.equal((await post(handle)).status,200);
 assert.deepEqual(seen,['POST '+tail]);
});

test('Minha CIPA member paths stay closed by default and reach their stage only when configured',async()=>{
 const dash='/api/v1/cipa/member/dashboard';
 const tail='/api/v1/companies/'+company+'/cipa/observations/'+company+'/recommendation';
 const closed=make();
 assert.equal((await closed.get(dash,'member-fixture')).status,503);
 assert.equal((await closed.get(tail,'member-fixture')).status,503);
 const seen=[];
 const handle=createIdentityRoutes({auth:{login:async()=>null,verify:async()=>'member-fixture'},transaction:async()=>{throw Error('no db');},limitLogin:async()=>true,
  syncEpoch:EPOCH,origin:ORIGIN,cipaMember:async request=>{seen.push(new URL(request.url).pathname);return Response.json({ok:true});}});
 for(const path of [dash,tail])assert.equal((await handle(new Request(ORIGIN+path,{headers:{authorization:'Bearer '+token}}))).status,200);
 assert.deepEqual(seen,[dash,tail]);
 // The member login keeps its own route; other closed routes are unaffected; cross-origin is refused first.
 assert.equal((await handle(new Request(ORIGIN+'/api/v1/companies/'+company+'/cipa/overview',{headers:{authorization:'Bearer '+token}}))).status,503);
 assert.equal((await handle(new Request('https://other.example'+dash))).status,400);
 assert.equal(seen.length,2);
});
