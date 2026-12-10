import test from 'node:test';
import assert from 'node:assert/strict';
import {registrationQaOptions,registrationQaRoute,createRegistrationQaHandler} from './registration-host-qa-v1.mjs';
const origin='https://registration.example';
const env={NEON_BRANCH_ID:'br-nameless-hat-beir83ow',SST_ENVIRONMENT:'homologacao',SST_REGISTRATION_HOST_QA:'true',
 SST_DATABASE_URL:'postgresql://auditar_sst_native_login:synthetic@ep-ancient-wave-beqycn5y.c-9.us-east-2.aws.neon.tech/neondb',
 SST_REGISTRATION_QA_ORIGIN:origin};
test('dedicated host requires exact branch, least privilege role and verified TLS',()=>{
 const opts=registrationQaOptions(env);assert.equal(opts.user,'auditar_sst_native_login');assert.equal(opts.ssl.rejectUnauthorized,true);
 for(const e of [{NEON_BRANCH_ID:'br-solitary-poetry-be269aeb'},{SST_ENVIRONMENT:'production'},{VERCEL_ENV:'production'},{SST_REGISTRATION_HOST_QA:'false'},
 {SST_DATABASE_URL:env.SST_DATABASE_URL.replace('auditar_sst_native_login','neondb_owner')},
 {SST_DATABASE_URL:env.SST_DATABASE_URL.replace('ep-ancient-wave-beqycn5y','ep-divine-butterfly-bea0o7k0')}])assert.throws(()=>registrationQaOptions({...env,...e}));
});
test('host only routes registration and original login; unrelated writes are unavailable',async()=>{
 const req=(p,method='GET',extra={})=>new Request(origin+p,{method,...extra});
 const id='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
 assert.equal(registrationQaRoute(req('/api/v1/auth/device-login','POST')),200);
 assert.equal(registrationQaRoute(req('/api/v1/device/admin/technician-invites')),200);
 assert.equal(registrationQaRoute(req('/api/v1/device/admin/technician-invites/'+id,'POST')),200);
 assert.equal(registrationQaRoute(req('/api/v1/device/admin/technician-invites/'+id,'PUT')),405);
 for(const path of ['/api/v1/device/admin/technicians','/api/v1/companies/'+id+'/sync/push','/api/v1/companies/'+id+'/ai/assistant','/api/legacy','/api/v1/panel','/api/v1/cipa'])assert.equal(registrationQaRoute(req(path)),404);
 let pools=0;
 class Pool{constructor(){pools++;}}
 const closed=createRegistrationQaHandler({env:{...env,SST_REGISTRATION_HOST_QA:'false'},Pool});
 assert.equal((await closed(req('/api/v1/device/session'))).status,503);
 const handler=createRegistrationQaHandler({env,Pool});
 assert.equal((await handler(req('/api/legacy'))).status,404);
 assert.equal((await handler(req('/api/v1/device/session','POST'))).status,405);
 assert.equal((await handler(req('/api/v1/device/session','GET',{headers:{origin:'https://foreign.example'}}))).status,403);
 assert.equal(pools,0);
});
