import test from 'node:test';
import assert from 'node:assert/strict';
import {createTreatmentRouter} from './treatment-router.mjs';
const c='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa',id='bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb',op='cccccccc-cccc-4ccc-accc-cccccccccccc';
const base='/api/v1/companies/'+c+'/';
function fixture(){
 let profile={ok:true,role:'cliente'},calls=[],reject=false;
 const handle=createTreatmentRouter({verify:async t=>{if(t!=='qa.qa.qa')throw Error();return 'qa';},
  transaction:async(subject,fn)=>fn(async(sql,args)=>{
   calls.push({subject,sql,args});
   if(sql.includes('panel_session'))return {rows:[{result:profile}]};
   if(reject)throw Object.assign(Error(),{code:'42501'});
   return {rows:[{result:{ok:true,events:[],finding_status:sql.includes('review_correction')?'resolved':'awaiting_validation'}}]};
  })});
 const req=(path,method='GET',body,token='qa.qa.qa')=>new Request('https://example.test'+path,{method,headers:{authorization:'Bearer '+token,...(body===undefined?{}:{'content-type':'application/json'})},...(body===undefined?{}:{body:JSON.stringify(body)})});
 return {handle,req,calls,staff:()=>{profile={ok:true,role:'tecnico'};},revoke:()=>{profile={ok:false};},deny:()=>{reject=true;}};
}
test('client lists and posts treatment, SQL denial preserved',async()=>{
 const f=fixture();
 assert.equal((await f.handle(f.req(base+'treatments/topics'))).status,200);
 assert.equal((await f.handle(f.req(base+'treatments/GERAL/events'))).status,200);
 const event={requestId:'request-001',message:'Solicito apoio',type:'pedido_apoio'};
 assert.equal((await f.handle(f.req(base+'treatments/GERAL/events','POST',event))).status,200);
 assert.equal(JSON.parse(f.calls.at(-1).args[2]).requestId,event.requestId);
 assert.equal((await f.handle(f.req(base+'treatments/GERAL/events','POST',{...event,type:'resposta_tecnica'}))).status,403);
 assert.equal((await f.handle(f.req(base+'treatments/topics','GET',undefined,'bad.bad.bad'))).status,401);
 f.deny();assert.equal((await f.handle(f.req(base+'treatments/topics'))).status,403);
});
test('correction lifecycle, idempotent payload hash, technician approval only',async()=>{
 const f=fixture(),path=base+'findings/'+id+'/corrections',review=base+'corrections/'+id+'/review';
 const p={operationId:op,description:'Proteção instalada'};
 const a=await f.handle(f.req(path,'POST',p));assert.equal((await a.json()).data.finding_status,'awaiting_validation');
 const first=f.calls.at(-1).args[4];
 await f.handle(f.req(path,'POST',p));assert.equal(f.calls.at(-1).args[4],first);
 await f.handle(f.req(path,'POST',{...p,description:'Alterado'}));assert.notEqual(f.calls.at(-1).args[4],first);
 assert.equal((await f.handle(f.req(review,'POST',{operationId:op,decision:'approved'}))).status,403);
 f.staff();assert.equal((await f.handle(f.req(review,'POST',{operationId:op,decision:'rejected'}))).status,400);
 assert.equal((await f.handle(f.req(review,'POST',{operationId:op,decision:'approved'}))).status,200);
 f.revoke();assert.equal((await f.handle(f.req(path,'POST',p))).status,403);
});
