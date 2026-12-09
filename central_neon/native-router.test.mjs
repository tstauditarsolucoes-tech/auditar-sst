import test from 'node:test';
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {createNativeRouter} from './native-router.mjs';
const c='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa',other='bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb',epoch='sst-homologacao-20261207';
const base='https://central.example';
function fixture({allowWebSync=false,allowCompanyCreate=false,allowUserRead=false,globalAdmin=false}={}){
 let calls=[],limited=false,revoked=false;
 const handle=createNativeRouter({syncEpoch:epoch,allowWebSync,allowCompanyCreate,allowUserRead,
  verify:async t=>{if(t!=='qa.qa.qa')throw Error();return 'qa';},
  login:async()=>({token:'qa.qa.qa',subject:'qa'}),
  limitLogin:async()=>!limited,
  transaction:async(subject,fn)=>fn(async(sql,args)=>{
   calls.push({subject,sql,args});let result;
   if(sql.includes('device_session'))result={ok:true,account:subject,name:'QA',role:globalAdmin?'admin':'tecnico',globalLegacyAccess:globalAdmin,companies:globalAdmin||revoked?[]:[{id:c,role:'technician'}]};
   else if(sql.includes('original_company_create_v2'))result={ok:true,created:true,company:{id:c,legacyId:args[0],name:args[1],cnpj:args[2],city:args[3],uf:args[4],role:'auditar_admin'}};
   else if(sql.includes('original_company_create_v1'))result={ok:true,created:true,company:{id:c,legacyId:args[0],name:args[1],cnpj:args[2],role:'auditar_admin'}};
   else if(sql.includes('admin_users'))result=[{id:c,name:'QA',active:false,role:'tecnico',legacy_active:true,all_companies:false,secret:'never returned'}];
   else if(sql.includes('account_status'))result={registered:true,active:true,role:'tecnico'};
   else if(sql.includes('device_sync_pull'))result={ok:true,changes:[],version:0,nextSinceVersion:0,hasMore:false};
   else if(sql.includes('device_sync_push'))result={ok:true,accepted:1};
   else if(sql.includes('publish_synced_inspection'))result={ok:true,status:'published',inspectionId:other,findings:1};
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
 assert.equal((await f.handle(f.req('/api/v1/companies/'+c+'/sync/publish-inspection','POST',{}))).status,409);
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

test('explicit publication, version validation, company scope and stable hash',async()=>{
 const f=fixture(),p='/api/v1/companies/'+c+'/sync/publish-inspection?epoch='+epoch;
 const body={operation_id:other,recordId:'qa-inspection',serverVersion:12,
  inspection:{title:'Vistoria QA',site:'Obra QA',inspectedAt:'2026-12-07T09:00:00-03:00'},
  findings:[{recordId:'qa-nc',serverVersion:13,title:'Proteção',description:'Adequar proteção',priority:'high'}]};
 assert.equal((await f.handle(f.req(p,'POST',body))).status,200);
 const call=f.calls.at(-1);
 assert.ok(call.sql.includes('publish_synced_inspection'));assert.equal(call.args[2],12);
 assert.equal(call.args[6],createHash('sha256').update('publish-inspection:'+c+':').update(JSON.stringify(body)).digest('hex'));
 await f.handle(f.req(p,'POST',body));assert.equal(f.calls.at(-1).args[6],call.args[6]);
 assert.equal((await f.handle(f.req(p,'POST',{...body,serverVersion:0}))).status,400);
 assert.equal((await f.handle(f.req(p,'POST',{...body,findings:[body.findings[0],body.findings[0]]}))).status,400);
 assert.equal((await f.handle(f.req(p.replace(c,other),'POST',body))).status,403);
 assert.equal((await f.handle(f.req(p.replace(epoch,'old'),'POST',body))).status,409);
 f.revoke();assert.equal((await f.handle(f.req(p,'POST',body))).status,403);
});

test('Web writes independently gated; all three platforms retain same record and operation identities',async()=>{
 const path='/api/v1/companies/'+c+'/sync/push?epoch='+epoch;
 const change={table:'inspections',id:'qa-same-record',companyId:c,deleted:false,localVersion:1,baseServerVersion:0,payload:{area:'QA'}};
 const body={operation_id:other,deviceId:'qa-browser',platform:'web',changes:[change]};
 const disabled=fixture();
 assert.equal((await disabled.handle(disabled.req(path,'POST',body))).status,400);
 assert.ok(!disabled.calls.some(x=>x.sql.includes('device_sync_push')));
 const enabled=fixture({allowWebSync:true});
 for(const platform of ['android','windows','web']){
  const payload={...body,platform};
  assert.equal((await enabled.handle(enabled.req(path,'POST',payload))).status,200);
  const first=enabled.calls.at(-1);
  assert.equal(first.args[2],platform);assert.equal(first.args[3],other);
  assert.equal(JSON.parse(first.args[5])[0].id,change.id);
  assert.equal(first.args[4],createHash('sha256').update(JSON.stringify(payload)).digest('hex'));
  assert.equal((await enabled.handle(enabled.req(path,'POST',payload))).status,200);
  assert.deepEqual(enabled.calls.at(-1).args,first.args);
 }
 assert.equal((await enabled.handle(enabled.req(path,'POST',{...body,changes:[change,change]}))).status,400);
 assert.equal((await enabled.handle(enabled.req(path,'POST',{...body,changes:[{...change,companyId:other}]}))).status,400);
 enabled.revoke();
 assert.equal((await enabled.handle(enabled.req(path,'POST',body))).status,403);
});

test('first company: closed by default, global admin only, exact body and verified SQL call',async()=>{
 const p='/api/v1/device/companies',body={legacyId:'qa-new',name:'QA Empresa',cnpj:null};
 const disabled=fixture({globalAdmin:true});
 assert.equal((await disabled.handle(disabled.req(p,'POST',body))).status,503);
 const staff=fixture({allowCompanyCreate:true});
 assert.equal((await staff.handle(staff.req(p,'POST',body))).status,403);
 const admin=fixture({allowCompanyCreate:true,globalAdmin:true});
 assert.equal((await admin.handle(admin.req(p,'POST',body,'bad.bad.bad'))).status,401);
 assert.equal((await admin.handle(admin.req(p,'POST',{...body,role:'admin'}))).status,400);
 assert.equal((await admin.handle(admin.req(p,'POST',{...body,cnpj:'123'}))).status,400);
 assert.equal((await admin.handle(admin.req(p+'?x=1','POST',body))).status,400);
 assert.equal((await admin.handle(admin.req(p,'GET'))).status,405);
 const r=await admin.handle(admin.req(p,'POST',body));assert.equal(r.status,200);
 assert.equal((await r.json()).company.legacyId,body.legacyId);
 const call=admin.calls.at(-1);assert.ok(call.sql.includes('original_company_create_v1'));assert.deepEqual(call.args,['qa-new','QA Empresa',null]);assert.equal(call.subject,'qa');
});

test('administrative user directory is read-only, paged and never returns credentials',async()=>{
 const path='/api/v1/device/admin/users';
 const disabled=fixture({globalAdmin:true});assert.equal((await disabled.handle(disabled.req(path))).status,503);
 const technician=fixture({allowUserRead:true});assert.equal((await technician.handle(technician.req(path))).status,403);assert.ok(!technician.calls.some(x=>x.sql.includes('admin_users')));
 const f=fixture({allowUserRead:true,globalAdmin:true});
 assert.equal((await f.handle(f.req(path,'POST',{}))).status,405);
 assert.equal((await f.handle(f.req(path+'?limit=101'))).status,400);
 assert.equal((await f.handle(f.req(path+'?offset=1&offset=2'))).status,400);
 assert.equal((await f.handle(f.req(path+'?company=other'))).status,400);
 const r=await f.handle(f.req(path+'?limit=10&offset=0'));assert.equal(r.status,200);
 assert.deepEqual(await r.json(),{ok:true,items:[{id:c,name:'QA',active:false,role:'tecnico',legacyActive:true,allCompanies:false}],limit:10,offset:0,readOnly:true});
 assert.deepEqual(f.calls.at(-1).args,[10,0]);assert.equal(r.headers.get('cache-control'),'private, no-store');
});

test('company location registration retains exact validated city and UF, legacy contract unchanged',async()=>{
 const p='/api/v1/device/companies',body={legacyId:'qa-new-location',name:'QA Empresa',cnpj:null,city:'Parnaíba',uf:'PI'};
 const f=fixture({allowCompanyCreate:true,globalAdmin:true});
 assert.equal((await f.handle(f.req(p,'POST',{...body,uf:'ZZ'}))).status,400);
 assert.equal((await f.handle(f.req(p,'POST',{...body,city:'  QA'}))).status,400);
 assert.equal((await f.handle(f.req(p,'POST',{legacyId:body.legacyId,name:body.name,cnpj:null,city:'QA'}))).status,400);
 const r=await f.handle(f.req(p,'POST',body));assert.equal(r.status,200);
 assert.equal((await r.json()).company.city,'Parnaíba');
 assert.match(f.calls.at(-1).sql,/original_company_create_v2/);
 assert.deepEqual(f.calls.at(-1).args,[body.legacyId,body.name,null,body.city,body.uf]);
 const old=await f.handle(f.req(p,'POST',{legacyId:'qa-old',name:'QA Old',cnpj:null}));assert.equal(old.status,200);
 assert.match(f.calls.at(-1).sql,/original_company_create_v1/);
});
