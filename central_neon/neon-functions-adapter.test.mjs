import test from 'node:test';
import assert from 'node:assert/strict';
import {createHmac} from 'node:crypto';
import {createNeonFunctionsAdapter,trustedNeonProxyIp} from './neon-functions-adapter.mjs';
const origin='https://qa.example';
const env={SST_NEON_FUNCTIONS_ENABLED:'true',SST_NATIVE_ENABLED:'true',SST_ENVIRONMENT:'homologacao',SST_NEON_FUNCTION_ORIGIN:origin,SST_DATABASE_URL:'postgresql://auditar_sst_native_login:qa@ep-divine-butterfly-bea0o7k0.c-9.us-east-2.aws.neon.tech/neondb',SST_PROXY_IP_SECRET:'x'.repeat(32)};
const req=(path,init)=>new Request(origin+path,init);
test('closed by default and rejects implicit owner credential',async()=>{
 const closed=createNeonFunctionsAdapter({env,Pool:class{constructor(){throw Error('unexpected');}}});
 assert.equal((await closed(req('/api/v1/device/session'))).status,503);
 assert.equal((await (await closed(req('/api/health'))).json()).apiEnabled,false);
 const denied=createNeonFunctionsAdapter({env:{...env,SST_DATABASE_URL:undefined,DATABASE_URL:env.SST_DATABASE_URL},releaseEnabled:true,Pool:class{constructor(){throw Error('unexpected');}}});
 assert.equal((await denied(req('/api/v1/device/session'))).status,503);
});
test('uses the existing runtime only after preflight, preserves scope and blocks paused routes',async()=>{
 let calls=0,checks=0;
 class Pool{async end(){}}
 const handler=createNeonFunctionsAdapter({env,Pool,releaseEnabled:true,preflight:async()=>{checks++;return {ok:true};},makeRuntime:options=>async r=>{calls++;assert.equal(options.env.SST_MANAGEMENT_DRAFT,'false');assert.equal(options.extractPdf,null);return Response.json({ok:true,path:new URL(r.url).pathname});}});
 assert.equal((await handler(req('/api/v1/cipa/staff'))).status,404);
 assert.equal((await handler(req('/api/v1/auth/device-login',{method:'POST'}))).status,403);
 assert.equal((await handler(new Request('https://wrong.example/api/v1/device/session'))).status,403);
 assert.equal((await handler(req('/api/v1/device/session'))).status,200);
 assert.equal((await handler(req('/api/v1/device/session'))).status,200);
 assert.equal(checks,1);assert.equal(calls,2);
});
test('proxy signature verifies IP, time and exact route, rejects unsigned forwarded IP',()=>{
 const path='/api/v1/auth/device-login',at=String(Date.now()),ip='192.0.2.5';
 const sig=createHmac('sha256',env.SST_PROXY_IP_SECRET).update(['POST',path,'',ip,at].join('\n')).digest('hex');
 const h={'x-sst-proxy-ip':ip,'x-sst-proxy-time':at,'x-sst-proxy-signature':sig};
 const r=req(path,{method:'POST',headers:h});
 assert.equal(trustedNeonProxyIp(r,env.SST_PROXY_IP_SECRET),ip);
 assert.equal(trustedNeonProxyIp(r,env.SST_PROXY_IP_SECRET,Number(at)+16000),null);
 assert.equal(trustedNeonProxyIp(req('/api/v1/panels/client/login',{method:'POST',headers:h}),env.SST_PROXY_IP_SECRET),null);
 assert.equal(trustedNeonProxyIp(req(path,{method:'POST',headers:{'x-forwarded-for':ip}}),env.SST_PROXY_IP_SECRET),null);
});
