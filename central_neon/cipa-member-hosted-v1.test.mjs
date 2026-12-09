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
