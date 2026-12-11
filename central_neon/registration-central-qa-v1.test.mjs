import test from 'node:test';
import assert from 'node:assert/strict';
import {createCentralRegistrationHandler,centralRegistrationRoute,checkCentralRegistrationGrants} from './registration-central-qa-v1.mjs';
import {createNeonFunctionsHandler} from './neon-functions-adapter-v1.mjs';
const origin='https://br-noisy-mode-bess53yc-auditarsst.compute.c-9.us-east-2.aws.neon.tech';
const env={NEON_BRANCH_ID:'br-noisy-mode-bess53yc',SST_ENVIRONMENT:'homologacao',SST_NATIVE_ENABLED:'true',SST_NEON_FUNCTIONS_ENABLED:'true',SST_CENTRAL_REGISTRATION_QA:'true',SST_DATABASE_URL:'postgresql://auditar_sst_native_login:synthetic@ep-divine-butterfly-bea0o7k0.c-9.us-east-2.aws.neon.tech/neondb',SST_LOGIN_LIMIT_SECRET:'synthetic-test-only-'.repeat(3),SST_SYNC_EPOCH:'sst-homologacao-20261208-v1'};
const req=(path,method='GET',headers={Authorization:'Bearer a.b.c'})=>new Request(origin+path,{method,headers});
const directory='/api/v1/device/admin/company-directory';
const login='/api/v1/auth/device-login';
const id='00000000-0000-4000-8000-000000000001';
test('central registration disabled by default, excludes raw prepare, status, and existing session',async()=>{
 let touched=0;
 const h=createCentralRegistrationHandler({env:{...env,SST_CENTRAL_REGISTRATION_QA:'false'},Pool:class{constructor(){touched++;}},makeAuth:()=>{touched++;}});
 assert.equal((await h(req(directory))).status,404);
 for(const r of [req('/api/v1/device/session'),req('/api/v1/device/admin/technicians','POST'),req(directory+'/'+id+'/status','PUT'),req('/api/v1/companies/'+id+'/sync/push','POST')]){
  assert.equal(centralRegistrationRoute(r),404);
  assert.equal(await h(r),null);
 }
 assert.equal(touched,0);
});
test('central registration refuses other environments, origin, methods and login without independent opt-in',async()=>{
 let touched=0;
 const opts={Pool:class{constructor(){touched++;}},makeAuth:()=>{touched++;}};
 for(const changes of [{NEON_BRANCH_ID:'other'},{VERCEL_ENV:'production'},{SST_NATIVE_ENABLED:'false'},{SST_ENVIRONMENT:'production'}]){
  assert.equal((await createCentralRegistrationHandler({...opts,env:{...env,...changes}})(req(directory))).status,503);
 }
 const h=createCentralRegistrationHandler({...opts,env});
 assert.equal((await h(req(directory,'POST'))).status,405);
 assert.equal((await h(req(directory,'GET',{Origin:'https://other.invalid'}))).status,403);
 assert.equal((await h(req(login,'POST',{}))).status,503);
 assert.equal(touched,0);
});
test('bad JWT rejected before database and missing grants fail closed',async()=>{
 let touched=0,closed=0;
 const options={env,Pool:class{constructor(){touched++;}async end(){closed++;}},makeDatabase:()=>({transaction:async()=>{}}),preflight:async()=>({ok:true}),makeRouter:()=>{throw Error('unexpected');}};
 const h=createCentralRegistrationHandler({...options,makeAuth:()=>({verify:async()=>{throw Error('bad JWT');}})});
 assert.equal((await h(req(directory))).status,401);
 assert.equal(touched,0);
 const h2=createCentralRegistrationHandler({...options,makeAuth:()=>({verify:async()=> 'qa'}),checkGrants:async()=>false});
 assert.equal((await h2(req(directory))).status,503);
 assert.equal(touched,1);assert.equal(closed,1);
});
test('uses existing central restricted role and TLS, only after preflight and grants',async()=>{
 let closed=0,calls=0;
 const h=createCentralRegistrationHandler({env,Pool:class{constructor(opts){assert.equal(opts.user,'auditar_sst_native_login');assert.equal(opts.ssl.rejectUnauthorized,true);assert.equal(opts.host,'ep-divine-butterfly-bea0o7k0.c-9.us-east-2.aws.neon.tech');}async end(){closed++;}},
 makeAuth:()=>({verify:async()=> 'qa',login:async()=>{}}),preflight:async()=>({ok:true}),makeDatabase:()=>({transaction:async()=>{}}),checkGrants:async()=>true,
 makeRouter:opts=>async r=>{calls++;assert.equal(opts.allowRegistrationWrite,true);assert.equal(opts.allowCompanyCreate,true);assert.equal(opts.allowUserRead,true);return Response.json({ok:true});}});
 assert.equal((await h(req(directory+'?limit=20'))).status,200);
 assert.deepEqual([calls,closed],[1,1]);
});
test('login opt-in retains existing durable limiter and ignores forwarding headers',async()=>{
 let closed=0,limited=0;
 const h=createCentralRegistrationHandler({env:{...env,SST_CENTRAL_REGISTRATION_LOGIN_QA:'true'},Pool:class{async end(){closed++;}},makeAuth:()=>({verify:async()=> 'qa',login:async()=>{}}),preflight:async()=>({ok:true}),checkGrants:async()=>true,
 makeDatabase:()=>({transaction:async(s,fn)=>fn(async(sql,args)=>{limited++;assert.equal(s,'');assert.match(sql,/native_login_allow_v1/);assert.equal(args.length,2);return {rows:[{allowed:false}]};})}),
 makeRouter:opts=>async request=>{assert.equal(await opts.limitLogin({request,email:'qa@example.invalid'}),false);return new Response(null,{status:429});}});
 assert.equal((await h(req(login,'POST',{'x-forwarded-for':'1.2.3.4'}))).status,429);
 assert.deepEqual([limited,closed],[1,1]);
});
test('grant metadata failures close routes; central adapter default leaves existing behavior',async()=>{
 assert.equal(await checkCentralRegistrationGrants(async(s,fn)=>fn(async()=>({rows:[{ready:false}]}))),false);
 assert.equal(await checkCentralRegistrationGrants(async()=>{throw Error('missing migration');}),false);
 const h=createNeonFunctionsHandler({env:{...env,SST_CENTRAL_REGISTRATION_QA:'false'},Pool:class{constructor(){throw Error('unexpected');}}});
 assert.equal((await h(req(directory))).status,404);
 assert.equal((await h(req(login,'POST'))).status,404);
 const r=await h(req('/api/health'));assert.equal(r.status,200);assert.equal((await r.json()).apiEnabled,false);
});
