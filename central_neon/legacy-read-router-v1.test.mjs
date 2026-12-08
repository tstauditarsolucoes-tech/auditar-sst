import test from 'node:test';
import assert from 'node:assert/strict';
import {createLegacyReadRouter} from './legacy-read-router-v1.mjs';
const origin='https://example.test',company='00000000-0000-4000-8000-000000000001';
const req=(method,args=[],token='a.b.c',site=origin)=>new Request(origin+'/api/legacy',{method:'POST',headers:{Origin:site,'Content-Type':'application/json',Authorization:'Bearer '+token},body:JSON.stringify({method,args})});
function fixture(role='admin',globalAdmin=true){
 const calls=[];
 const transaction=async(subject,fn)=>fn(async(sql,args)=>{assert.equal(subject,'qa');calls.push([sql,args]);if(sql==='SET TRANSACTION READ ONLY')return {};if(sql.includes('panel_session_v1'))return {rows:[{result:{ok:true,role,globalAdmin}}]};return {rows:[{result:sql.includes('legacy_client_users')?[]:{ok:true}}]};});
 return {verify:async()=> 'qa',transaction,calls};
}
test('confirmed legacy reads map to fixed SQL and use read-only transaction',async()=>{
 const f=fixture(),h=createLegacyReadRouter({...f,enabled:true});
 for(const [method,args] of [['clientPortalStartData',[]],['clientPortalData',[]],['clientPortalCompanyData',[company]],['clientPortalAdminUsers',[]],['clientPortalAdminStats',[]],['agBootstrap',[]],['clientPortalTreatmentTopics',[company]],['clientPortalTreatmentList',[company,'GERAL']],['clientTreatmentEmailPrefsGet',[company]]]){
 const r=await h(req(method,args));assert.equal(r.status,200);assert.equal(r.headers.get('Cache-Control'),'private, no-store');
 }
 assert.equal(f.calls.length,27);assert.equal(f.calls.filter(([s])=>s==='SET TRANSACTION READ ONLY').length,9);
 assert.deepEqual(f.calls.at(-1),['SELECT auditar_sst.treatment_email_preferences($1::uuid,NULL::jsonb) AS result',[company]]);
});
test('disabled, origin mismatch, invalid JWT, unknown method or invalid arguments never query',async()=>{
 const f=fixture(),h=createLegacyReadRouter({...f,enabled:true});
 assert.equal((await createLegacyReadRouter(f)(req('clientPortalData'))).status,503);
 assert.equal((await h(req('clientPortalData',[],'a.b.c','https://other.test'))).status,403);
 assert.equal((await h(req('clientPortalData',[],'bad'))).status,401);
 assert.equal((await h(req('agUnifiedLogin',['email','password']))).status,404);
 assert.equal((await h(req('constructor'))).status,404);
 assert.equal((await h(req('clientPortalCompanyData',['invalid']))).status,400);
 assert.equal((await h(req('clientPortalTreatmentList',[company,'injected']))).status,400);
 assert.equal(f.calls.length,0);
});
test('admin routes reject client and non-global admin before mapped query',async()=>{
 for(const [role,global] of [['cliente',false],['admin',false],['tecnico',true]]){
 const f=fixture(role,global),h=createLegacyReadRouter({...f,enabled:true});
 assert.equal((await h(req('clientPortalAdminUsers'))).status,403);assert.equal(f.calls.length,2);
 }
});
test('SQL permission denial preserved without returning exception details',async()=>{
 const h=createLegacyReadRouter({enabled:true,verify:async()=> 'qa',transaction:async()=>{throw Object.assign(Error('private SQL detail'),{code:'42501'});}});
 const r=await h(req('clientPortalCompanyData',[company]));assert.equal(r.status,403);assert.ok(!(await r.text()).includes('private SQL detail'));
});
test('original UI receives users envelope and opaque bearer is restricted to explicit mode',async()=>{
 const f=fixture(),h=createLegacyReadRouter({...f,enabled:true,tokenFormat:'opaque'});
 assert.equal((await h(req('clientPortalAdminUsers'))).status,401);
 const r=await h(req('clientPortalAdminUsers',[],'a'.repeat(64)));assert.equal(r.status,200);assert.deepEqual(await r.json(),{ok:true,users:[]});
});

test('pending validation list and evidence queue retain permissions and exact SQL scope',async()=>{
 const f=fixture(),h=createLegacyReadRouter({...f,enabled:true});
 assert.equal((await h(req('clientPortalAdminPendingValidations'))).status,200);
 assert.equal((await h(req('clientPortalEvidenceQueue',[company]))).status,200);
 assert.deepEqual(f.calls.at(-1),['SELECT auditar_sst.original_evidence_queue_v1($1::uuid) AS result',[company]]);
 const c=fixture('cliente',false);assert.equal((await createLegacyReadRouter({...c,enabled:true})(req('clientPortalAdminPendingValidations'))).status,403);
});

test('evidence photo uses the original ID contract and does not expose database errors',async()=>{
 const f=fixture(),h=createLegacyReadRouter({...f,enabled:true});
 assert.equal((await h(req('clientPortalEvidencePhoto',[company]))).status,200);
 assert.deepEqual(f.calls.at(-1),['SELECT auditar_sst.original_evidence_photo_v1($1::uuid) AS result',[company]]);
 assert.equal((await h(req('clientPortalEvidencePhoto',['bad']))).status,400);
 const denied=createLegacyReadRouter({enabled:true,verify:async()=> 'qa',transaction:async()=>{throw Object.assign(Error('private detail'),{code:'P0002'});}});
 const r=await denied(req('clientPortalEvidencePhoto',[company]));assert.equal(r.status,404);assert.ok(!(await r.text()).includes('private detail'));
});

test('available company panels are restricted to global administration and use existing catalogs',async()=>{
 const f=fixture(),h=createLegacyReadRouter({...f,enabled:true});
 const r=await h(req('agAvailablePanels'));assert.equal(r.status,200);
 assert.equal(f.calls.length,3);
 assert.equal(f.calls[0][0],'SET TRANSACTION READ ONLY');
 assert.match(f.calls[2][0],/original_visible_catalog_v1\(NULL,false\)/);
 assert.match(f.calls[2][0],/business_catalog\(\)/);
 assert.match(f.calls[2][0],/linkedUnitId/);
 assert.deepEqual(f.calls[2][1],[]);
 for(const [role,global] of [['cliente',false],['admin',false],['tecnico',true]]){
  const denied=fixture(role,global);
  assert.equal((await createLegacyReadRouter({...denied,enabled:true})(req('agAvailablePanels'))).status,403);
  assert.equal(denied.calls.length,2);
 }
 assert.equal((await h(req('agAvailablePanels',[company]))).status,400);
});

test('archived panel list is read-only and restricted to global admin',async()=>{
 const f=fixture(),h=createLegacyReadRouter({...f,enabled:true});
 assert.equal((await h(req('clientPortalAdminArchivedPanels'))).status,200);
 assert.deepEqual(f.calls.at(-1),['SELECT auditar_sst.original_panel_archived_v1() AS result',[]]);
 assert.equal(f.calls[0][0],'SET TRANSACTION READ ONLY');
 const denied=fixture('cliente',false);
 assert.equal((await createLegacyReadRouter({...denied,enabled:true})(req('clientPortalAdminArchivedPanels'))).status,403);
 assert.equal((await h(req('clientPortalAdminArchivePanel',[company,'test']))).status,404);
 assert.equal((await h(req('clientPortalAdminRestorePanel',[company]))).status,404);
 for(const [method,args] of [['clientPortalStartData',[]],['clientPortalData',[]],['clientPortalCompanyData',[company]]]){
  assert.equal((await h(req(method,args))).status,200);assert.match(f.calls.at(-1)[0],/original_visible_catalog_v1/);
 }
});

test('correction comparison uses only fixed read SQL and validated company, finding and correction UUIDs',async()=>{
 const f=fixture(),h=createLegacyReadRouter({...f,enabled:true}),finding='00000000-0000-4000-8000-000000000002',correction='00000000-0000-4000-8000-000000000003';
 assert.equal((await h(req('clientPortalFindingCorrections',[company,finding]))).status,200);
 assert.match(f.calls.at(-1)[0],/'list',NULL::jsonb/);
 for(const [method,kind] of [['clientPortalFindingPhotoBefore','before'],['clientPortalFindingPhotoAfter','after']]){
  assert.equal((await h(req(method,[company,finding,correction]))).status,200);
  assert.ok(f.calls.at(-1)[0].includes("'kind','"+kind+"'"));
  assert.deepEqual(f.calls.at(-1)[1],[company,finding,correction]);
  assert.equal((await h(req(method,[company,finding,'GERAL']))).status,400);
 }
 assert.equal((await h(req('clientPortalFindingCorrections',[company,'GERAL']))).status,400);
 assert.equal((await h(req('clientPortalFindingCorrections',[company,finding,correction]))).status,400);
 assert.equal((await h(req('clientPortalFindingPhotoAfter',[company,finding,correction],'bad'))).status,401);
});

test('company management dashboard is read-only, scoped and admin only',async()=>{
 const f=fixture('admin'),h=createLegacyReadRouter({...f,enabled:true});
 assert.equal((await h(req('clientPortalCompanyManagement',[company]))).status,200);
 assert.equal(f.calls[0][0],'SET TRANSACTION READ ONLY');
 assert.deepEqual(f.calls.at(-1),['SELECT auditar_sst.original_company_management_v1($1::uuid) AS result',[company]]);
 for(const role of ['cliente','tecnico']){
 const denied=fixture(role,false),router=createLegacyReadRouter({...denied,enabled:true});
 assert.equal((await router(req('clientPortalCompanyManagement',[company]))).status,403);
 assert.equal(denied.calls.length,2);
 }
 assert.equal((await h(req('clientPortalCompanyManagement',['GERAL']))).status,400);
});

test('published PDF reads restricted to client with exact UUID scope',async()=>{
 const f=fixture('cliente',false),h=createLegacyReadRouter({...f,enabled:true});
 const id='00000000-0000-4000-8000-000000000002';
 assert.equal((await h(req('clientPortalPublishedPdfList',[company]))).status,200);
 assert.equal((await h(req('clientPortalPublishedPdfFile',[company,id,id]))).status,200);
 assert.deepEqual(f.calls.at(-1),['SELECT auditar_sst.original_client_pdfs_v1($1::uuid,$2::uuid,$3::uuid) AS result',[company,id,id]]);
 assert.equal((await h(req('clientPortalPublishedPdfFile',[company,'GERAL',id]))).status,400);
 const staff=fixture();assert.equal((await createLegacyReadRouter({...staff,enabled:true})(req('clientPortalPublishedPdfList',[company]))).status,403);
});

test('global alert center is admin-only and company alerts use one scoped UUID',async()=>{
 const adm=fixture(),h=createLegacyReadRouter({...adm,enabled:true});
 assert.equal((await h(req('clientPortalAdminAlerts',[]))).status,200);
 assert.deepEqual(adm.calls.at(-1),['SELECT auditar_sst.original_alert_center_v1(NULL) AS result',[]]);
 const f=fixture('cliente',false),client=createLegacyReadRouter({...f,enabled:true});
 assert.equal((await client(req('clientPortalAdminAlerts',[]))).status,403);
 assert.equal((await client(req('clientPortalCompanyAlerts',[company]))).status,200);
 assert.deepEqual(f.calls.at(-1),['SELECT auditar_sst.original_alert_center_v1($1::uuid) AS result',[company]]);
 assert.equal((await client(req('clientPortalCompanyAlerts',['GERAL']))).status,400);
});

test('monthly statement accepts validated month only and binds company and month',async()=>{
 const f=fixture('cliente',false),h=createLegacyReadRouter({...f,enabled:true});
 assert.equal((await h(req('clientPortalMonthlyServices',[company,'2026-12']))).status,200);
 assert.deepEqual(f.calls.at(-1),['SELECT auditar_sst.original_monthly_services_v1($1::uuid,$2::text) AS result',[company,'2026-12']]);
 for(const invalid of ['2026-13','GERAL','2026-1',company])assert.equal((await h(req('clientPortalMonthlyServices',[company,invalid]))).status,400);
});

test('global agenda read-only for admin with two validated date parameters',async()=>{
 const f=fixture('admin',false),h=createLegacyReadRouter({...f,enabled:true}),args=['2026-12-01','2027-01-01'];
 assert.equal((await h(req('clientPortalGlobalAgenda',args))).status,200);
 assert.equal(f.calls[0][0],'SET TRANSACTION READ ONLY');
 assert.deepEqual(f.calls.at(-1),['SELECT auditar_sst.original_global_agenda_v1($1::date,$2::date) AS result',args]);
 for(const role of ['cliente','tecnico'])assert.equal((await createLegacyReadRouter({...fixture(role,false),enabled:true})(req('clientPortalGlobalAgenda',args))).status,403);
 for(const bad of ['GERAL',company,'2026-13-01'])assert.equal((await h(req('clientPortalGlobalAgenda',[bad,args[1]]))).status,400);
});

test('technician routine and mail queue use separate role gates',async()=>{
 for(const role of ['admin','tecnico','cliente']){
 const f=fixture(role,role==='admin'),h=createLegacyReadRouter({...f,enabled:true});
 assert.equal((await h(req('clientPortalTechnicianRoutine',[]))).status,role==='tecnico'?200:403);
 assert.equal((await h(req('clientPortalEmailQueueStatus',[]))).status,role==='admin'?200:403);
 }
});
