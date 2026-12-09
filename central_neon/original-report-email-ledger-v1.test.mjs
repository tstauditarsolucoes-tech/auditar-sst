import test from 'node:test';
import assert from 'node:assert/strict';
import {createOriginalReportEmailLedger} from './original-report-email-ledger-v1.mjs';
const record={companyId:'qa-company',requestId:'qa-request-0001',fingerprint:'a'.repeat(64),inspectionId:'qa-inspection',to:'qa@example.invalid',cc:'',fileName:'vistoria.pdf',actorId:'never-trust-this'};
test('uses authenticated subject and separate committed transactions',async()=>{
 const calls=[];
 const ledger=createOriginalReportEmailLedger({subject:'verified-subject',transaction:async(subject,cb)=>{
  calls.push(['begin',subject]);
  const r=await cb(async(sql,args)=>{
   calls.push(['query',sql,args]);
   return {rows:[{result:args[1]==='reserve'?{created:true,status:'SENDING',fingerprint:record.fingerprint}:{ok:true}}]};
  });
  calls.push(['commit']);return r;
 }});
 assert.equal((await ledger.reserve(record)).created,true);
 assert.deepEqual(calls[2],['commit']);
 await ledger.finish(record,'SENT');
 assert.equal(calls[0][1],'verified-subject');
 const p=JSON.parse(calls[1][2][2]);assert.equal(p.actorId,undefined);assert.equal(p.to,record.to);
 assert.deepEqual(calls[5],['commit']);
});
test('refuses missing, malformed and failed database responses',async()=>{
 assert.throws(()=>createOriginalReportEmailLedger({subject:''}));
 const ledger=createOriginalReportEmailLedger({subject:'verified',transaction:async(_,cb)=>cb(async()=>({rows:[]}))});
 await assert.rejects(()=>ledger.reserve(record));
 await assert.rejects(()=>ledger.finish(record,'SENT'));
 await assert.rejects(()=>ledger.finish(record,'RETRY'));
});
