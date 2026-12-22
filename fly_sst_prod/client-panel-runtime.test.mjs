import test from 'node:test';
import assert from 'node:assert/strict';
import {createClientPanelStage} from './client-panel-runtime.mjs';
import {createIdentityRoutes} from './identity-runtime.mjs';
import {createPortalBridge} from '../central_neon/portal-original-qa.mjs';
import {ORIGIN,EPOCH} from './config.mjs';
const company='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaa1',other='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaa2',finding='ffffffff-ffff-4fff-8fff-ffffffffff01',correction='dddddddd-dddd-4ddd-8ddd-dddddddddd02';
const permissions={indicadores:true,naoConformidades:true,acoesCorretivas:true,relatorios:true,enviarEvidencia:true,tratativas:true};
const token='fixture.token.signature',subject='synthetic-client',staff='synthetic-staff',staffToken='staff.token.signature';
function fixture({enabled=true,archived=false}={}){
 const calls=[];let messages=0,corrected=false;
 const data={id:company,name:'Fixture',permissions,summary:{inspections:1,open:1,overdue:0,resolved:0,awaitingValidation:0},findings:[{id:finding,title:'Publicado',status:'open'}],inspections:[{id:other,title:'Relatório publicado'}]};
 const catalog={ok:true,protocol:'client-panel-v1',profile:{role:'cliente',name:'Fixture'},companies:[{id:company,name:'Fixture',permissions}]};
 const auth={verify:async t=>t===token?subject:t===staffToken?staff:null,login:async()=>({subject,token})};
 const transaction=async(s,run)=>run(async(sql,args)=>{
  calls.push({s,sql,args});
  const response=r=>({rows:[{result:r}]});
  if(sql.includes('panel_session_v1'))return response({ok:true,role:s===subject?'cliente':'tecnico'});
  if(sql.includes('client_panel_catalog_v1')&&!args[0])return response(catalog);
  if(args?.[0]!==company)throw Object.assign(Error('forbidden'),{code:'42501'});
  if(sql.includes('client_panel_visible_v1'))return response(!archived);
  if(sql.includes('client_panel_catalog_v1'))return response({ok:true,protocol:catalog.protocol,source:'published_only',company:data});
  if(sql.includes('company_followup_v1'))return response({ok:true,protocol:'company-followup-v1',companyId:company,items:[],total:0});
  if(sql.includes('finding_action_v1'))return response({ok:true,companyId:company,findingId:finding,history:[],revision:1,canEdit:false});
  if(sql.includes('treatment_topics'))return response({ok:true,topics:[{id:'GERAL',title:'Comunicação geral'}]});
  if(sql.includes('treatment_list'))return response({ok:true,companyId:company,topicId:'GERAL',events:[]});
  if(sql.includes('treatment_post')){messages++;return response({ok:true,id:'treat_'+JSON.parse(args[2]).requestId});}
  if(sql.includes('submit_correction')){corrected=true;return response({correction_id:correction,finding_status:'awaiting_validation'});}
  if(sql.includes('finding_correction_evidence_v1'))return response({ok:true,companyId:company,findingId:finding,items:corrected?[{id:correction,description:'Correção',status:'pending',photos:[]}]:[]});
  if(sql.includes('treatment_email_preferences'))return response({ok:true,email:'',enabled:false,correcoes:false,apoio:false,respostas:false,validacoes:false});
  throw Error('unexpected SQL');
 });
 const handle=createIdentityRoutes({auth,transaction,limitLogin:async()=>true,syncEpoch:EPOCH,origin:ORIGIN,allowSync:true,clientPanel:enabled?createClientPanelStage({verify:auth.verify,transaction}):null});
 const req=(path,{method='GET',t=token,body,origin}={})=>handle(new Request(ORIGIN+path,{method,headers:{...(t?{authorization:'Bearer '+t}:{}),...(origin?{origin}:{}),...(body?{'content-type':'application/json'}:{})},...(body?{body:JSON.stringify(body)}:{})}));
 return {req,handle,calls,catalog,get messages(){return messages;},get corrected(){return corrected;}};
}
test('client catalogue, published data, followup and treatment contracts use restricted routes',async()=>{
 const f=fixture(),path='/api/v1/panels/client/companies',base='/api/v1/companies/'+company;
 for(const p of [path,path+'/'+company,base+'/followup?limit=20',base+'/findings/'+finding+'/action',base+'/treatments/topics',base+'/treatments/GERAL/events',base+'/notifications/preferences',base+'/findings/'+finding+'/correction-evidence'])assert.equal((await f.req(p)).status,200,p);
 const r=await f.req(base+'/treatments/GERAL/events',{method:'POST',body:{type:'mensagem',message:'Fixture',requestId:'fixture_12345'}});assert.equal(r.status,200);assert.equal(f.messages,1);
 assert.equal((await f.req(base+'/findings/'+finding+'/corrections',{method:'POST',body:{operationId:correction,description:'Fixture'}})).status,200);assert.ok(f.corrected);
});
test('auth, role, company, method, query, admin and evidence byte routes fail closed',async()=>{
 const f=fixture(),p='/api/v1/panels/client/companies',base='/api/v1/companies/'+company,ev=base+'/findings/'+finding+'/correction-evidence';
 assert.equal((await f.req(p,{t:null})).status,401);
 assert.equal((await f.req(p,{t:staffToken})).status,403);
 assert.equal((await f.req(p+'/'+other)).status,403);
 assert.equal((await f.req(p+'?token=bad')).status,400);
 assert.equal((await f.req(p,{origin:'https://example.invalid'})).status,403);
 assert.equal((await f.req(base+'/followup?limit=2&limit=3')).status,400);
 assert.equal((await f.req(p,{method:'POST',body:{}})).status,405);
 assert.equal((await f.req(ev,{method:'POST',body:{}})).status,405);
 assert.equal((await f.req(ev+'/'+correction+'/after')).status,503);
 assert.equal((await f.req('/api/v1/panels/admin/overview')).status,503);
 assert.equal((await fixture({enabled:false}).req(p)).status,503);
 assert.equal(f.messages,0);assert.equal(f.corrected,false);
});
test('original browser adapter consumes the staged contracts without persisting bearer in UI',async()=>{
 const f=fixture();
 // Auth issuance is already tested independently. This fixture supplies
 // login result, then every original browser request executes mounted routers.
 const dispatch=createPortalBridge(async(path,options)=>{
  if(path.endsWith('/login'))return Response.json({...f.catalog,token});
  return f.handle(new Request(ORIGIN+path,{method:options.method,headers:options.headers,...(options.body?{body:options.body}:{})}));
 });
 const login=await dispatch('agUnifiedLogin',['fixture@example.invalid','fixture']);
 assert.notEqual(login.token,token);
 assert.equal((await dispatch('clientPortalData',[login.token])).companies[0].nonConformities[0].title,'Publicado');
 const t=await dispatch('clientPortalTreatmentPost',[login.token,company,'GERAL',{requestId:'fixture_12345',message:'Fixture'}]);assert.equal(t.id,'treat_fixture_12345');
 const e=await dispatch('clientPortalSubmitEvidence',[login.token,company,finding,'Ajustado',{operationId:correction}]);assert.ok(e.ok);
 assert.equal((await dispatch('clientPortalMyEvidence',[login.token,company])).evidences[0].id,correction);
 await dispatch('clientPortalLogout',[login.token]);await assert.rejects(dispatch('clientPortalData',[login.token]));
});


test('archived company is denied before all scoped client panel operations, including direct URLs',async()=>{
 const f=fixture({archived:true}),b='/api/v1/companies/'+company;
 for(const path of ['/api/v1/panels/client/companies/'+company,b+'/followup',b+'/findings/'+finding+'/action',b+'/treatments/topics',b+'/treatments/GERAL/events',b+'/notifications/preferences',b+'/findings/'+finding+'/correction-evidence']){
  assert.equal((await f.req(path)).status,403,path);
 }
 assert.equal((await f.req(b+'/treatments/GERAL/events',{method:'POST',body:{type:'mensagem',message:'Fixture',requestId:'fixture_12345'}})).status,403);
 assert.equal(f.messages,0);
 assert.ok(f.calls.every(x=>x.sql.includes('panel_session_v1')||x.sql.includes('client_panel_visible_v1')));
});
