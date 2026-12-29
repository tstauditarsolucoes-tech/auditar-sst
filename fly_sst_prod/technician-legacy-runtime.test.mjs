import test from 'node:test';
import assert from 'node:assert/strict';
import {createFlyTechnicianLegacy,technicianLegacyConfiguration,technicianLegacyRouteMethod,technicianLegacyBodyLimit,
 technicianLegacyAction,TECHNICIAN_LEGACY_PREFIX} from './technician-legacy-runtime.mjs';

const origin='https://auditar-sst-qa.fly.dev';
const env={FLY_APP_NAME:'auditar-sst-qa',SST_ENVIRONMENT:'homologacao',SST_IDENTITY_SYNC_STAGE:'true',SST_TECH_LEGACY_QA:'true'};
const url=(action='agenda_tecnicos_v1',query='')=>origin+TECHNICIAN_LEGACY_PREFIX+action+query;
const post=(data,{action,token='qa.qa.qa',raw,headers={},query=''}={})=>new Request(url(action,query),{method:'POST',
 headers:{authorization:'Bearer '+token,'content-type':'application/json',...headers},body:raw??JSON.stringify(data)});
const sqlError=code=>Object.assign(Error('sql'),{code});

function setup(answer={ok:true,tasks:[],truncated:false}){
 const calls=[];
 const transaction=async(subject,fn)=>fn(async(sql,args)=>{
  calls.push({subject,sql,args});
  if(answer instanceof Error)throw answer;
  return {rows:[{result:typeof answer==='function'?answer(args):answer}]};
 });
 const verify=async t=>{if(t!=='qa.qa.qa')throw Error('bad');return 'qa-tech';};
 return {h:createFlyTechnicianLegacy({verify,transaction,origin}),calls};
}

test('only allowed legacy actions have a route, always POST, with their own body limit', ()=>{
 assert.equal(technicianLegacyAction(TECHNICIAN_LEGACY_PREFIX+'agenda_tecnicos_v1'),'agenda_tecnicos_v1');
 for(const p of [TECHNICIAN_LEGACY_PREFIX+'auth_users_list',TECHNICIAN_LEGACY_PREFIX+'agenda_tecnicos_v1/',TECHNICIAN_LEGACY_PREFIX,
  TECHNICIAN_LEGACY_PREFIX+'__proto__',TECHNICIAN_LEGACY_PREFIX+'constructor','/api/v1/technician/agenda_tecnicos_v1'])
  assert.equal(technicianLegacyAction(p),null,p);
 assert.equal(technicianLegacyRouteMethod(TECHNICIAN_LEGACY_PREFIX+'agenda_tecnicos_v1','GET'),'POST');
 assert.equal(technicianLegacyRouteMethod(TECHNICIAN_LEGACY_PREFIX+'unknown','POST'),null);
 assert.equal(technicianLegacyBodyLimit(TECHNICIAN_LEGACY_PREFIX+'agenda_tecnicos_v1'),16384);
 assert.equal(technicianLegacyBodyLimit(TECHNICIAN_LEGACY_PREFIX+'unknown'),0);
});

test('configuration: absent switch is off; anything but QA homologation with identity sync refuses to start', ()=>{
 assert.equal(technicianLegacyConfiguration({},'auditar-sst-qa'),null);
 assert.deepEqual(technicianLegacyConfiguration(env,'auditar-sst-qa'),{});
 for(const bad of [{...env,SST_TECH_LEGACY_QA:'1'},{...env,FLY_APP_NAME:'auditar-sst-prod'},{...env,SST_ENVIRONMENT:'producao'},{...env,SST_IDENTITY_SYNC_STAGE:'false'}])
  assert.throws(()=>technicianLegacyConfiguration(bad,'auditar-sst-qa'),/technician_legacy_not_configured/);
 assert.throws(()=>technicianLegacyConfiguration(env,'auditar-sst-prod'),/technician_legacy_not_configured/);
});

test('agenda: the operation goes apart, the rest as JSON, for the verified subject only', async()=>{
 const {h,calls}=setup();
 const r=await h(post({operation:'list',companyId:'qa-a'}));
 assert.equal(r.status,200);
 assert.equal(r.headers.get('cache-control'),'private, no-store');
 assert.deepEqual(await r.json(),{ok:true,tasks:[],truncated:false});
 assert.deepEqual(calls,[{subject:'qa-tech',sql:'SELECT auditar_sst.technician_agenda_v1($1,$2::jsonb) AS result',args:['list','{"companyId":"qa-a"}']}]);
});

test('treatments: the mode goes apart, the rest as JSON, same route rules', async()=>{
 const {h,calls}=setup({ok:true,threads:[],summary:{}});
 const record={type:'mensagem',message:'Bom dia',responsible:'',dueDate:'',actionId:'',requestId:'req-00000001'};
 const r=await h(post({mode:'post',companyId:'qa-a',topicId:'GERAL',record},{action:'client_treatment_v2'}));
 assert.equal(r.status,200);
 assert.deepEqual(calls,[{subject:'qa-tech',sql:'SELECT auditar_sst.technician_treatment_v1($1,$2::jsonb) AS result',
  args:['post',JSON.stringify({companyId:'qa-a',topicId:'GERAL',record})]}]);
 assert.equal(technicianLegacyBodyLimit(TECHNICIAN_LEGACY_PREFIX+'client_treatment_v2'),16384);
 for(const raw of ['{}','{"mode":2}','{"mode":"inbox","authToken":"x"}',JSON.stringify({mode:'x'.repeat(21)})])
  assert.equal((await h(post(null,{action:'client_treatment_v2',raw}))).status,400,raw);
 assert.equal(calls.length,1);
});

test('a refusal from the central keeps its code and message for the screen', async()=>{
 const {h}=setup({ok:false,code:'REASON_REQUIRED',message:'Informe o motivo ou o resumo do serviço, de 5 a 500 caracteres.'});
 const r=await h(post({operation:'status',taskId:'x',status:'done'}));
 assert.equal(r.status,200);
 assert.deepEqual(await r.json(),{ok:false,code:'REASON_REQUIRED',message:'Informe o motivo ou o resumo do serviço, de 5 a 500 caracteres.'});
});

test('no token, a bad token, another origin or a query never reach the central', async()=>{
 const {h,calls}=setup();
 assert.equal((await h(post({operation:'list'},{token:'x'}))).status,401);
 assert.equal((await h(new Request(url(),{method:'POST',headers:{'content-type':'application/json'},body:'{"operation":"list"}'}))).status,401);
 assert.equal((await h(post({operation:'list'},{token:'aa.bb.cc'}))).status,401);
 assert.equal((await h(post({operation:'list'},{headers:{origin:'https://example.com'}}))).status,403);
 assert.equal((await h(post({operation:'list'},{query:'?x=1'}))).status,403);
 assert.equal((await h(new Request('https://other.fly.dev'+TECHNICIAN_LEGACY_PREFIX+'agenda_tecnicos_v1',{method:'POST'}))).status,403);
 assert.equal(calls.length,0);
});

test('unknown action, wrong method, wrong content or bodies the screen never sends are refused', async()=>{
 const {h,calls}=setup();
 assert.equal((await h(post({operation:'list'},{action:'auth_users_list'}))).status,404);
 assert.equal((await h(new Request(url(),{headers:{authorization:'Bearer qa.qa.qa'}}))).status,405);
 assert.equal((await h(post(null,{raw:'{"operation":"list"}',headers:{'content-type':'text/plain'}}))).status,415);
 for(const [label,body] of [['not json',{raw:'{'}],['array',{raw:'[]'}],['null',{raw:'null'}],['no operation',{raw:'{}'}],
  ['operation not text',{raw:'{"operation":1}'}],['token inside',{raw:'{"operation":"list","authToken":"abc"}'}],
  ['action inside',{raw:'{"operation":"list","action":"agenda_tecnicos_v1"}'}],['password inside',{raw:'{"operation":"list","password":"x"}'}],
  ['long operation',{raw:JSON.stringify({operation:'x'.repeat(41)})}]]){
  assert.equal((await h(post(null,body))).status,400,label);
 }
 assert.equal((await h(post({operation:'list',description:'y'.repeat(16400)}))).status,413);
 assert.equal(calls.length,0);
});

test('central errors: forbidden is 403, bad input 400, anything else or an odd answer 503', async()=>{
 assert.equal((await setup(sqlError('42501')).h(post({operation:'list'}))).status,403);
 assert.equal((await setup(sqlError('22P05')).h(post({operation:'list'}))).status,400);
 assert.equal((await setup(sqlError('22P02')).h(post({operation:'list'}))).status,400);
 assert.equal((await setup(sqlError('57014')).h(post({operation:'list'}))).status,503);
 assert.equal((await setup(Error('down')).h(post({operation:'list'}))).status,503);
 for(const odd of [null,'ok',[],{tasks:[]},{ok:'true'}])
  assert.equal((await setup(odd).h(post({operation:'list'}))).status,503,JSON.stringify(odd));
});

test('other paths fall through', async()=>{
 const {h}=setup();
 assert.equal(await h(new Request(origin+'/api/v1/sync/pull',{method:'POST'})),null);
});
