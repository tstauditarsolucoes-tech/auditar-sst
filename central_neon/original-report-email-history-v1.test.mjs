import test from 'node:test';
import assert from 'node:assert/strict';
import {createOriginalReportEmailHistoryRouter} from './original-report-email-history-v1.mjs';
const origin='https://qa.example.invalid',company='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
const path='/api/v1/companies/'+company+'/reports/email/history';
const req=(p=path,options={})=>new Request(origin+p,{headers:{authorization:'Bearer a.b.c'},...options});
const row={requestId:'qa-request-0001',inspectionId:'qa-inspection',to:'qa@example.invalid',cc:'',fileName:'qa.pdf',status:'UNKNOWN',createdAt:'2026-12-09T00:00:00Z',finishedAt:'2026-12-09T00:01:00Z',fingerprint:'private'};
test('history independent of sending, exact scope, sanitized output',async()=>{
 let reads=0;
 const h=createOriginalReportEmailHistoryRouter({enabled:true,origin,verify:async()=> 'qa',transaction:async(s,cb)=>cb(async(sql,args)=>{
  assert.equal(s,'qa');
  if(sql.includes('device_session'))return {rows:[{result:{ok:true,account:'qa',role:'tecnico',companies:[{id:company,role:'technician'}]}}]};
  assert.deepEqual(args,[company]);assert.match(sql,/original_report_email_history_v1/);reads++;return {rows:[{result:{ok:true,companyId:company,items:[row]}}]};
 })});
 assert.equal((await createOriginalReportEmailHistoryRouter()(req())).status,503);
 assert.equal((await h(req(path,{method:'POST'}))).status,405);
 assert.equal((await h(req(path,{headers:{}}))).status,401);
 assert.equal((await h(req(path.replace(company,'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb')))).status,403);
 const res=await h(req());assert.equal(res.status,200);assert.equal(res.headers.get('cache-control'),'private, no-store');
 const {items}=await res.json();assert.equal(items[0].status,'UNKNOWN');assert.equal(items[0].fingerprint,undefined);assert.equal(reads,1);
});
test('SQL denial remains denial even after positive session',async()=>{
 const h=createOriginalReportEmailHistoryRouter({enabled:true,origin,verify:async()=> 'qa',transaction:async(s,cb)=>cb(async sql=>{
  if(sql.includes('device_session'))return {rows:[{result:{ok:true,account:s,role:'admin',companies:[{id:company,role:'auditar_admin'}]}}]};
  throw Object.assign(Error('revoked'),{code:'42501'});
 })});
 assert.equal((await h(req())).status,403);
});
