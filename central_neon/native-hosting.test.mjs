import test from 'node:test';
import assert from 'node:assert/strict';
import {createHostingHandler,postgresOptions} from './native-hosting.mjs';
test('disabled preview never creates pool, even with enabled env',async()=>{
 const handler=createHostingHandler({env:{VERCEL:'1',VERCEL_ENV:'preview',SST_NATIVE_ENABLED:'true',SST_ENVIRONMENT:'homologacao'},Pool:class{constructor(){throw Error('unexpected pool');}}});
 const res=await handler(new Request('https://example.test/api/v1/auth/device-login',{method:'POST'}));
 assert.equal(res.status,503);assert.equal((await res.json()).error,'homologation_disabled');
 const h=await handler(new Request('https://example.test/api/health'));
 assert.equal(h.status,200);assert.equal((await h.json()).nativeEnabled,false);
});
test('production blocked even if release flag and enabled env',async()=>{
 const handler=createHostingHandler({env:{VERCEL:'1',VERCEL_ENV:'production',SST_NATIVE_ENABLED:'true',SST_ENVIRONMENT:'homologacao'},releaseEnabled:true});
 assert.equal((await handler(new Request('https://example.test/api/v1/device/session'))).status,503);
});
test('strict database role, branch host and TLS configuration',()=>{
 const host='ep-divine-butterfly-bea0o7k0.c-9.us-east-2.aws.neon.tech';
 const value='postgresql://auditar_sst_native_login:qa-only@'+host+'/neondb?sslmode=disable';
 const p=postgresOptions(value);assert.equal(p.host,host);assert.equal(p.ssl.rejectUnauthorized,true);
 assert.throws(()=>postgresOptions(value.replace('auditar_sst_native_login','neondb_owner')));
 assert.throws(()=>postgresOptions(value.replace(host,'production.example')));
 assert.throws(()=>postgresOptions(value.replace('/neondb','/other')));
});
