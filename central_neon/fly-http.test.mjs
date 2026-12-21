import test from 'node:test';
import assert from 'node:assert/strict';
import http from 'node:http';
import {createFlyHttp} from './fly-http.mjs';
const host='auditar-sst-homologacao.fly.dev';
let seenIp,seenStatic;
const peers=new WeakMap();
const api=async request=>{
 const p=new URL(request.url).pathname;
 if(p==='/api/v1/boom')throw Error('boom');
 if(p!=='/api/v1/qa')return null;
 seenIp=peers.get(request);
 return new Response(new Uint8Array([255,216,1,255,217]),{headers:{'content-type':'image/jpeg','set-cookie':'a=b','x-internal':'z'}});
};
const statics=request=>{
 seenStatic=request;
 return new URL(request.url).pathname==='/'?new Response('site',{headers:{'content-type':'text/html; charset=utf-8','x-frame-options':'DENY'}}):null;
};
const handler=createFlyHttp({origin:`https://${host}`,health:()=>({ok:true,service:'auditar-sst'}),api,statics,peers,maxBody:64});
const server=http.createServer(handler);
await new Promise(r=>server.listen(0,'127.0.0.1',r));
test.after(()=>server.close());
function send(path,{method='GET',headers={},body}={}){
 const all=Object.fromEntries(Object.entries({host,'x-forwarded-proto':'https',...headers,...(body?{'content-length':Buffer.byteLength(body)}:{})}).filter(([,v])=>v!==undefined));
 return new Promise((resolve,reject)=>{
  const req=http.request({host:'127.0.0.1',port:server.address().port,path,method,headers:all},res=>{
   const chunks=[];res.on('data',c=>chunks.push(c));res.on('end',()=>resolve({status:res.statusCode,headers:res.headers,body:Buffer.concat(chunks)}));
  });
  req.on('error',reject);req.end(body);
 });
}
test('health answers without Host, API needs Fly-Client-IP, statics get HSTS',async()=>{
 const health=await send('/api/health',{headers:{host:'10.0.0.5:8080','x-forwarded-proto':undefined}});
 assert.equal(health.status,200);assert.deepEqual(JSON.parse(health.body),{ok:true,service:'auditar-sst'});
 assert.equal(health.headers['cache-control'],'no-store');
 const ok=await send('/api/v1/qa',{headers:{'fly-client-ip':'203.0.113.7'}});
 assert.equal(ok.status,200);assert.deepEqual([...ok.body],[255,216,1,255,217]);assert.equal(ok.headers['content-type'],'image/jpeg');
 assert.equal(ok.headers['cache-control'],'private, no-store');assert.equal(ok.headers['set-cookie'],undefined);assert.equal(ok.headers['x-internal'],undefined);
 assert.equal(ok.headers['strict-transport-security'],'max-age=31536000');
 assert.equal(seenIp,'203.0.113.7');
 await send('/api/v1/qa',{headers:{'fly-client-ip':'2001:db8::1','x-forwarded-for':'198.51.100.1'}});assert.equal(seenIp,'2001:db8::1');
 assert.equal((await send('/api/v1/qa',{headers:{'x-forwarded-for':'198.51.100.1'}})).status,400);
 assert.equal((await send('/api/v1/qa',{headers:{'fly-client-ip':'nao-e-ip'}})).status,400);
 assert.equal((await send('/api/v1/qa',{headers:{'fly-client-ip':'203.0.113.7','x-forwarded-proto':'http'}})).status,400);
 assert.equal((await send('/api/v1/qa',{headers:{'fly-client-ip':'203.0.113.7',host:'outro.fly.dev'}})).status,400);
 assert.equal((await send('/api/v1/qa',{headers:{'fly-client-ip':'203.0.113.7',origin:'https://outro.example'}})).status,403);
 assert.equal((await send('/api/v1/qa',{method:'POST',body:'x'.repeat(65),headers:{'fly-client-ip':'203.0.113.7'}})).status,413);
 assert.equal((await send('/api/v1/boom',{headers:{'fly-client-ip':'203.0.113.7'}})).status,503);
 assert.equal((await send('/api/v1/outra',{headers:{'fly-client-ip':'203.0.113.7'}})).status,404);
 assert.equal((await send('/api/outra')).status,404);
 const site=await send('/',{headers:{cookie:'s=1',authorization:'Bearer x','if-none-match':'"abc"'}});
 assert.equal(site.status,200);assert.equal(site.body.toString(),'site');
 assert.equal(site.headers['strict-transport-security'],'max-age=31536000');assert.equal(site.headers['x-frame-options'],'DENY');
 assert.equal(seenStatic.headers.get('if-none-match'),'"abc"');assert.equal(seenStatic.headers.get('cookie'),null);assert.equal(seenStatic.headers.get('authorization'),null);
 assert.equal((await send('/nao-existe')).status,404);
 assert.equal((await send('/',{method:'POST',body:'x'})).status,405);
 assert.equal((await send('/',{headers:{'x-forwarded-proto':'http'}})).status,400);
});
