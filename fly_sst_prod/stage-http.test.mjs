import test from 'node:test';
import assert from 'node:assert/strict';
import http from 'node:http';
import {makeProductionServer} from './server.mjs';
import {createIdentityRoutes} from './identity-runtime.mjs';
import {createStageHttpHandler} from './stage-http.mjs';
import {ORIGIN,EPOCH} from './config.mjs';
const company='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaa1',other='bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbb2';
const token='fixture.token.signature',subject='fixture-tech';
const profile={ok:true,account:subject,name:'Fixture',role:'tecnico',companies:[{id:company,role:'technician',legacyId:'company-fixture'}]};
const goodHeaders={host:new URL(ORIGIN).host,'fly-client-ip':'192.0.2.10'};
async function within(probe,handle,run){
 const ips=new WeakMap();
 const server=makeProductionServer({probe,stage:createStageHttpHandler(req=>handle(req,ips),ips)});
 await new Promise(r=>server.listen(0,'127.0.0.1',r));
 const request=(path,{method='GET',headers={},body}={})=>new Promise((resolve,reject)=>{
  const req=http.request({host:'127.0.0.1',port:server.address().port,path,method,headers:{...goodHeaders,...headers,...(body?{'content-length':Buffer.byteLength(body)}:{})}},res=>{
   const chunks=[];res.on('data',c=>chunks.push(c));res.on('end',()=>resolve({status:res.statusCode,data:JSON.parse(Buffer.concat(chunks).toString()),headers:res.headers}));});req.on('error',reject);req.end(body);
 });
 try{await run(request);}finally{await new Promise(r=>server.close(r));}
}
test('public stage is fail-closed, no cross-origin or spoofed forwarding headers, exact raw body',async()=>{
 let calls=0;
 await within(async()=> 'ready',async(req,ips)=>{
  calls++;assert.equal(req.url,ORIGIN+'/api/v1/auth/device-login');assert.equal(ips.get(req),'192.0.2.10');
  assert.equal(req.headers.get('x-forwarded-for'),null);assert.equal(req.headers.get('fly-client-ip'),null);
  assert.equal(await req.text(),'{"password": "synthetic", "email":"test@example.invalid"}');
  return Response.json({ok:true});
 },async request=>{
  const h=await request('/api/health');assert.equal(h.data.apiEnabled,true);assert.equal(h.data.operational,false);assert.equal(h.data.stage,'identity_sync');
  assert.equal((await request('/api/v1/auth/device-login')).status,405);
  assert.equal((await request('/api/v1/device/session',{headers:{host:'wrong.example'}})).status,403);
  assert.equal((await request('/api/v1/device/session',{headers:{'fly-client-ip':'bad'}})).status,403);
  assert.equal((await request('/api/v1/device/session',{headers:{origin:'https://wrong.example'}})).status,403);
  assert.equal((await request('/api/v1/device%2fsession')).status,404);
  assert.equal((await request('/api/v1/device/admin/company-directory')).status,503);
  assert.equal((await request('/api/v1/auth/device-login',{method:'POST',headers:{'content-type':'application/json'},body:'x'.repeat(8193)})).status,413);
  const ok=await request('/api/v1/auth/device-login',{method:'POST',headers:{'content-type':'application/json','x-forwarded-for':'203.0.113.1'},body:'{"password": "synthetic", "email":"test@example.invalid"}'});
  assert.equal(ok.status,200);assert.equal(ok.headers['cache-control'],'private, no-store');assert.equal(calls,1);
 });
});
test('database failure blocks stage before processing',async()=>{
 await within(async()=> 'blocked',async()=>{throw Error('must not run')},async request=>{
  assert.equal((await request('/api/v1/device/session')).status,503);
  assert.equal((await request('/api/health')).status,503);
 });
});
test('stage mounts original scoped sync API but cannot enable registration, media or publication',async()=>{
 let calls=[];
 const handle=createIdentityRoutes({origin:ORIGIN,syncEpoch:EPOCH,allowSync:true,auth:{login:async()=>null,verify:async t=>{if(t!==token)throw Error();return subject;}},
  limitLogin:async()=>true,transaction:async(s,fn)=>fn(async(sql,args)=>{calls.push({sql,args});return{rows:[{result:sql.includes('device_session')?profile:sql.includes('device_sync_pull')?{ok:true,changes:[],version:0,nextSinceVersion:0,hasMore:false}:sql.includes('device_sync_push')?{ok:true,accepted:1}:null}]};})});
 await within(async()=> 'ready',handle,async request=>{
  const headers={authorization:'Bearer '+token};
  const route='/api/v1/companies/'+company+'/sync/';
  assert.equal((await request(route+'pull?epoch='+EPOCH+'&sinceVersion=0')).status,401);
  assert.equal((await request(route+'pull?epoch='+EPOCH+'&sinceVersion=0',{headers})).status,200);
  assert.equal((await request('/api/v1/companies/'+other+'/sync/pull?epoch='+EPOCH+'&sinceVersion=0',{headers})).status,403);
  assert.equal((await request(route+'pull?epoch=sst-old-epoch-12345&sinceVersion=0',{headers})).status,409);
  assert.equal((await request(route+'pull?epoch='+EPOCH+'&epoch='+EPOCH+'&sinceVersion=0',{headers})).status,400);
  assert.equal((await request(route+'publish-inspection',{method:'POST',headers,body:'{}'})).status,503);
  const body=JSON.stringify({operation_id:other,deviceId:'synthetic',platform:'web',changes:[{table:'inspections',id:'fixture',companyId:company,deleted:false,localVersion:1,baseServerVersion:0,payload:{title:'fixture'}}]});
  assert.equal((await request(route+'push?epoch='+EPOCH,{method:'POST',headers:{...headers,'content-type':'application/json'},body})).status,200);
  assert.equal(calls.filter(c=>c.sql.includes('device_sync_push')).length,1);
  assert.equal((await request('/api/v1/device/companies',{method:'POST',headers,body:'{}'})).status,503);
 });
});
