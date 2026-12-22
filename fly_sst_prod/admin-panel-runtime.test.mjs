import test from 'node:test';
import assert from 'node:assert/strict';
import {createAdminPanelStage} from './admin-panel-runtime.mjs';
import {createIdentityRoutes} from './identity-runtime.mjs';
import {ORIGIN,EPOCH} from './config.mjs';
const id='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaa1',tok='fixture.token.signature';
const p={name:'Empresa QA',cnpj:null,city:'Teresina',uf:'PI'};
function fixture(role='admin',global=true){
 let calls=[];const subject='fixture-'+role;
 const auth={verify:async t=>{if(t!==tok)throw Error();return subject;},login:async(email,pw)=>pw==='fixture'?{token:tok,subject}:null};
 const transaction=async(s,fn)=>fn(async(sql,args)=>{
  calls.push({s,sql,args});
  if(sql.includes('panel_session'))return {rows:[{result:{ok:true,role,globalAdmin:global}}]};
  if(sql.includes('device_session'))return {rows:[{result:{ok:true,role,account:subject,name:'Fixture',globalLegacyAccess:global,companies:[]}}]};
  if(sql.includes('client_panel_catalog'))return {rows:[{result:{ok:true,protocol:'client-panel-v1',profile:{role:'cliente',name:'Fixture'},companies:[]}}]};
  if(sql.includes('original_company_directory'))return {rows:[{result:{ok:true,items:[{id,...p,active:true}],limit:100,offset:0}}]};
  if(sql.includes('original_company_create_v3')||sql.includes('original_company_edit_v1'))return {rows:[{result:{ok:true,company:{id,...p},created:true}}]};
  if(sql.includes('admin_overview'))return {rows:[{result:{companies:1,activeUsers:2,pendingCorrections:0}}]};
  if(sql.includes('legacy_portal_catalog'))return {rows:[{result:{ok:true,company:{id,...p,nonConformities:[],inspections:[]}}}]};
  if(sql.includes('legacy_client_users'))return {rows:[{result:[]}]};
  throw Error('unexpected SQL '+sql);
 });
 const adminPanel=createAdminPanelStage({verify:auth.verify,transaction});
 const handle=createIdentityRoutes({auth,transaction,limitLogin:async()=>true,syncEpoch:EPOCH,origin:ORIGIN,allowSync:true,adminPanel});
 const request=(path,method='GET',body,token=tok)=>handle(new Request(ORIGIN+path,{method,headers:{...(token?{authorization:'Bearer '+token}:{}),...(body?{'content-type':'application/json'}:{})},...(body?{body:JSON.stringify(body)}:{})}));
 return {request,calls};
}
test('one unified login distinguishes client and verified global admin; original role routes stay distinct',async()=>{
 const body={email:'fixture@example.invalid',password:'fixture'};
 const a=fixture();const r=await a.request('/api/v1/panels/login','POST',body,null);assert.equal(r.status,200);assert.equal((await r.json()).protocol,'admin-panel-v1');
 const client=fixture('cliente',false);assert.equal((await (await client.request('/api/v1/panels/login','POST',body,null)).json()).protocol,'client-panel-v1');
 for(const f of [fixture('tecnico',false),fixture('admin',false)])assert.equal((await f.request('/api/v1/panels/login','POST',body,null)).status,403);
});
test('ADM private reads and company create/edit reuse original SQL: unauthorized, unsupported routes and invalid payloads fail',async()=>{
 const overview='/api/v1/panels/admin/overview',directory='/api/v1/device/admin/company-directory?limit=100&offset=0',create='/api/v1/device/companies',edit=create+'/'+id;
 const a=fixture();assert.equal((await a.request(overview,'GET',null,null)).status,401);
 assert.equal((await a.request(overview)).status,200);
 assert.equal((await a.request('/api/v1/panels/admin/companies/'+id)).status,200);
 assert.equal((await a.request(directory)).status,200);
 assert.equal((await a.request(create,'POST',{...p,legacyId:'qa-fixture'})).status,200);
 assert.equal((await a.request(edit,'PUT',p)).status,200);
 assert.equal((await a.request(edit,'PUT',{...p,active:false})).status,400);
 assert.equal((await a.request(overview+'?extra=1')).status,400);
 assert.equal((await a.request('/api/v1/device/admin/company-directory/'+id+'/status','PUT',{active:false})).status,503);
 assert.equal((await a.request('/api/v1/device/admin/technicians','POST',{})).status,503);
 assert.equal(a.calls.filter(x=>x.sql.includes('original_company_create_v3')).length,1);
 assert.equal(a.calls.filter(x=>x.sql.includes('original_company_edit_v1')).length,1);
 for(const [role,g] of [['cliente',false],['tecnico',false],['admin',false]]){
  const f=fixture(role,g);assert.equal((await f.request(overview)).status,403);assert.equal((await f.request(create,'POST',{...p,legacyId:'qa-denied'})).status,403);
  assert.equal(f.calls.some(x=>x.sql.includes('original_company_create_v3')||x.sql.includes('admin_overview')),false);
 }
});
