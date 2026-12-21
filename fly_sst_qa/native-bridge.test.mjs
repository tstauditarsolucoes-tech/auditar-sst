import {test} from 'node:test';
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {createPrivateHttpBridge,createNativePrivateCandidate,privateQaConfig,startLoopback} from './native-bridge.mjs';
const company='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa',other='bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb';
const epoch='sst-homologacao-20261207',origin='https://auditar-sst-qa.fly.dev';
const authBase='https://ep-divine-butterfly-bea0o7k0.neonauth.c-9.us-east-2.aws.neon.tech/neondb/auth';
const env={
 SST_ENVIRONMENT:'homologacao',SST_NATIVE_ENABLED:'false',NEON_BRANCH_ID:'br-noisy-mode-bess53yc',SST_FLY_PRIVATE_NATIVE_QA:'true',
 SST_DATABASE_URL:'postgresql://auditar_sst_native_login:synthetic@ep-divine-butterfly-bea0o7k0-pooler.c-9.us-east-2.aws.neon.tech/neondb',
 SST_AUTH_BASE_URL:authBase,SST_AUTH_JWKS_URL:authBase+'/.well-known/jwks.json',SST_AUTH_ORIGIN:origin,
 SST_AUTH_ISSUER:'synthetic.fixture',SST_AUTH_AUDIENCE:'synthetic.fixture',SST_AUTH_ALGORITHMS:'EdDSA',
 SST_LOGIN_LIMIT_SECRET:'synthetic-only-not-real-qa-secret-123456789',SST_SYNC_EPOCH:epoch,
};
async function usingServer(server,fn){const port=await startLoopback(server);try{return await fn('http://127.0.0.1:'+port);}finally{await new Promise(r=>server.close(r));}}
test('private configuration is explicit, branch-pinned, TLS verified and sensitive feature flags closed',()=>{
 const {options,runtimeEnv}=privateQaConfig({...env,SST_WEB_SYNC_QA:'true',SST_R2_MEDIA_HTTP_QA:'true',SST_ORIGINAL_REPORT_EMAIL_QA:'true',SST_ORIGINAL_AI_QA:'true'});
 assert.equal(options.ssl.rejectUnauthorized,true);
 for(const key of ['SST_WEB_SYNC_QA','SST_R2_MEDIA_HTTP_QA','SST_ORIGINAL_REPORT_EMAIL_QA','SST_ORIGINAL_AI_QA'])assert.equal(runtimeEnv[key],'false');
 for(const altered of [{SST_FLY_PRIVATE_NATIVE_QA:'false'},{SST_ENVIRONMENT:'production'},{SST_NATIVE_ENABLED:'true'},{NEON_BRANCH_ID:'wrong'},{SST_AUTH_BASE_URL:'https://other.example/auth'},{SST_AUTH_ORIGIN:'https://auditar-sst.vercel.app'},{SST_AUTH_AUDIENCE:''},{SST_DATABASE_URL:env.SST_DATABASE_URL.replace('auditar_sst_native_login','owner')}])assert.throws(()=>privateQaConfig({...env,...altered}));
});
test('HTTP adapter retains canonical origin, query, exact JSON and binary payloads; strips spoofed proxy headers',async()=>{
 const bytes=Buffer.from([0,3,23,255,98]);const calls=[];
 const handle=async req=>{const payload=req.body?Buffer.from(await req.arrayBuffer()):null;calls.push({url:req.url,method:req.method,h:req.headers,bytes:payload});if(!payload)return new Response(bytes,{headers:{'content-type':'application/octet-stream','x-content-sha256':createHash('sha256').update(bytes).digest('hex'),'set-cookie':'never=expose'}});return Response.json({ok:true},{headers:{'cache-control':'public'}});};
 const server=createPrivateHttpBridge(handle);
 await usingServer(server,async base=>{
  assert.equal(server.address().address,'127.0.0.1');
  const r=await fetch(base+'/api/v1/test?epoch=abc&x=1',{headers:{'fly-client-ip':'1.2.3.4','x-forwarded-for':'2.3.4.5','authorization':'Bearer qa.qa.qa'}});
  assert.equal(r.status,200);assert.deepEqual(Buffer.from(await r.arrayBuffer()),bytes);assert.equal(r.headers.get('set-cookie'),null);assert.equal(r.headers.get('cache-control'),'private, no-store');
  assert.equal(calls[0].url,origin+'/api/v1/test?epoch=abc&x=1');assert.equal(calls[0].h.get('fly-client-ip'),null);assert.equal(calls[0].h.get('x-forwarded-for'),null);
  const raw='{"second":2, "first":1}';const p=await fetch(base+'/api/v1/test',{method:'POST',headers:{'content-type':'application/json',origin},body:raw});assert.equal(p.status,200);assert.equal(calls[1].bytes.toString(),raw);
  const b=await fetch(base+'/api/v1/test',{method:'PUT',headers:{'content-type':'application/octet-stream'},body:bytes});assert.equal(b.status,200);assert.deepEqual(calls[2].bytes,bytes);
  assert.equal((await fetch(base+'/api/v1/test',{headers:{origin:'https://untrusted.example'}})).status,400);
  assert.equal((await fetch(base+'/api/v1/evil%2fpath')).status,404);assert.equal((await fetch(base+'/api/health')).status,404);
  const head=await fetch(base+'/api/v1/test',{method:'OPTIONS'});assert.equal(head.status,405);
 });
});
test('oversized and compressed requests fail before original runtime; unknown routes remain closed',async()=>{
 let calls=0;const server=createPrivateHttpBridge(async()=>{calls++;return null},{maxBody:8});
 await usingServer(server,async base=>{
  assert.equal((await fetch(base+'/api/v1/test',{method:'POST',body:'123456789'})).status,413);
  assert.equal((await fetch(base+'/api/v1/test',{method:'POST',headers:{'content-encoding':'gzip'},body:'1'})).status,415);
  assert.equal(calls,0);assert.equal((await fetch(base+'/api/v1/unknown')).status,404);assert.equal(calls,1);
 });
});
test('actual SST runtime over private HTTP: login, authorization, sync raw contract and disabled channels',async()=>{
 const calls=[],token='qa.qa.qa',subject='synthetic-staff';
 class Pool {
  constructor(options){assert.equal(options.user,'auditar_sst_native_login');}
  async connect(){let current='';return{query:async(sql,args=[])=>{
   if(sql.includes('set_config'))current=args[0];
   calls.push({sql,args,subject:current});
   let result;if(sql.includes('native_login_allow_v1'))return{rows:[{allowed:true}]};
   if(sql.includes('device_session'))result={ok:true,account:subject,name:'QA',role:'tecnico',globalLegacyAccess:false,companies:[{id:company,role:'technician'}]};
   else if(sql.includes('device_sync_pull'))result={ok:true,changes:[],version:0,nextSinceVersion:0,hasMore:false};
   else if(sql.includes('device_sync_push'))result={ok:true,accepted:1};
   else if(sql.includes('panel_session_v1'))result={ok:true,role:'tecnico'};
   else if(sql.includes('portal_overview'))result={ok:true,synthetic:true};
   else if(sql.includes('auditar_sst.')&&!sql.includes('set_config'))throw Error('unexpected SQL');
   return{rows:[{result}]};
  },release(){}};}
  async end(){}
 }
 const jose={createRemoteJWKSet:()=>({}),jwtVerify:async t=>{if(t!==token)throw Error('invalid');return{payload:{sub:subject,role:'authenticated',iat:1,exp:Math.floor(Date.now()/1000)+600}};}};
 let loginCalls=0;
 const {server,close}=createNativePrivateCandidate({env,Pool,jose,fetcher:async(u,i)=>{loginCalls++;assert.equal(u.href,authBase+'/sign-in/email');assert.equal(i.headers.Origin,origin);return Response.json({user:{id:subject},session:{access_token:token}});}});
 try{await usingServer(server,async base=>{
  const headers={authorization:'Bearer '+token};
  const login=await fetch(base+'/api/v1/auth/device-login',{method:'POST',headers:{'content-type':'application/json'},body:JSON.stringify({email:'qa@example.invalid',password:'synthetic'})});assert.equal(login.status,200);assert.equal((await login.json()).token,token);assert.equal(loginCalls,1);
  assert.equal((await fetch(base+'/api/v1/device/session')).status,401);assert.equal((await fetch(base+'/api/v1/device/session',{headers:{authorization:'Bearer bad.bad.bad'}})).status,401);
  assert.equal((await fetch(base+'/api/v1/device/session',{headers})).status,200);
  assert.equal((await fetch(base+'/api/v1/panels/companies/'+company+'/overview',{headers})).status,200);
  assert.equal((await fetch(base+'/api/v1/companies/'+company+'/sync/pull?epoch='+epoch+'&sinceVersion=0&limit=100',{headers})).status,200);
  assert.equal((await fetch(base+'/api/v1/companies/'+other+'/sync/pull?epoch='+epoch+'&sinceVersion=0&limit=100',{headers})).status,403);
  const directory=base+'/api/v1/device/admin/company-directory';
  assert.equal((await fetch(directory)).status,401);
  assert.equal((await fetch(directory,{headers})).status,403);
  assert.equal((await fetch(base+'/api/v1/device/companies',{method:'POST',headers:{...headers,'content-type':'application/json'},body:'{}'})).status,403);
  assert.ok(!calls.some(c=>c.sql.includes('original_company_')));
  const raw=JSON.stringify({operation_id:other,deviceId:'qa-device',platform:'android',changes:[{table:'inspections',id:'qa-record',companyId:company,deleted:false,localVersion:1,baseServerVersion:0,payload:{desc:'QA'}}]},null,2);
  assert.equal((await fetch(base+'/api/v1/companies/'+company+'/sync/push?epoch='+epoch,{method:'POST',headers:{...headers,'content-type':'application/json'},body:raw})).status,200);
  assert.equal(calls.find(x=>x.sql.includes('device_sync_push')).args[4],createHash('sha256').update(raw).digest('hex'));
  for(const path of ['/api/v1/panels/client/companies','/api/v1/cipa/member/dashboard','/api/v1/operations/agenda','/api/v1/companies/'+company+'/operational-drafts/apr/'+other])assert.equal((await fetch(base+path)).status,401,path);
  for(const path of ['/api/v1/companies/'+company+'/ai/assistant','/api/v1/companies/'+company+'/reports/email'])assert.equal((await fetch(base+path,{method:'POST',headers:{'content-type':'application/json'},body:'{}'})).status,503,path);
  assert.equal((await fetch(base+'/api/v1/unknown')).status,404);
 });}finally{await close();}
});
