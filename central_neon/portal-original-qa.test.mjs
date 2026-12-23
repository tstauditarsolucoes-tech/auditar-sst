import test from 'node:test';
import assert from 'node:assert/strict';
import {createPortalBridge} from './portal-original-qa.mjs';
const id='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa',other='bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb';
const correction='cccccccc-cccc-4ccc-8ccc-cccccccccccc';
const bytes=Buffer.from([255,216,255,...Array(18).fill(1),255,217]);
function fixture(p={},extra={},badHash=false){
 const company={id,name:'Teste',permissions:p,findings:[{id:other,title:'NC',status:'open'}],inspections:[],summary:{open:1,awaitingValidation:2,resolved:4,overdue:1,inspections:5},...extra};
 const calls=[];
 const call=createPortalBridge(async(path,opts)=>{
  calls.push(path);
  const d={ok:true,protocol:'client-panel-v1'};
  if(!path.endsWith('/login'))assert.equal(opts.headers.Authorization,'Bearer test.test.test');
  if(path.endsWith('/login')||path.endsWith('/companies')){
   Object.assign(d,{companies:[{id,name:'Teste',permissions:p}],profile:{role:'cliente',name:'Teste'}});
   if(path.endsWith('/login'))d.token='test.test.test';
  }else if(path.endsWith('/'+id))Object.assign(d,{company,source:'published_only'});
  else if(path.endsWith('/notifications/preferences')){
   const flags=opts.body?JSON.parse(opts.body):{enabled:false,correcoes:false,apoio:false,respostas:false,validacoes:false};
   d.data={ok:true,...flags,email:'qa@example.invalid',deliveryConfigured:false};
  }
  else if(path.endsWith('/corrections')){
   const data=JSON.parse(opts.body);assert.equal(data.operationId,correction);assert.equal(data.description,'Ajustado');
   d.data={correction_id:correction,finding_status:'awaiting_validation'};
  }else if(path.endsWith('/correction-evidence')){
   Object.assign(d,{companyId:id,findingId:other});
   if(opts.body){
    const data=JSON.parse(opts.body);
    assert.equal(data.operationId,correction);assert.equal(data.after,bytes.toString('base64'));
    assert.ok(data.reviewedForPrivacy&&data.confirmed&&data.description);
    Object.assign(d,{correctionId:correction,submissionStatus:'submitted'});
   }else d.items=[{id:correction,status:'pending',description:'Corrigido',created_at:'2026-12-21',photos:[{kind:'after'}]}];
  }else if(path.endsWith('/'+correction+'/after')){
   const hash=Buffer.from(await crypto.subtle.digest('SHA-256',bytes)).toString('hex');
   return new Response(bytes,{headers:{'content-type':'application/octet-stream','content-length':String(bytes.length),'x-content-sha256':badHash?'0'.repeat(64):hash}});
  }
  else if(path.endsWith('/topics'))d.data={ok:true,topics:[{id:'GERAL',title:'Geral'}]};
  else if(path.endsWith('/GERAL/events'))d.data=opts.body?{ok:true,id:'treat_'+JSON.parse(opts.body).requestId}:{ok:true,companyId:id,topicId:'GERAL',events:[]};
  else throw Error('unexpected path');
  return Response.json(d);
 });
 return {call,calls};
}
const login=call=>call('agUnifiedLogin',['test@example.invalid','synthetic']);
test('original panel catalog and published summary without exposing bearer',async()=>{
 const {call}=fixture({indicadores:true,naoConformidades:true});
 const r=await login(call);assert.ok(!JSON.stringify(r).includes('test.test.test'));
 assert.equal((await call('clientPortalStartData',[r.token])).user.role,'cliente');
 const [c]=(await call('clientPortalData',[r.token])).companies;
 assert.equal(c.summary.openNcs,3);assert.equal(c.nonConformities[0].title,'NC');
});
test('deny foreign company, ungranted fields, admin routes and stale handle',async()=>{
 const {call,calls}=fixture();const {token}=await login(call);
 await assert.rejects(call('clientPortalCompanyData',[token,other]));assert.equal(calls.length,1);
 const {company:c}=await call('clientPortalCompanyData',[token,id]);
 assert.ok(!c.summary&&!c.nonConformities&&!c.inspections);
 await assert.rejects(call('clientPortalTreatmentTopics',[token,id]));
 await assert.rejects(call('clientPortalAdminUsers',[token]));
 await call('clientPortalLogout',[token]);await login(call);
 await assert.rejects(call('clientPortalData',[token]));
});
test('topics, history and request ID via existing API',async()=>{
 const {call}=fixture({tratativas:true});const {token}=await login(call);
 assert.equal((await call('clientPortalTreatmentTopics',[token,id])).topics[0].id,'GERAL');
 assert.deepEqual((await call('clientPortalTreatmentList',[token,id,'GERAL'])).events,[]);
 const r=await call('clientPortalTreatmentPost',[token,id,'GERAL',{requestId:'msg_12345678',message:'Teste'}]);
 assert.equal(r.id,'treat_msg_12345678');
});
test('truncation and incompatible user names fail explicitly',async()=>{
 const {call}=fixture({},{findingsTruncated:true});
 await assert.rejects(call('agUnifiedLogin',['usuario','synthetic']));
 const {token}=await login(call);await assert.rejects(call('clientPortalData',[token]),/incompletos/);
});
test('client preferences require treatment access, reject staff options and do not promise delivery',async()=>{
 const {call}=fixture({tratativas:true});
 const {token}=await login(call);
 const get='clientTreatmentEmailPrefsGet',set='clientTreatmentEmailPrefsSet';
 assert.equal((await call(get,[token,id])).enabled,false);
 const flags={enabled:true,correcoes:false,apoio:false,respostas:true,validacoes:true};
 const d=await call(set,[token,id,flags]);
 assert.equal(d.enabled,true);assert.equal(d.deliveryConfigured,false);
 await assert.rejects(call(set,[token,id,{...flags,apoio:true}]));
 await assert.rejects(call(set,[token,other,flags]));
 await assert.rejects(call(set,[token,id]));
 const denied=fixture();
 await assert.rejects(denied.call(get,[(await login(denied.call)).token,id]));
 assert.ok(!denied.calls.some(path=>path.endsWith('/preferences')));
});
const allowed={naoConformidades:true,enviarEvidencia:true};
const send='clientPortalSubmitEvidence',list='clientPortalMyEvidence',photo='clientPortalEvidencePhoto';
const evidence={operationId:correction,reviewedForPrivacy:true,confirmed:true,after:bytes.toString('base64')};
test('text only and photograph only use their respective correction APIs',async()=>{
 for(const withPhoto of [false,true]){
  const {call}=fixture(allowed),{token}=await login(call);
  const r=await call(send,[token,id,other,withPhoto?'':'Ajustado',withPhoto?evidence:{operationId:correction}]);
  assert.equal(r.ok,true);
 }
});
test('do not submit without privacy review, finding or access',async()=>{
 for(const p of [allowed,{}, {naoConformidades:true}]){
  const {call,calls}=fixture(p),{token}=await login(call);
  await assert.rejects(call(send,[token,id,other,'',{...evidence,reviewedForPrivacy:false}]));
  await assert.rejects(call(send,[token,id,correction,'',evidence]));
  await assert.rejects(call(send,[token,id,other,'',{operationId:correction}]));
  if(!p.enviarEvidencia){
   await assert.rejects(call(send,[token,id,other,'',evidence]));
   await assert.rejects(call(list,[token,id]));
  }
  assert.ok(!calls.some(x=>x.includes('/findings/')));
 }
});
test('pending history and scoped photo with verified bytes',async()=>{
 const {call}=fixture(allowed),{token}=await login(call);
 const [row]=(await call(list,[token,id])).evidences;
 assert.equal(row.status,'PENDENTE_VALIDACAO');assert.equal(row.hasPhoto,true);
 assert.equal((await call(photo,[token,id,row.ncId,row.id])).base64,evidence.after);
 await assert.rejects(call(photo,[token,id,row.ncId,other]));
 await assert.rejects(call(photo,[token,other,row.ncId,row.id]));
 await call('clientPortalLogout',[token]);
 await assert.rejects(call(photo,[token,id,row.ncId,row.id]));
});
test('corrupt photo and closed finding rejected',async()=>{
 const {call}=fixture(allowed,{findings:[{id:other,status:'resolved'}]},true),{token}=await login(call);
 await assert.rejects(call(photo,[token,id,other,correction]),/Integridade/);
 await assert.rejects(call(send,[token,id,other,'',evidence]),/aberta/);
});

test('original report cards and photographic gallery read only explicitly shared files with byte integrity',async()=>{
 const inspection='dddddddd-dddd-4ddd-8ddd-dddddddddd01',asset='eeeeeeee-eeee-4eee-8eee-eeeeeeeeee01',pdf=Buffer.from('%PDF-1.4 synthetic fixture');
 const digest=Buffer.from(await crypto.subtle.digest('SHA-256',pdf)).toString('hex');
 const imgDigest=Buffer.from(await crypto.subtle.digest('SHA-256',bytes)).toString('hex');
 const profile={role:'cliente',name:'Fixture'},permissions={relatorios:true};
 const call=createPortalBridge(async(path,opts)=>{
  if(path.endsWith('/login'))return Response.json({ok:true,protocol:'client-panel-v1',profile,token:'test.test.test',companies:[{id,name:'Teste',permissions}]});
  if(path.endsWith('/companies'))return Response.json({ok:true,protocol:'client-panel-v1',profile,companies:[{id,name:'Teste',permissions}]});
  if(path.endsWith('/'+id))return Response.json({ok:true,protocol:'client-panel-v1',source:'published_only',company:{id,name:'Teste',permissions,inspections:[{id:inspection,title:'Relatório',site:'Teste',inspected_at:'2026-12-22'}]}});
  if(path.endsWith('/media'))return Response.json({ok:true,items:[{assetId:asset,kind:'pdf',mime:'application/pdf',size:pdf.length,sha256:digest},{assetId:other,kind:'photo',mime:'image/jpeg',size:bytes.length,sha256:imgDigest}]});
  if(path.endsWith('/pdf/'+asset))return new Response(pdf,{headers:{'content-type':'application/pdf','content-length':String(pdf.length),'x-content-sha256':digest}});
  if(path.endsWith('/photo/'+other))return new Response(bytes,{headers:{'content-type':'image/jpeg','content-length':String(bytes.length),'x-content-sha256':imgDigest}});
  throw Error('unexpected request');
 },undefined,undefined,{allowPublishedMedia:true});
 const {token}=await login(call);
 const r=await call('clientPortalData',[token]);assert.equal(r.companies[0].reports[0].hasPdf,true);
 const p=await call('clientPortalReportPdf',[token,id,inspection+':'+asset]);assert.deepEqual(Buffer.from(p.base64,'base64'),pdf);
 const gallery=await call('clientPortalPhotoEvidenceList',[token,id]);assert.equal(gallery.items.length,1);
 const im=await call('clientPortalPhotoEvidenceFile',[token,id,gallery.items[0].id]);assert.deepEqual(Buffer.from(im.base64,'base64'),bytes);
 await assert.rejects(call('clientPortalReportPdf',[token,id,inspection+':'+other]));
});

test('preview uses original module visibility based on actual permissions and shared asset counts',async()=>{
 const inspection='dddddddd-dddd-4ddd-8ddd-dddddddddd01';
 for(const p of [{},{naoConformidades:true,enviarEvidencia:true},{relatorios:true,indicadores:true}]){
  const calls=[];
  const profile={role:'cliente',name:'Fixture'};
  const call=createPortalBridge(async(path,opts)=>{
   calls.push(path);
   const d={ok:true,protocol:'client-panel-v1'};
   if(path.endsWith('/login'))return Response.json({...d,profile,token:'test.test.test',companies:[{id,name:'Teste',permissions:p}]});
   if(path.endsWith('/'+id))return Response.json({...d,source:'published_only',company:{id,name:'Teste',permissions:p,findings:[{id:other,title:'NC',status:'open'}],inspections:[{id:inspection,title:'Sem PDF publicado'}]}});
   if(path.endsWith('/media'))return Response.json({ok:true,items:[{assetId:other,kind:'photo',mime:'image/jpeg',size:bytes.length,sha256:'a'.repeat(64)}]});
   throw Error('unexpected request');
  },undefined,undefined,{allowPublishedMedia:true,productionPreview:true});
  const {token}=await login(call);const {company:c}=await call('clientPortalCompanyData',[token,id]);
  const m=c.panelConfig.modules;
  assert.equal(m.training,false);assert.equal(m.cipa,false);assert.equal(m.documents,false);assert.equal(m.workforce,false);
  assert.equal(m.actions,p.enviarEvidencia===true);assert.equal(m.corrections,p.enviarEvidencia===true);
  assert.equal(m.reports,p.relatorios===true);
  if(p.relatorios){assert.deepEqual(c.reports,[]);assert.equal(c.photoEvidenceSummary.total,1);}
  else assert.ok(!c.photoEvidenceSummary&&!calls.some(x=>x.endsWith('/media')));
 }
});

test('fetch transport is called unbound, compatible with browser-native fetch',async()=>{
 const call=createPortalBridge(function(path,opts){
  assert.equal(this,undefined);
  assert.equal(path,'/api/v1/panels/client/login');
  assert.equal(opts.credentials,'omit');
  return Promise.resolve(Response.json({ok:true,protocol:'client-panel-v1',profile:{role:'cliente',name:'Fixture'},companies:[],token:'test.test.test'}));
 });
 assert.equal((await login(call)).ok,true);
});
test('original unified ADM bridge lists real companies, saves using native contract and refuses client-only operations',async()=>{
 const p={id,name:'Empresa QA',cnpj:null,city:'Teresina',uf:'PI',active:true};
 const calls=[];
 const call=createPortalBridge(async(path,opts)=>{
  calls.push({path,method:opts.method,body:opts.body?JSON.parse(opts.body):null});
  if(path==='/api/v1/panels/login')return Response.json({ok:true,protocol:'admin-panel-v1',profile:{role:'admin',name:'QA ADM',globalAdmin:true},companies:[],token:'test.test.test'});
  assert.equal(opts.headers.Authorization,'Bearer test.test.test');
  if(path.startsWith('/api/v1/device/admin/company-directory?'))return Response.json({ok:true,items:[p]});
  if(path==='/api/v1/device/companies'||path==='/api/v1/device/companies/'+id)return Response.json({ok:true,company:p});
  if(path==='/api/v1/panels/admin/companies/'+id)return Response.json({ok:true,data:{ok:true,company:{...p,nonConformities:[],inspections:[]}}});
  if(path==='/api/v1/panels/admin/companies/'+id+'/findings/'+other+'/correction-evidence')return Response.json({ok:true,companyId:id,findingId:other,items:[{id:correction,status:'pending',description:'Fixture',photos:[]}]});
  if(path==='/api/v1/panels/admin/companies/'+id+'/findings/'+other+'/correction-evidence/'+correction+'/review'){const d=JSON.parse(opts.body);return Response.json({ok:true,companyId:id,findingId:other,correctionId:correction,decision:d.decision,findingStatus:d.decision==='approved'?'resolved':'open'});}
  if(path==='/api/v1/panels/admin/companies/'+id+'/archive')return Response.json({ok:true,companyId:id,archived:JSON.parse(opts.body).archived,changed:true});
  if(path==='/api/v1/panels/admin/client-users/'+id+'/permissions')return Response.json({ok:true,id,clientPermissions:JSON.parse(opts.body)});
  if(path==='/api/v1/device/admin/technicians/'+id)return Response.json({ok:true,id,role:'tecnico',editable:true,name:'Técnico QA',active:true,companyIds:[id]});
  if(path==='/api/v1/panels/admin/archived')return Response.json({ok:true,data:{ok:true,items:[{companyId:id}]}});
  if(path==='/api/v1/panels/admin/overview')return Response.json({ok:true,data:{companies:1}});
  throw Error('unexpected request');
 },undefined,undefined,{productionPreview:true,allowPublishedMedia:true,allowAdminPreview:true});
 const loginResult=await login(call);const {token}=loginResult;assert.equal(loginResult.user.role,'admin');assert.ok(!JSON.stringify(loginResult).includes('test.test.test'));
 const r=await call('clientPortalStartData',[token]);assert.equal(r.companies[0].id,id);assert.equal(r.companies[0].portalArchived,true);
 assert.equal((await call('clientPortalCompanyData',[token,id])).company.id,id);
 assert.equal((await call('clientPortalAdminOverview',[token])).data.companies,1);
 const data={name:p.name,cnpj:null,city:p.city,uf:p.uf};
 await call('clientPortalAdminCompanySave',[token,null,{...data,legacyId:'fixture'}]);assert.equal(calls.at(-1).method,'POST');
 await call('clientPortalAdminCompanySave',[token,id,data]);assert.equal(calls.at(-1).method,'PUT');
 const detail=await call('clientPortalAdminEvidenceDetail',[token,id,other,correction]);assert.equal(detail.correction.id,correction);
 const decision={operationId:correction,decision:'approved',reason:'Conferida',confirmed:true};
 assert.equal((await call('clientPortalAdminReviewEvidence',[token,id,other,correction,decision])).findingStatus,'resolved');assert.deepEqual(calls.at(-1).body,decision);
 await assert.rejects(call('clientPortalAdminReviewEvidence',[token,id,other,correction,{...decision,confirmed:false}]));
 const permissions={indicadores:true,naoConformidades:true,acoesCorretivas:true,relatorios:true,enviarEvidencia:false,tratativas:false};
 await call('clientPortalAdminSaveClientPermissions',[token,id,permissions]);assert.equal(calls.at(-1).method,'PUT');assert.deepEqual(calls.at(-1).body,permissions);
 assert.equal((await call('clientPortalAdminArchivePanel',[token,id,'Motivo'])).archived,true);assert.deepEqual(calls.at(-1).body,{archived:true,reason:'Motivo'});
 assert.equal((await call('clientPortalAdminRestorePanel',[token,id])).archived,false);assert.deepEqual(calls.at(-1).body,{archived:false,reason:''});
 assert.equal((await call('clientPortalAdminTechnicianDetail',[token,id])).editable,true);
 await call('clientPortalAdminTechnicianSave',[token,id,{name:'Técnico QA',active:true,companyIds:[id]}]);assert.equal(calls.at(-1).method,'PUT');
 await assert.rejects(call('clientPortalSubmitEvidence',[token,id,other,'Teste',{}]));
 await call('clientPortalLogout',[token]);await assert.rejects(call('clientPortalAdminOverview',[token]));
});
