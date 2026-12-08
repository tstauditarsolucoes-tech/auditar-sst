import test from 'node:test';
import assert from 'node:assert/strict';
import {createOperationsRouter} from './operations-router.mjs';
const c='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa',id='bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb';
const agenda='/api/v1/operations/agenda',site='/api/v1/companies/'+c+'/worksite-followup';
function fixture(){
 let profile={ok:true,role:'tecnico'},calls=[],conflict=false,denied=false;
 const handle=createOperationsRouter({verify:async t=>{if(t!=='qa.qa.qa')throw Error();return 'qa';},
  transaction:async(subject,fn)=>fn(async(sql,args)=>{
   calls.push({subject,sql,args});
   if(sql.includes('panel_session'))return {rows:[{result:profile}]};
   if(denied)throw Object.assign(Error(),{code:'42501'});
   return {rows:[{result:conflict?{ok:false,code:'WORKSITE_CONFLICT',version:2,record:{phase:'Estrutura'}}:{ok:true,tasks:[],version:1}}]};
  })});
 const req=(path,method='GET',body,token='qa.qa.qa')=>new Request('https://qa.example'+path,{method,headers:{authorization:'Bearer '+token,...(body===undefined?{}:{'content-type':'application/json'})},...(body===undefined?{}:{body:JSON.stringify(body)})});
 return {handle,req,calls,profile:p=>{profile=p;},conflict:()=>{conflict=true;},deny:()=>{denied=true;}};
}
test('agenda read, assignment by admin only and technician status',async()=>{
 const f=fixture();
 assert.equal((await f.handle(f.req(agenda+'?companyId='+c))).status,200);
 assert.deepEqual(JSON.parse(f.calls.at(-1).args[0]),{operation:'list',companyId:c});
 const p={operation:'create',companyId:c,technicianId:id,title:'Visita técnica',scheduledAt:'2026-12-10T09:00:00-03:00',requestId:'task-qa-001'};
 assert.equal((await f.handle(f.req(agenda,'POST',p))).status,403);
 assert.equal((await f.handle(f.req(agenda,'POST',{operation:'status',taskId:id,status:'done',reason:'Visita concluída'}))).status,200);
 assert.equal((await f.handle(f.req(agenda,'POST',{operation:'status',taskId:id,status:'cancelled'}))).status,403);
 f.profile({ok:true,role:'admin'});
 assert.equal((await f.handle(f.req(agenda,'POST',p))).status,200);
 assert.equal((await f.handle(f.req(agenda,'POST',{...p,dueAt:'2026-12-09T09:00:00-03:00'}))).status,400);
 f.profile({ok:true,role:'cliente'});assert.equal((await f.handle(f.req(agenda))).status,403);
});
test('worksite version conflict preserves current record, validates progress and permission',async()=>{
 const f=fixture(),p={baseVersion:1,record:{phase:'Estrutura',status:'Em andamento',progress:45,log:[]}};
 assert.equal((await f.handle(f.req(site))).status,200);
 assert.equal((await f.handle(f.req(site,'POST',p))).status,200);
 assert.equal((await f.handle(f.req(site,'POST',{...p,record:{...p.record,progress:101}}))).status,400);
 f.conflict();const r=await f.handle(f.req(site,'POST',p));assert.equal(r.status,409);assert.equal((await r.json()).data.version,2);
 assert.equal((await f.handle(f.req(site,'GET',undefined,'bad.bad.bad'))).status,401);
 f.deny();assert.equal((await f.handle(f.req(site))).status,403);
});
