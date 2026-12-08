import test from 'node:test';
import assert from 'node:assert/strict';
import {createKnowledgeReportsRouter} from './knowledge-reports-router.mjs';
const c='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa',lib='/api/v1/knowledge/models',reports='/api/v1/companies/'+c+'/reports/';
const model={id:'auto-qa-model-001',ruleId:'nr-06',title:'Proteção',description:'Verificar condição',risk:'Contato',recommendation:'Adequar proteção',priority:'Alta',baseVersion:0};
function fixture(){
 let p={ok:true,role:'tecnico'},calls=[];
 const handle=createKnowledgeReportsRouter({verify:async t=>{if(t!=='qa.qa.qa')throw Error();return 'qa';},
  transaction:async(s,fn)=>fn(async(sql,args)=>{
   calls.push({s,sql,args});
   let result;
   if(sql.includes('panel_session'))result=p;
   else if(sql.includes('knowledge_sync'))result={ok:true,items:[],accepted:[],conflicts:[{id:model.id,version:2}],nextCursor:80};
   else if(sql.includes('periodic_report_preview'))result={ok:true,totals:{currentOpen:3},currentOpenIsSnapshot:true,pdfGenerated:false,deliveryConfigured:false};
   else result={ok:true,deliveryConfigured:false};
   return {rows:[{result}]};
  })});
 const req=(path,method='GET',body,token='qa.qa.qa')=>new Request('https://qa.example'+path,{method,headers:{authorization:'Bearer '+token,...(body===undefined?{}:{'content-type':'application/json'})},...(body===undefined?{}:{body:JSON.stringify(body)})});
 return {handle,req,calls,profile:v=>{p=v;}};
}
test('library read, cursor bounds and explicit admin publication',async()=>{
 const f=fixture();
 const res=await f.handle(f.req(lib+'?cursor=80&limit=20'));
 assert.equal(res.status,200);assert.equal((await res.json()).data.nextCursor,80);
 assert.deepEqual(JSON.parse(f.calls.at(-1).args[0]),{cursor:80,limit:20,changes:[]});
 assert.equal((await f.handle(f.req(lib+'?limit=81'))).status,400);
 assert.equal((await f.handle(f.req(lib,'POST',{changes:[model]}))).status,403);
 f.profile({ok:true,role:'admin',globalAdmin:true});
 const publish=await f.handle(f.req(lib,'POST',{changes:[model]}));assert.equal(publish.status,200);
 assert.equal((await publish.json()).data.conflicts[0].version,2);
 assert.equal((await f.handle(f.req(lib,'POST',{changes:[model,model]}))).status,400);
 assert.equal((await f.handle(f.req(lib,'POST',{changes:[{...model,description:'qa@example.com'}]}))).status,400);
 f.profile({ok:true,role:'cliente'});assert.equal((await f.handle(f.req(lib))).status,403);
});
test('reports and queue restricted to global admin, status flags preserved',async()=>{
 const f=fixture();
 assert.equal((await f.handle(f.req(reports+'monthly'))).status,403);
 f.profile({ok:true,role:'admin',globalAdmin:false});assert.equal((await f.handle(f.req(reports+'weekly'))).status,403);
 f.profile({ok:true,role:'admin',globalAdmin:true});
 const r=await f.handle(f.req(reports+'monthly'));const data=(await r.json()).data;
 assert.equal(data.currentOpenIsSnapshot,true);assert.equal(data.pdfGenerated,false);assert.equal(data.deliveryConfigured,false);
 assert.deepEqual(f.calls.at(-1).args,[c,'monthly']);
 assert.equal((await f.handle(f.req(reports+'settings','POST',{}))).status,405);
 assert.equal((await f.handle(f.req(reports+'settings'))).status,200);
 assert.equal((await f.handle(f.req('/api/v1/panels/admin/notification-status'))).status,200);
 assert.equal((await f.handle(f.req(reports+'weekly','GET',undefined,'bad.bad.bad'))).status,401);
});
