import test from 'node:test';
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {makeSyntheticReportPdf,prepareSyntheticReportMail} from './original-report-email-qa-payload-v1.mjs';
import {createOriginalReportEmailHost} from './original-report-email-host-v1.mjs';
const companyId='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',subject='synthetic-qa',sender='qa@example.gmail.com'.replace('example.gmail','gmail');
test('PDF is deterministic, xref offsets and content stream length are valid',()=>{
 const bytes=makeSyntheticReportPdf(),s=bytes.toString('ascii');
 assert.deepEqual(bytes,makeSyntheticReportPdf());
 const xref=Number(/startxref\n(\d+)\n%%EOF/.exec(s)[1]);
 assert.equal(s.slice(xref,xref+4),'xref');
 const entries=s.slice(xref).split('\n').slice(3,8);
 assert.equal(entries.length,5);
 entries.forEach((e,i)=>assert.equal(s.slice(Number(e.slice(0,10)),Number(e.slice(0,10))+7),(i+1)+' 0 obj'));
 const stream=/\/Length (\d+) >>\nstream\n([\s\S]+?)endstream/.exec(s);
 assert.equal(Number(stream[1]),Buffer.byteLength(stream[2]));
});
test('exact approved self-test payload, no transmission',async()=>{
 const a=prepareSyntheticReportMail({companyId,subject,sender});
 const b=prepareSyntheticReportMail({companyId,subject,sender});
 assert.deepEqual(a.payload,b.payload);
 assert.equal(a.payload.to,sender);assert.equal(a.payload.cc,'');
 assert.equal(a.approval.SST_REPORT_MAIL_QA_PDF_SHA256,createHash('sha256').update(a.bytes).digest('hex'));
 const host=createOriginalReportEmailHost({env:{SST_ENVIRONMENT:'homologacao',NEON_BRANCH_ID:'br-noisy-mode-bess53yc',SST_ORIGINAL_REPORT_EMAIL_QA:'true',SST_PANEL_MAIL_PROVIDER:'gmail',SST_PANEL_MAIL_FROM:sender,SST_GMAIL_APP_PASSWORD:'aaaaaaaaaaaaaaaa',...a.approval},origin:'https://qa.example.invalid',createTransport:()=>{throw Error('network forbidden in test')}});
 assert.ok(host);
 assert.equal(await host.approvePayload({subject,company:companyId,payload:a.payload}),true);
 assert.equal(await host.approvePayload({subject,company:companyId,payload:{...a.payload,to:'other@gmail.com'}}),false);
 assert.throws(()=>prepareSyntheticReportMail({companyId,subject,sender:'qa@example.invalid'}));
});
