import test from 'node:test';
import assert from 'node:assert/strict';
import {createOriginalReportEmail} from './original-report-email-v1.mjs';
const actor={id:'qa-user',role:'tecnico'};
const payload={companyId:'qa-company',inspectionId:'qa-inspection',requestId:'qa-request-0001',
 to:'qa@example.invalid',cc:'qa@example.invalid',fileName:'vistoria.pdf',
 pdfBase64:Buffer.from('%PDF-1.7\n'+'synthetic fixture '.repeat(10)).toString('base64')};
function fixture({sendError=false,finishError=false,reserveError=false}={}){
 const rows=new Map();let sends=0,last;
 const run=createOriginalReportEmail({enabled:true,
  authorize:async(_,companyId)=>companyId==='qa-company'?{ok:true,companyId,companyName:'Empresa QA'}:null,
  reserve:async record=>{if(reserveError)throw Error('QA');const old=rows.get(record.requestId);if(old)return {...old,created:false};
   const row={fingerprint:record.fingerprint,status:'SENDING'};rows.set(record.requestId,row);return {...row,created:true};},
  finish:async(record,status)=>{if(finishError)throw Error('QA');rows.get(record.requestId).status=status;},
  send:async message=>{sends++;last=message;if(sendError)throw Error('QA');return {accepted:true};}});
 return {run,rows,get sends(){return sends},get last(){return last}};
}
test('disabled by default and requires configured dependencies',async()=>{
 assert.equal((await createOriginalReportEmail()(actor,payload)).code,'EMAIL_NOT_CONFIGURED');
 assert.throws(()=>createOriginalReportEmail({enabled:true}));
});
test('authorized original PDF, cc dedup, company scope, repeated request',async()=>{
 const f=fixture();
 assert.equal((await f.run(actor,payload)).ok,true);
 assert.equal(f.last.cc,undefined);
 assert.equal(f.last.attachment.bytes.toString('base64'),payload.pdfBase64);
 assert.equal((await f.run(actor,payload)).duplicate,true);
 assert.equal((await f.run(actor,{...payload,to:'other@example.invalid'})).code,'SEND_ALREADY_REGISTERED');
 assert.equal((await f.run({...actor,role:'cliente'},payload)).code,'ACCESS_DENIED');
 assert.equal((await f.run(actor,{...payload,companyId:'other'})).code,'ACCESS_DENIED');
 assert.equal(f.sends,1);
});
test('invalid input and failed reservation never send',async()=>{
 const f=fixture();
 for(const p of [{...payload,to:'a@example.invalid,b@example.invalid'},{...payload,fileName:'../bad.pdf'},
  {...payload,pdfBase64:Buffer.from('not pdf'.repeat(50)).toString('base64')}]){
  assert.equal((await f.run(actor,p)).ok,false);
 }
 assert.equal(f.sends,0);
 const g=fixture({reserveError:true});
 assert.equal((await g.run(actor,payload)).code,'EMAIL_LOG_FAILED');
 assert.equal(g.sends,0);
});
test('simultaneous retries reserve once',async()=>{
 const f=fixture();
 await Promise.all([f.run(actor,payload),f.run(actor,payload)]);
 assert.equal(f.sends,1);
});
test('uncertain delivery and failed post-send history never auto-resend',async()=>{
 const f=fixture({sendError:true});
 assert.equal((await f.run(actor,payload)).code,'EMAIL_SEND_UNCONFIRMED');
 assert.equal((await f.run(actor,payload)).code,'SEND_ALREADY_REGISTERED');
 assert.equal(f.sends,1);
 const g=fixture({finishError:true});
 assert.equal((await g.run(actor,payload)).historyPending,true);
 assert.equal((await g.run(actor,payload)).code,'SEND_ALREADY_REGISTERED');
 assert.equal(g.sends,1);
});
