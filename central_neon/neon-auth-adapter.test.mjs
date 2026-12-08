import test from 'node:test';
import assert from 'node:assert/strict';
import {createNeonAuthAdapter} from './neon-auth-adapter.mjs';
import {createNativeRuntime} from './native-runtime.mjs';
const base='https://auth.example/neondb/auth',token='qa.qa.qa';
function fixture(fetcher,subject='qa'){
 const config={baseUrl:base,jwksUrl:base+'/.well-known/jwks.json',issuer:base,audience:base,
  algorithms:['EdDSA'],origin:'https://central.example',
  jose:{createRemoteJWKSet:u=>{assert.equal(u.href,base+'/.well-known/jwks.json');return 'keys';},
   jwtVerify:async(t,k,o)=>{
    assert.equal(k,'keys');assert.equal(o.issuer,base);assert.equal(o.audience,base);
    assert.deepEqual(o.algorithms,['EdDSA']);assert.deepEqual(o.requiredClaims,['sub','exp','iat']);
    if(t!==token)throw Error('bad signature');
    return {payload:{sub:subject,role:'authenticated',iat:1,exp:Math.floor(Date.now()/1000)+600}};
   }},fetcher};
 return createNeonAuthAdapter(config);
}
test('login extracts JWT, verifies subject and does not return cookie',async()=>{
 const a=fixture(async(u,init)=>{
  assert.equal(u.href,base+'/sign-in/email');assert.equal(init.redirect,'error');
  assert.equal(JSON.parse(init.body).rememberMe,false);
  return Response.json({user:{id:'qa'},session:{access_token:token}});
 });
 assert.deepEqual(await a.login('qa@example.com','test'),{subject:'qa',token});
 await assert.rejects(a.verify('bad.bad.bad'));
});
test('opaque session uses provider token endpoint with only secure cookie',async()=>{
 let n=0;
 const a=fixture(async(u,init)=>{
  if(++n===1){const h=new Headers();h.append('set-cookie','__Secure-neon-auth.session_token=opaque; Secure; HttpOnly');h.append('set-cookie','unrelated=value; Secure');
   return Response.json({user:{id:'qa'},token:'opaque'},{headers:h});}
  assert.equal(u.href,base+'/token');assert.equal(init.headers.Cookie,'__Secure-neon-auth.session_token=opaque');
  return Response.json({token});
 });
 assert.deepEqual(await a.login('qa@example.com','test'),{subject:'qa',token});assert.equal(n,2);
});
test('account mismatch, rejected login and disabled runtime',async()=>{
 const a=fixture(async()=>Response.json({user:{id:'other'},session:{access_token:token}}));
 assert.equal(await a.login('qa@example.com','test'),null);
 const b=fixture(async()=>new Response('',{status:401}));
 assert.equal(await b.login('qa@example.com','test'),null);
 assert.throws(()=>createNativeRuntime({env:{}}),/disabled/);
 assert.throws(()=>createNativeRuntime({env:{SST_NATIVE_ENABLED:'true',SST_ENVIRONMENT:'production'}}),/disabled/);
});
