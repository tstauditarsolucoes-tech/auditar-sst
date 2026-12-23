import test from 'node:test';
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {createNativeRouter} from './native-router.mjs';
const c='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa',other='bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb',epoch='sst-homologacao-20261207';
const base='https://central.example';
function fixture({allowWebSync=false,allowCompanyCreate=false,allowUserRead=false,allowRegistrationWrite=false,allowWebCompanyEnrollment=false,globalAdmin=false}={}){
 let calls=[],limited=false,revoked=false;
 const handle=createNativeRouter({syncEpoch:epoch,allowWebSync,allowCompanyCreate,allowUserRead,allowRegistrationWrite,allowWebCompanyEnrollment,
  verify:async t=>{if(t!=='qa.qa.qa')throw Error();return 'qa';},
  login:async()=>({token:'qa.qa.qa',subject:'qa'}),
  limitLogin:async()=>!limited,
  transaction:async(subject,fn)=>fn(async(sql,args)=>{
   calls.push({subject,sql,args});let result;
   if(sql.includes('device_session'))result={ok:true,account:subject,name:'QA',role:globalAdmin?'admin':'tecnico',globalLegacyAccess:globalAdmin,companies:globalAdmin||revoked?[]:[{id:c,role:'technician'}]};
   else if(sql.includes('original_company_create_web_v1')||sql.includes('original_company_create_v3')||sql.includes('original_company_create_v2'))result={ok:true,created:true,company:{id:c,legacyId:args[0],name:args[1],cnpj:args[2],city:args[3],uf:args[4],role:'auditar_admin'}};
   else if(sql.includes('original_company_create_v1'))result={ok:true,created:true,company:{id:c,legacyId:args[0],name:args[1],cnpj:args[2],role:'auditar_admin'}};
   else if(sql.includes('original_technician_invites_v1'))result={ok:true,limit:args[0],offset:args[1],items:[{id:other,email:'qa@example.invalid',name:'QA Técnico',companyIds:[c],status:'pending',expiresAt:'2026-12-16T00:00:00Z',identityId:null}]};
   else if(sql.includes('original_technician_invite_finish_v1'))result={ok:true,id:args[0],status:args[1]==='complete'?'completed':'cancelled',identityId:args[1]==='complete'?c:null};
   else if(sql.includes('original_technician_invite_v1'))result={ok:true,id:other,status:'pending',email:args[0],name:args[1],companyIds:args[2],expiresAt:'2026-12-16T00:00:00Z',emailSent:false};
   else if(sql.includes('original_company_directory_v1'))result={ok:true,limit:args[0],offset:args[1],items:[{id:c,legacyId:'qa-new',name:'QA',cnpj:null,city:null,uf:null,active:false,lifecycleEligible:true}]};
   else if(sql.includes('original_company_set_active_v1'))result={ok:true,id:args[0],active:args[1]};
   else if(sql.includes('original_company_edit_v1'))result={ok:true,company:{id:args[0],name:args[1],cnpj:args[2],city:args[3],uf:args[4]}};
   else if(sql.includes('original_technician_prepare_email_v1'))result={ok:true,id:other,role:'tecnico',active:false,created:true,companyIds:args[2]};
   else if(sql.includes('original_technician_detail_v1'))result={ok:true,id:args[0],editable:true,name:'QA Técnico',role:'tecnico',active:false,companyIds:[c]};
   else if(sql.includes('original_technician_prepare_v1'))result={ok:true,id:other,active:false,created:true,role:'tecnico',companyIds:args[3]};
   else if(sql.includes('original_technician_edit_v1'))result={ok:true,id:args[0],name:args[1],companyIds:args[2],active:args[3],role:'tecnico'};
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

test('original registration writes fail closed and reject unauthorized or overbroad requests',async()=>{
 const company='/api/v1/device/companies/'+c, prepare='/api/v1/device/admin/technicians', edit=prepare+'/'+other;
 const companyBody={name:'QA Empresa editada',cnpj:null,city:'Parnaíba',uf:'PI'};
 const userBody={subject:other,legacyId:'qa-tech',name:'QA Técnico',companyIds:[c]};
 const editBody={name:'QA Técnico editado',companyIds:[c],active:true};
 const off=fixture({globalAdmin:true});
 assert.equal((await off.handle(off.req(company,'PUT',companyBody))).status,503);
 assert.equal((await off.handle(off.req(prepare,'POST',userBody))).status,503);
 assert.equal((await off.handle(off.req(edit,'PUT',editBody))).status,503);
 const staff=fixture({allowRegistrationWrite:true});
 for(const [path,method,body] of [[company,'PUT',companyBody],[prepare,'POST',userBody],[edit,'PUT',editBody]]){
  assert.equal((await staff.handle(staff.req(path,method,body))).status,403);
 }
 assert.ok(!staff.calls.some(x=>x.sql.includes('original_')));
 const admin=fixture({allowRegistrationWrite:true,globalAdmin:true});
 assert.equal((await admin.handle(admin.req(prepare,'POST',userBody,'bad.bad.bad'))).status,401);
 assert.equal((await admin.handle(admin.req(company,'POST',companyBody))).status,405);
 assert.equal((await admin.handle(admin.req(company+'?x=1','PUT',companyBody))).status,400);
 assert.equal((await admin.handle(admin.req(company,'PUT',{...companyBody,uf:'ZZ'}))).status,400);
 assert.equal((await admin.handle(admin.req(prepare,'POST',{...userBody,role:'admin'}))).status,400);
 assert.equal((await admin.handle(admin.req(prepare,'POST',{...userBody,companyIds:[c,c]}))).status,400);
 assert.equal((await admin.handle(admin.req(edit,'PUT',{...editBody,allCompanies:true}))).status,400);
 assert.equal((await admin.handle(admin.req(edit,'PUT',{...editBody,active:'true'}))).status,400);
 assert.ok(!admin.calls.some(x=>x.sql.includes('original_')));
 assert.equal((await admin.handle(admin.req(company,'PUT',companyBody))).status,200);
 assert.deepEqual(admin.calls.at(-1).args,[c,companyBody.name,null,'Parnaíba','PI']);
 const prepared=await admin.handle(admin.req(prepare,'POST',userBody));
 assert.equal(prepared.status,200);assert.equal((await prepared.json()).active,false);
 assert.deepEqual(admin.calls.at(-1).args,[other,'qa-tech','QA Técnico',[c]]);
 assert.equal((await admin.handle(admin.req(edit,'PUT',editBody))).status,200);
 assert.deepEqual(admin.calls.at(-1).args,[other,editBody.name,[c],true]);
 assert.equal((await admin.handle(admin.req(edit,'PUT',{...editBody,active:false}))).status,200);
 assert.equal(admin.calls.at(-1).args[3],false);
});

test('verified email enrollment and detail require individual global admin',async()=>{
 const p='/api/v1/device/admin/technicians/by-email',d='/api/v1/device/admin/technicians/'+other;
 const b={email:'qa@example.invalid',name:'QA Técnico',companyIds:[c]};
 for(const [f,status] of [[fixture({globalAdmin:true}),503],[fixture({allowRegistrationWrite:true}),403]]){
  assert.equal((await f.handle(f.req(p,'POST',b))).status,status);
  assert.equal((await f.handle(f.req(d))).status,status);
 }
 const f=fixture({globalAdmin:true,allowRegistrationWrite:true});
 assert.equal((await f.handle(f.req(p,'POST',{...b,email:'QA@EXAMPLE.INVALID'}))).status,400);
 assert.equal((await f.handle(f.req(p,'POST',{...b,password:'no'}))).status,400);
 assert.equal((await f.handle(f.req(p,'POST',{...b,companyIds:[c,c]}))).status,400);
 assert.equal((await f.handle(f.req(p,'POST',b))).status,200);
 assert.deepEqual(f.calls.at(-1).args,[b.email,b.name,[c]]);
 const detail=await f.handle(f.req(d));
 assert.equal(detail.status,200);assert.deepEqual((await detail.json()).companyIds,[c]);
 assert.equal((await f.handle(f.req(d+'?extra=1'))).status,400);
});

test('company lifecycle is explicit, administrative and closed by default',async()=>{
 const d='/api/v1/device/admin/company-directory',p=d+'/'+c+'/status',create='/api/v1/device/companies';
 for(const [f,status] of [[fixture({globalAdmin:true}),503],[fixture({allowRegistrationWrite:true}),403]]){
  assert.equal((await f.handle(f.req(d))).status,status);
  assert.equal((await f.handle(f.req(p,'PUT',{active:false}))).status,status);
 }
 const f=fixture({globalAdmin:true,allowRegistrationWrite:true,allowCompanyCreate:true});
 assert.equal((await f.handle(f.req(d+'?limit=0'))).status,400);
 assert.equal((await f.handle(f.req(d+'?offset=0&offset=1'))).status,400);
 assert.equal((await f.handle(f.req(d+'?limit=20&offset=0'))).status,200);
 assert.deepEqual(f.calls.at(-1).args,[20,0]);
 assert.equal((await f.handle(f.req(p,'PUT',{active:'false'}))).status,400);
 assert.equal((await f.handle(f.req(p,'PUT',{active:false,restoreLinks:true}))).status,400);
 assert.equal((await f.handle(f.req(p,'PUT',{active:false}))).status,200);
 assert.deepEqual(f.calls.at(-1).args,[c,false]);
 assert.equal((await f.handle(f.req(p,'PUT',{active:true}))).status,200);
 assert.deepEqual(f.calls.at(-1).args,[c,true]);
 const r=await f.handle(f.req(create,'POST',{legacyId:'qa-new',name:'QA',cnpj:null}));
 assert.equal(r.status,200);assert.match(f.calls.at(-1).sql,/original_company_create_v3/);
 assert.deepEqual(f.calls.at(-1).args,['qa-new','QA',null,null,null]);
});

test('technician invitations are requests, not delivery or activation',async()=>{
 const p='/api/v1/device/admin/technician-invites',body={email:'qa@example.invalid',name:'QA Técnico',companyIds:[c]},id=p+'/'+other;
 const off=fixture({globalAdmin:true}),staff=fixture({allowRegistrationWrite:true});
 for(const [f,status] of [[off,503],[staff,403]]){
  assert.equal((await f.handle(f.req(p,'POST',body))).status,status);
  assert.equal((await f.handle(f.req(p))).status,status);
  assert.equal((await f.handle(f.req(id,'POST',{action:'complete'}))).status,status);
 }
 const f=fixture({globalAdmin:true,allowRegistrationWrite:true});
 assert.equal((await f.handle(f.req(p,'POST',{...body,email:'QA@EXAMPLE.INVALID'}))).status,400);
 assert.equal((await f.handle(f.req(p,'POST',{...body,password:'x'}))).status,400);
 assert.equal((await f.handle(f.req(p,'POST',{...body,companyIds:[c,c]}))).status,400);
 assert.equal((await f.handle(f.req(id,'POST',{action:'activate'}))).status,400);
 const r=await f.handle(f.req(p,'POST',body));assert.equal(r.status,200);assert.equal((await r.json()).emailSent,false);
 assert.deepEqual(f.calls.at(-1).args,[body.email,body.name,[c]]);
 const list=await f.handle(f.req(p+'?limit=10&offset=0'));assert.equal(list.status,200);assert.equal((await list.json()).items[0].status,'pending');
 assert.equal((await f.handle(f.req(p+'?limit=101'))).status,400);
 assert.equal((await f.handle(f.req(id,'POST',{action:'complete'}))).status,200);
 assert.deepEqual(f.calls.at(-1).args,[other,'complete']);
 assert.equal((await f.handle(f.req(id,'POST',{action:'cancel'}))).status,200);
});

test('new company Web enrollment is server-controlled, administrative and uses original registration contract',async()=>{
 const p='/api/v1/device/companies',body={legacyId:'qa-new-web',name:'QA Empresa',cnpj:null,city:'Teresina',uf:'PI'};
 const config={allowWebSync:true,allowCompanyCreate:true,allowRegistrationWrite:true};
 for(const missing of ['allowWebSync','allowCompanyCreate','allowRegistrationWrite']){
  assert.throws(()=>fixture({...config,[missing]:false,allowWebCompanyEnrollment:true}));
 }
 const off=fixture({...config,globalAdmin:true});
 assert.equal((await off.handle(off.req(p,'POST',body))).status,200);
 assert.match(off.calls.at(-1).sql,/original_company_create_v3/);
 const staff=fixture({...config,allowWebCompanyEnrollment:true});
 assert.equal((await staff.handle(staff.req(p,'POST',body))).status,403);
 assert.ok(!staff.calls.some(x=>x.sql.includes('original_company_create_web_v1')));
 const admin=fixture({...config,globalAdmin:true,allowWebCompanyEnrollment:true});
 assert.equal((await admin.handle(admin.req(p,'POST',{...body,webEnabled:true}))).status,400);
 assert.ok(!admin.calls.some(x=>x.sql.includes('original_company_create_web_v1')));
 const res=await admin.handle(admin.req(p,'POST',body));
 assert.equal(res.status,200);
 assert.equal((await res.json()).company.legacyId,body.legacyId);
 assert.match(admin.calls.at(-1).sql,/original_company_create_web_v1/);
 assert.deepEqual(admin.calls.at(-1).args,[body.legacyId,body.name,null,body.city,body.uf]);
});
