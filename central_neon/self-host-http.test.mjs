import test from 'node:test';
import assert from 'node:assert/strict';
import {createServer,request} from 'node:http';
import {createSelfHostHttp,selfHostOrigin} from './self-host-http.mjs';
import {selfHostConfig} from './self-host-server.mjs';
test('configuration requires explicit homologation, TLS and restricted database',()=>{
 const env={SST_SELF_HOST_ENABLED:'true',SST_NATIVE_ENABLED:'true',SST_ENVIRONMENT:'homologacao',
 SST_AUTH_ORIGIN:'https://qa.example',SST_SELF_HOST_CERT_FILE:'/qa/cert',SST_SELF_HOST_KEY_FILE:'/qa/key',
 SST_DATABASE_URL:'postgresql://auditar_sst_native_login:qa@ep-divine-butterfly-bea0o7k0.c-9.us-east-2.aws.neon.tech/neondb'};
 assert.equal(selfHostConfig(env).host,'127.0.0.1');
 assert.equal(selfHostConfig(env).db.ssl.rejectUnauthorized,true);
 for(const patch of [{SST_ENVIRONMENT:'production'},{VERCEL:'1'},{SST_SELF_HOST_ENABLED:'false'},{SST_SELF_HOST_BIND:'0.0.0.0'},{SST_SELF_HOST_KEY_FILE:''}])assert.throws(()=>selfHostConfig({...env,...patch}));
 assert.throws(()=>selfHostOrigin('http://qa.example'));
});
test('HTTP bridge preserves API path and binary response, ignores spoofed IP, limits requests',async()=>{
 const peers=new WeakMap();let calls=0;
 const server=createServer(createSelfHostHttp({origin:'https://qa.example',peerAddresses:peers,maxBody:64,handler:async req=>{
  calls++;assert.equal(new URL(req.url).origin,'https://qa.example');
  assert.equal(peers.get(req),'127.0.0.1');
  assert.equal(req.headers.get('x-forwarded-for'),null);
  if(req.method==='POST')assert.equal(await req.text(),'{"qa":true}');
  return new Response(Uint8Array.from([255,216,1,255,217]),{headers:{'content-type':'application/octet-stream','x-content-sha256':'qa','set-cookie':'private=never'}});
 }}));
 await new Promise(resolve=>server.listen(0,'127.0.0.1',resolve));
 const send=(path,options={})=>new Promise((resolve,reject)=>{
  const req=request({host:'127.0.0.1',port:server.address().port,path,method:options.method??'GET',headers:{host:'qa.example',...options.headers}},res=>{
   const chunks=[];res.on('data',v=>chunks.push(v));res.on('end',()=>resolve({status:res.statusCode,headers:res.headers,body:Buffer.concat(chunks)}));
  });req.on('error',reject);req.end(options.body);
 });
 try{
  const r=await send('/api/v1/qa?x=1',{headers:{'x-forwarded-for':'198.51.100.1'}});
  assert.equal(r.status,200);assert.deepEqual([...r.body],[255,216,1,255,217]);assert.equal(r.headers['set-cookie'],undefined);assert.equal(r.headers['cache-control'],'private, no-store');
  assert.equal((await send('/api/v1/qa',{method:'POST',body:'{"qa":true}',headers:{'content-type':'application/json'}})).status,200);
  assert.equal((await send('/api/v1/qa',{headers:{host:'wrong.example'}})).status,400);
  assert.equal((await send('/api/v1/qa',{headers:{origin:'https://wrong.example'}})).status,403);
  assert.equal((await send('/other')).status,404);
  assert.equal((await send('/api/v1/qa',{method:'POST',body:'x'.repeat(65)})).status,413);
  assert.equal(calls,2);
 }finally{await new Promise(resolve=>server.close(resolve));}
});
