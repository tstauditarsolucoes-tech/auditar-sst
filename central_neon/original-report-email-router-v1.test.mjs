import test from 'node:test';
import assert from 'node:assert/strict';
import {createOriginalReportEmailRouter} from './original-report-email-router-v1.mjs';
const company='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',origin='https://qa.example.invalid';
const payload={companyId:'legacy-company',inspectionId:'qa-inspection',requestId:'qa-request-0001',to:'qa@example.invalid',cc:'',fileName:'vistoria.pdf',pdfBase64:Buffer.from('%PDF-1.7\n'+'synthetic fixture '.repeat(10)).toString('base64')};
function req(body=payload,extra={}){
 return new Request(origin+'/api/v1/companies/'+company+'/reports/email',{method:'POST',headers:{authorization:'Bearer a.b.c','content-type':'application/json'},body:JSON.stringify(body),...extra});
}
function fixture({role='tecnico',privacy=true,budget=true}={}){
 const rows=new Map();let sends=0;
 const route=createOriginalReportEmailRouter({enabled:true,origin,verify:async()=> 'subject',approvePayload:async()=>privacy,allowRequest:async()=>budget,send:async()=>{sends++;return {accepted:true};},transaction:async(subject,cb)=>cb(async(sql,args)=>{
  assert.equal(subject,'subject');
  if(sql.includes('device_session'))return {rows:[{result:{ok:true,account:subject,role,companies:[{id:company,legacyId:'legacy-company',name:'QA',role:'technician'}]}}]};
  const p=JSON.parse(args[2]);assert.equal(args[0],company);
  if(args[1]==='reserve'){const old=rows.get(p.requestId);if(old)return {rows:[{result:{...old,created:false}}]};const r={fingerprint:p.fingerprint,status:'SENDING'};rows.set(p.requestId,r);return {rows:[{result:{...r,created:true}}]};}
  rows.get(p.requestId).status=p.status;return {rows:[{result:{ok:true}}]};
 })});
 return {route,rows,get sends(){return sends}};
}
test('default closed, routes only original email',async()=>{
 const r=createOriginalReportEmailRouter();
 assert.equal((await r(req())).status,503);
 assert.equal(await r(new Request(origin+'/other')),null);
});
test('authenticated legacy company mapping and duplicate suppression',async()=>{
 const f=fixture();
 assert.equal((await f.route(req())).status,200);
 assert.equal((await (await f.route(req())).json()).duplicate,true);
 assert.equal(f.sends,1);
});
test('client, wrong company, origin, privacy and budget rejected',async()=>{
 const f=fixture();
 assert.equal((await f.route(req({...payload,companyId:'other'}))).status,400);
 assert.equal((await f.route(req(payload,{headers:{origin:'https://other.invalid'}}))).status,403);
 assert.equal((await f.route(req(payload,{headers:{'content-type':'application/json'}}))).status,401);
 assert.equal((await fixture({role:'cliente'}).route(req())).status,403);
 assert.equal((await fixture({privacy:false}).route(req())).status,403);
 const b=fixture({budget:false});assert.equal((await b.route(req())).status,429);assert.equal(b.rows.size,0);
 assert.equal(f.sends,0);
});
