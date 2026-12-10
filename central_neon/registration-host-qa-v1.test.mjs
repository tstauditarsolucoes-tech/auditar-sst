import test from 'node:test';
import assert from 'node:assert/strict';
import {registrationQaOptions,registrationQaRoute,createRegistrationQaHandler,registrationQaPreflight} from './registration-host-qa-v1.mjs';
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

test('preflight connects only with the restricted isolated role and reads metadata',async()=>{
 let queries=[],released=0,ended=0,connections=0;
 class Pool{
  constructor(options){assert.equal(options.user,'auditar_sst_native_login');assert.equal(options.ssl.rejectUnauthorized,true);}
  async connect(){connections++;return {query:async sql=>{queries.push(sql);return {rows:[{restricted:true,granted:false}]};},release:()=>released++};}
  async end(){ended++;}
 }
 const closed=await registrationQaPreflight({...env,SST_REGISTRATION_DB_CHECK_QA:'false'},Pool);
 assert.deepEqual(closed,{connected:false,grantsReady:false});
 assert.equal(connections,0);
 const status=await registrationQaPreflight({...env,SST_REGISTRATION_HOST_QA:'false',SST_REGISTRATION_DB_CHECK_QA:'true'},Pool);
 assert.deepEqual(status,{connected:true,grantsReady:false});
 assert.equal(queries[0],'BEGIN READ ONLY');
 assert.equal(queries[1],'SET LOCAL ROLE auditar_sst_api');
 assert.ok(queries[3].includes('has_function_privilege'));
 assert.equal(released,1);assert.equal(ended,1);
 const wrong=await registrationQaPreflight({...env,NEON_BRANCH_ID:'br-solitary-poetry-be269aeb',SST_REGISTRATION_DB_CHECK_QA:'true'},Pool);
 assert.deepEqual(wrong,{connected:false,grantsReady:false});
 assert.equal(connections,1);
});
