import test from 'node:test';
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {createOriginalReportEmailHost} from './original-report-email-host-v1.mjs';
const bytes=Buffer.from('%PDF-1.7\n'+'QA only '.repeat(20)),sha=createHash('sha256').update(bytes).digest('hex');
const company='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',subject='qa-subject',origin='https://qa.example.invalid';
const env={SST_ENVIRONMENT:'homologacao',NEON_BRANCH_ID:'br-noisy-mode-bess53yc',SST_ORIGINAL_REPORT_EMAIL_QA:'true',SST_REPORT_MAIL_QA_COMPANY:company,SST_REPORT_MAIL_QA_SUBJECT:subject,SST_REPORT_MAIL_QA_REQUEST_ID:'qa-request-0001',SST_REPORT_MAIL_QA_INSPECTION:'qa-inspection',SST_REPORT_MAIL_QA_TO:'qa@example.com',SST_REPORT_MAIL_QA_CC:'copy@example.com',SST_REPORT_MAIL_QA_FILENAME:'qa.pdf',SST_REPORT_MAIL_QA_PDF_SHA256:sha,SST_PANEL_MAIL_FROM:'sender@gmail.com',SST_PANEL_MAIL_PROVIDER:'gmail',SST_GMAIL_APP_PASSWORD:'abcdefghijklmnop'};
const payload={companyId:company,requestId:'qa-request-0001',inspectionId:'qa-inspection',to:'qa@example.com',cc:'copy@example.com',fileName:'qa.pdf',pdfBase64:bytes.toString('base64')};
const msg={to:payload.to,cc:payload.cc,subject:'QA',text:'QA',attachment:{filename:'qa.pdf',contentType:'application/pdf',bytes},idempotencyKey:'a'.repeat(64)};
const createTransport=()=>({sendMail:async()=>({accepted:[payload.to,payload.cc],rejected:[]})});
test('closed unless exact scoped approval and configured provider',async()=>{
 for(const e of [{},{...env,SST_ORIGINAL_REPORT_EMAIL_QA:'false'},{...env,SST_REPORT_MAIL_QA_PDF_SHA256:''},{...env,SST_PANEL_MAIL_PROVIDER:'other'}])assert.equal(createOriginalReportEmailHost({env:e,origin,createTransport}),null);
 const h=createOriginalReportEmailHost({env,origin,createTransport});assert.equal(await h.approvePayload({subject,company,payload}),true);
 for(const p of [{...payload,to:'other@example.com'},{...payload,cc:''},{...payload,requestId:'qa-request-0002'},{...payload,pdfBase64:Buffer.from('other').toString('base64')},{...payload,fileName:'other.pdf'},{...payload,inspectionId:'other'}])assert.equal(await h.approvePayload({subject,company,payload:p}),false);
 assert.equal(await h.approvePayload({subject:'other',company,payload}),false);
});
test('Gmail exact attachment, TLS, all recipients must be accepted; no transport on rejected message',async()=>{
 let count=0,closed=0;
 const h=createOriginalReportEmailHost({env,origin,createTransport:options=>{count++;assert.equal(options.secure,true);assert.equal(options.tls.rejectUnauthorized,true);return {close(){closed++},sendMail:async m=>{assert.deepEqual(m.attachments[0].content,bytes);assert.equal(m.disableFileAccess,true);assert.equal(m.disableUrlAccess,true);assert.deepEqual(m.cc,[payload.cc]);return {accepted:[payload.to],rejected:[payload.cc]};}};}});
 await assert.rejects(h.send({...msg,to:'other@example.com'}));assert.equal(count,0);
 assert.equal((await h.send(msg)).accepted,false);assert.deepEqual([count,closed],[1,1]);
 assert.equal((await createOriginalReportEmailHost({env,origin,createTransport}).send(msg)).accepted,true);
});
test('Resend exact PDF and stable key, provider failure never treated as success',async()=>{
 const e={...env,SST_PANEL_MAIL_PROVIDER:'resend',RESEND_API_KEY:'re_abcdefghijklmnop'};
 const h=createOriginalReportEmailHost({env:e,origin,fetcher:async(url,o)=>{assert.equal(url,'https://api.resend.com/emails');assert.equal(o.redirect,'error');assert.equal(o.headers['Idempotency-Key'],'auditar-report/'+msg.idempotencyKey);const b=JSON.parse(o.body);assert.equal(b.attachments[0].content,bytes.toString('base64'));assert.deepEqual(b.cc,[payload.cc]);return Response.json({id:'provider-id'});}});
 assert.equal((await h.send(msg)).accepted,true);
 const bad=createOriginalReportEmailHost({env:e,origin,fetcher:async()=>Response.json({error:'QA'},{status:503})});assert.equal((await bad.send(msg)).accepted,false);
});
