import test from 'node:test';
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {createNativeRouter} from './native-router.mjs';
const c='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa',other='bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb',epoch='sst-homologacao-20261207';
const base='https://central.example';
function fixture(){
 let calls=[],limited=false,revoked=false;
 const handle=createNativeRouter({syncEpoch:epoch,
  verify:async t=>{if(t!=='qa.qa.qa')throw Error();return 'qa';},
  login:async()=>({token:'qa.qa.qa',subject:'qa'}),
  limitLogin:async()=>!limited,
  transaction:async(subject,fn)=>fn(async(sql,args)=>{
   calls.push({subject,sql,args});let result;
   if(sql.includes('device_session'))result={ok:true,account:subject,name:'QA',role:'tecnico',companies:revoked?[]:[{id:c,role:'technician'}]};
   else if(sql.includes('account_status'))result={registered:true,active:true,role:'tecnico'};
   else if(sql.includes('device_sync_pull'))result={ok:true,changes:[],version:0,nextSinceVersion:0,hasMore:false};
   else if(sql.includes('device_sync_push'))result={ok:true,accepted:1};
   else if(sql.includes('private_media_allowed'))result=false;
   else throw Error('unexpected SQL');
   return {rows:[{result}]};
  })});
 const req=(path,method='GET',body,token='qa.qa.qa')=>new Request(base+path,{method,headers:{authorization:'Bearer '+token,...(body===undefined?{}:{'content-type':'application/json'})},...(body===undefined?{}:{body:JSON.stringify(body)})});
 return {handle,req,calls,limit:()=>{limited=true;},revoke:()=>{revoked=true;}};
}
test('login, limiter, profile, capabilities and preserved legacy routes',async()=>{
 const f=fixture();
 assert.equal(await f.handle(f.req('/api/legacy')),null);
 assert.equal(await f.handle(f.req('/api/v1/companies/'+c+'/sync/publish-inspection','POST',{})),null);
 assert.equal((await f.handle(f.req('/api/v1/auth/device-login','POST',{email:'qa@example.com',password:'qa'}))).status,200);
 f.limit();assert.equal((await f.handle(f.req('/api/v1/auth/device-login','POST',{email:'qa@example.com',password:'qa'}))).status,429);
 assert.equal((await f.handle(f.req('/api/v1/device/session'))).status,200);
 assert.equal((await f.handle(f.req('/api/v1/sync/capabilities'))).status,200);
 assert.equal((await f.handle(f.req('/api/v1/device/session','GET',undefined,'bad.bad.bad'))).status,401);
});
test('sync scope, epoch, revocation, exact raw body hash and duplicate guard',async()=>{
 const f=fixture();
 const pull=id=>'/api/v1/companies/'+id+'/sync/pull?epoch='+epoch+'&sinceVersion=0&limit=100';
 assert.equal((await f.handle(f.req(pull(c)))).status,200);
 assert.equal((await f.handle(f.req(pull(other)))).status,403);
 assert.equal((await f.handle(f.req(pull(c).replace(epoch,'wrong')))).status,409);
 const push='/api/v1/companies/'+c+'/sync/push?epoch='+epoch;
 const change={table:'inspections',id:'qa',companyId:c,deleted:false,localVersion:1,baseServerVersion:0,payload:{area:'QA'}};
 const body={operation_id:other,deviceId:'qa',platform:'windows',changes:[change]};
 assert.equal((await f.handle(f.req(push,'POST',body))).status,200);
 const call=f.calls.find(x=>x.sql.includes('device_sync_push'));
 assert.equal(call.args[4],createHash('sha256').update(JSON.stringify(body)).digest('hex'));
 assert.equal((await f.handle(f.req(push,'POST',{...body,changes:[change,change]}))).status,400);
 f.revoke();assert.equal((await f.handle(f.req(pull(c)))).status,403);
});
test('media delegated to request-scoped PostgreSQL authorization',async()=>{
 const f=fixture();
 const p='/api/v1/companies/'+c+'/media/pdf/qa/'+other+'?epoch='+epoch;
 assert.equal((await f.handle(f.req(p))).status,403);
 assert.ok(f.calls.some(x=>x.sql.includes('private_media_allowed')&&x.subject==='qa'));
});
