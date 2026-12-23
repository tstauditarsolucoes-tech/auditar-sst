import test from 'node:test';
import assert from 'node:assert/strict';
import {createAdminPanelStage} from './admin-panel-runtime.mjs';
import {createIdentityRoutes} from './identity-runtime.mjs';
import {ORIGIN,EPOCH} from './config.mjs';
const fid='ffffffff-ffff-4fff-8fff-ffffffffff01',cid='dddddddd-dddd-4ddd-8ddd-dddddddddd02',op='eeeeeeee-eeee-4eee-8eee-eeeeeeeeee03';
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
  if(sql.includes('original_panel_archive_change_v1'))return {rows:[{result:{ok:true,changed:true,archived:args[1]}}]};
  if(sql.includes('original_client_permissions_edit_v1'))return {rows:[{result:{ok:true,id:args[0],clientPermissions:JSON.parse(args[1])}}]};
  if(sql.includes('original_technician_detail_v1'))return {rows:[{result:{ok:true,id:args[0],role:'tecnico',name:'Fixture',active:true,editable:true,companyIds:[id]}}]};
  if(sql.includes('original_technician_edit_v1'))return {rows:[{result:{ok:true,id:args[0],role:'tecnico',name:args[1],companyIds:args[2],active:args[3]}}]};
  if(sql.includes('finding_correction_evidence_v1'))return {rows:[{result:{ok:true,companyId:args[0],findingId:args[1],items:args[0]===id&&args[1]===fid?[{id:cid,description:'Fixture',status:'pending',photos:[]}]:[]}}]};
  if(sql.includes('review_correction'))return {rows:[{result:{correction_id:args[1],finding_status:args[2]==='approved'?'resolved':'open'}}]};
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

test('original technician edit and six client permissions only: role, method and input validated',async()=>{
 const f=fixture(),c='/api/v1/panels/admin/client-users/'+id+'/permissions',t='/api/v1/device/admin/technicians/'+id;
 const perms={indicadores:true,naoConformidades:true,acoesCorretivas:false,relatorios:true,enviarEvidencia:false,tratativas:false};
 const tech={name:'Técnico QA',companyIds:[id],active:true};
 assert.equal((await f.request(c,'PUT',perms,null)).status,401);
 assert.equal((await f.request(c,'POST',perms)).status,405);
 assert.equal((await f.request(c,'PUT',{...perms,role:'admin'})).status,400);
 assert.equal((await f.request(c,'PUT',{...perms,tratativas:'true'})).status,400);
 assert.equal((await f.request(c+'?admin=1','PUT',perms)).status,400);
 assert.deepEqual((await (await f.request(c,'PUT',perms)).json()).clientPermissions,perms);
 assert.equal((await f.request(t)).status,200);
 assert.equal((await f.request(t,'PUT',tech)).status,200);
 assert.equal((await f.request(t,'PUT',{...tech,role:'admin'})).status,400);
 assert.equal((await f.request(t,'PUT',{...tech,companyIds:[]})).status,400);
 for(const [role,g] of [['cliente',false],['tecnico',false],['admin',false]]){
  const denied=fixture(role,g);
  for(const [path,body] of [[c,perms],[t,tech]])assert.equal((await denied.request(path,'PUT',body)).status,403);
  assert.equal(denied.calls.some(x=>x.sql.includes('original_client_permissions_edit_v1')||x.sql.includes('original_technician_edit_v1')),false);
 }
 assert.equal(f.calls.filter(x=>x.sql.includes('original_client_permissions_edit_v1')).length,1);
 assert.equal(f.calls.filter(x=>x.sql.includes('original_technician_edit_v1')).length,1);
});


test('archive and restore are exact, explicit administrative mutations only',async()=>{
 const f=fixture(),path='/api/v1/panels/admin/companies/'+id+'/archive';
 for(const archived of [true,false]){
  const r=await f.request(path,'PUT',{archived,reason:'Verificação'});
  assert.equal(r.status,200);
  assert.deepEqual(await r.json(),{ok:true,companyId:id,archived,changed:true});
 }
 assert.equal((await f.request(path,'PUT',{archived:true,reason:'',delete:true})).status,400);
 assert.equal((await f.request(path+'?force=true','PUT',{archived:true,reason:''})).status,400);
 assert.equal((await f.request(path,'POST',{archived:true,reason:''})).status,405);
 assert.equal((await f.request(path,'PUT',{archived:true,reason:''},null)).status,401);
 for(const [role,global] of [['cliente',false],['tecnico',false],['admin',false]]){
  const bad=fixture(role,global);
  assert.equal((await bad.request(path,'PUT',{archived:true,reason:''})).status,403);
  assert.equal(bad.calls.some(c=>c.sql.includes('original_panel_archive_change_v1')),false);
 }
 assert.deepEqual(f.calls.filter(c=>c.sql.includes('original_panel_archive_change_v1')).map(c=>c.args),[[id,true,'Verificação'],[id,false,'Verificação']]);
});


test('ADM correction reads and original review require global admin, matching finding and explicit decision',async()=>{
 const f=fixture(),base='/api/v1/panels/admin/companies/'+id+'/findings/'+fid+'/correction-evidence',route=base+'/'+cid+'/review';
 const payload={operationId:op,decision:'approved',reason:'Conferida',confirmed:true};
 assert.equal((await f.request(base)).status,200);
 assert.equal((await f.request(route,'GET')).status,405);
 assert.equal((await f.request(base,'POST',payload)).status,405);
 assert.equal((await f.request(route+'?force=1','POST',payload)).status,400);
 assert.equal((await f.request(route,'POST',{...payload,confirmed:false})).status,400);
 assert.equal((await f.request(route,'POST',{...payload,decision:'rejected',reason:''})).status,400);
 assert.equal((await f.request(route,'POST',payload,null)).status,401);
 const wrong=base+'/eeeeeeee-eeee-4eee-8eee-eeeeeeeeee04/review';
 assert.equal((await f.request(wrong,'POST',payload)).status,404);
 assert.equal((await f.request(base+'/'+cid+'/after')).status,503);
 assert.equal((await f.request('/api/v1/companies/'+id+'/findings/'+fid+'/correction-evidence/'+cid+'/review','POST',payload)).status,503);
 for(const [role,global] of [['cliente',false],['tecnico',false],['admin',false]]){
  const bad=fixture(role,global);
  assert.equal((await bad.request(base)).status,403);
  assert.equal((await bad.request(route,'POST',payload)).status,403);
  assert.equal(bad.calls.some(c=>c.sql.includes('review_correction')||c.sql.includes('finding_correction_evidence_v1')),false);
 }
 const approved=await f.request(route,'POST',payload);assert.equal(approved.status,200);assert.equal((await approved.json()).findingStatus,'resolved');
 const rejected=await f.request(route,'POST',{...payload,decision:'rejected',reason:'Incompleta'});assert.equal(rejected.status,200);assert.equal((await rejected.json()).findingStatus,'open');
 const calls=f.calls.filter(c=>c.sql.includes('review_correction'));
 assert.equal(calls.length,2);assert.deepEqual(calls[0].args.slice(0,5),[id,cid,'approved','Conferida',op]);
});
