import test from 'node:test';
import assert from 'node:assert/strict';
import {createDeviceTransition} from './device-transition-v1.mjs';
const base='https://br-noisy-mode-bess53yc-auditarsst.compute.c-9.us-east-2.aws.neon.tech',company='00000000-0000-4000-8000-000000000001';
const env={NEON_BRANCH_ID:'br-noisy-mode-bess53yc',SST_ENVIRONMENT:'homologacao',SST_DEVICE_TRANSITION_QA:'true',SST_DEVICE_PULL_QA:'false',SST_ADMIN_QA_EMAIL:'admin@example.test',SST_LOGIN_LIMIT_SECRET:'x'.repeat(32),SST_SYNC_EPOCH:'sst-homologacao-20261208-v1',SST_DATABASE_URL:'postgresql://auditar_sst_native_login:qa@ep-divine-butterfly-bea0o7k0.c-9.us-east-2.aws.neon.tech/neondb'};
const req=(path,method='GET',token='a.b.c')=>new Request(base+path,{method,headers:{Authorization:'Bearer '+token}});
test('transition denies all writes, disabled pull, bad JWT and wrong environment before database',async()=>{
 let touched=0;const opts={Pool:class{constructor(){touched++}},makeAuth:()=>({verify:async()=>{throw Error()}}),preflight:async()=>{touched++;return {ok:true}}};
 const h=createDeviceTransition({...opts,env});
 assert.equal((await h(req('/api/v1/companies/'+company+'/sync/push','POST'))).status,503);
 assert.equal((await h(req('/api/v1/companies/'+company+'/sync/publish-inspection','POST'))).status,503);
 assert.equal((await h(req('/api/v1/companies/'+company+'/sync/pull'))).status,503);
 assert.equal((await h(req('/api/v1/sync/capabilities'))).status,401);
 assert.equal((await createDeviceTransition({...opts,env:{...env,NEON_BRANCH_ID:'other'}})(req('/api/v1/device/session'))).status,403);
 assert.equal(await createDeviceTransition({...opts,env:{...env,SST_DEVICE_TRANSITION_QA:'false'}})(req('/api/v1/device/session')),null);
 assert.equal(touched,0);
});
test('real protocol router mounted for profile, capability and optional pull, and pool closed',async()=>{
 let closed=0;const calls=[];
 const h=createDeviceTransition({env:{...env,SST_DEVICE_PULL_QA:'true'},Pool:class{async end(){closed++}},makeAuth:()=>({verify:async()=> 'qa',login:async()=>null}),preflight:async()=>({ok:true}),makeDatabase:()=>({transaction:async()=>{}}),makeRouter:opts=>async r=>{calls.push(new URL(r.url).pathname);assert.equal(opts.syncEpoch,env.SST_SYNC_EPOCH);return Response.json({ok:true})}});
 for(const path of ['/api/v1/device/session','/api/v1/sync/capabilities','/api/v1/companies/'+company+'/sync/pull?epoch='+env.SST_SYNC_EPOCH+'&sinceVersion=0'])assert.equal((await h(req(path))).status,200);
 assert.equal((await h(req('/api/v1/companies/'+company+'/sync/pull?epoch=x&epoch=y'))).status,400);
 assert.equal(closed,3);assert.equal(calls.length,3);
});
test('login restricts provider to approved account and uses durable shared limiter',async()=>{
 let auth=0,db=0,closed=0;const h=createDeviceTransition({env,Pool:class{async end(){closed++}},makeAuth:()=>({verify:async()=> 'qa',login:async()=>{auth++;return null}}),preflight:async()=>({ok:true}),makeDatabase:()=>({transaction:async(s,fn)=>fn(async(sql,args)=>{db++;assert.equal(s,'');assert.ok(sql.includes('native_login_allow_v1'));assert.ok(args.every(x=>/^[a-f0-9]{64}$/.test(x)));return {rows:[{allowed:true}]}})}),makeRouter:({limitLogin,login})=>async r=>{assert.equal(await limitLogin({request:r,email:'other@example.test'}),false);assert.equal(await login('other@example.test','password'),null);assert.equal(await limitLogin({request:r,email:env.SST_ADMIN_QA_EMAIL}),true);await login(env.SST_ADMIN_QA_EMAIL,'password');return Response.json({ok:true})}});
 assert.equal((await h(req('/api/v1/auth/device-login','POST'))).status,200);assert.deepEqual([auth,db,closed],[1,1,1]);
});
test('administrative native reads explicitly gated and use existing authorized panel router',async()=>{
 let closed=0,touched=0;const opts={Pool:class{async end(){closed++}},makeAuth:()=>({verify:async()=> 'qa'}),preflight:async()=>{touched++;return {ok:true}},makeDatabase:()=>({transaction:async()=>{}}),makePanel:({verify})=>async r=>{assert.equal(await verify('a.b.c'),'qa');return Response.json({ok:true,data:{}})}};
 const path='/api/v1/panels/admin/overview';
 assert.equal((await createDeviceTransition({...opts,env})(req(path))).status,503);assert.equal(touched,0);
 const h=createDeviceTransition({...opts,env:{...env,SST_DEVICE_ADMIN_READ_QA:'true'}});
 assert.equal((await h(req(path))).status,200);
 assert.equal((await h(req('/api/v1/panels/admin/supervision?days=30&limit=50'))).status,200);
 assert.equal((await h(req('/api/v1/panels/admin/supervision?days=30&days=90'))).status,400);
 assert.equal((await h(req(path,'GET','bad'))).status,401);
 assert.equal(closed,2);assert.equal(touched,2);
});

test('scoped hosted sync is delegated only for the configured QA company',async()=>{
 let touched=0;
 const h=createDeviceTransition({env:{...env,SST_SYNC_HOST_QA:'true',SST_SYNC_QA_COMPANY:company},Pool:class{constructor(){touched++;}},preflight:async()=>{touched++;return {ok:true}}});
 assert.equal(await h(req('/api/v1/companies/'+company+'/sync/push','POST')),null);
 assert.equal(await h(req('/api/v1/companies/'+company+'/sync/pull')),null);
 assert.equal((await h(req('/api/v1/companies/'+company+'/sync/publish-inspection','POST'))).status,503);
 assert.equal((await h(req('/api/v1/companies/bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb/sync/push','POST'))).status,503);
 assert.equal(touched,0);
});

test('native user directory is gated separately from panel and never allows writes',async()=>{
 let opened=0;
 const opts={Pool:class{constructor(){opened++}async end(){}},makeAuth:()=>({verify:async()=> 'qa'}),preflight:async()=>({ok:true}),makeDatabase:()=>({transaction:async()=>{}}),makeRouter:({allowUserRead})=>async()=>{assert.equal(allowUserRead,true);return Response.json({ok:true})}};
 const path='/api/v1/device/admin/users';
 assert.equal((await createDeviceTransition({...opts,env})(req(path))).status,503);
 const h=createDeviceTransition({...opts,env:{...env,SST_ORIGINAL_USER_READ_QA:'true'}});
 assert.equal((await h(req(path,'POST'))).status,405);
 assert.equal((await h(req(path+'?offset=0&offset=1'))).status,400);
 assert.equal(opened,0);
 assert.equal((await h(req(path+'?limit=10&offset=0'))).status,200);
 assert.equal(opened,1);
});


test('staff login is opt-in and still requires database eligibility',async()=>{
 let authCalls=[],checks=[];
 const h=createDeviceTransition({env:{...env,SST_DEVICE_STAFF_LOGIN_QA:'true'},Pool:class{async end(){}},makeAuth:()=>({verify:async()=> 'qa',login:async(email)=>{authCalls.push(email);return null}}),preflight:async()=>({ok:true}),makeDatabase:()=>({transaction:async(subject,fn)=>fn(async(sql,args)=>{assert.equal(subject,'');checks.push(sql);if(sql.includes('native_login_allow_v1'))return {rows:[{allowed:true}]};assert.ok(sql.includes('native_device_login_eligible_v1'));return {rows:[{allowed:args[0]==='eligible@example.test'}]};})}),makeRouter:({limitLogin,login})=>async r=>{
  for(const email of ['eligible@example.test','ineligible@example.test']){assert.equal(await limitLogin({request:r,email}),true);await login(email,'synthetic');}
  return Response.json({ok:true});
 }});
 assert.equal((await h(req('/api/v1/auth/device-login','POST'))).status,200);
 assert.deepEqual(authCalls,['eligible@example.test']);
 assert.equal(checks.length,4);
});
