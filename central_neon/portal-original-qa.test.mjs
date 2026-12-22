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
