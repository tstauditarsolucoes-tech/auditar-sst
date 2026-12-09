import test from 'node:test';
import assert from 'node:assert/strict';
import {createPanelUpdateMailer,createGmailPanelUpdateMailer,processPanelUpdates} from './panel-update-email-worker-v1.mjs';
const id='00000000-0000-4000-8000-000000000048',job={state:'claimed',id,to:'qa@example.test'};
test('disabled worker makes no external calls',async()=>{const result=await processPanelUpdates({enabled:false,claim:()=>{throw Error('unexpected');}});assert.equal(result.claimed,0);});
test('Resend request contains a stable idempotency key and generic notice, not SST data',async()=>{
 const send=createPanelUpdateMailer({apiKey:'re_test_key_123456789',from:'avisos@example.test',fetcher:async(url,init)=>{
 assert.equal(url,'https://api.resend.com/emails');assert.equal(init.headers['Idempotency-Key'],'auditar-panel/'+id);assert.equal(init.redirect,'error');
 const p=JSON.parse(init.body);assert.deepEqual(p.to,['qa@example.test']);assert.equal(p.subject,'Auditar SST — Seu painel foi atualizado');assert.ok(p.text.includes('https://br-noisy-mode-bess53yc-auditarsst.compute.c-9.us-east-2.aws.neon.tech/'));assert.equal(p.attachments,undefined);assert.ok(!p.text.includes('private fixture'));
 return Response.json({id:'provider-123'});
 }});assert.equal(await send({...job,title:'private fixture'}),'provider-123');
});
test('missing or invalid secrets fail before claim',()=>{assert.throws(()=>createPanelUpdateMailer({apiKey:'',from:'x@example.test'}));assert.throws(()=>createPanelUpdateMailer({apiKey:'re_test_key_123456789',from:'bad\n@example.test'}));});
test('skipped, claimed, provider accepted and empty are recorded exactly once',async()=>{
 const q=[{state:'skipped'},job,{state:'empty'}],calls=[];
 const result=await processPanelUpdates({enabled:true,claim:async()=>q.shift(),send:async x=>{calls.push(['send',x.id]);return 'accepted-1';},finish:async(...x)=>{calls.push(x);return true;}});
 assert.deepEqual(calls,[['send',id],[id,true,'accepted-1']]);assert.equal(result.accepted,1);assert.equal(result.skipped,1);
});
test('ambiguous provider failure is not replayed',async()=>{
 let sent=0;const q=[job,{state:'empty'}];const result=await processPanelUpdates({enabled:true,claim:async()=>q.shift(),send:async()=>{sent++;throw Error('timeout');},finish:async(...x)=>{assert.deepEqual(x,[id,false,null]);return true;}});assert.equal(sent,1);assert.equal(result.failed,1);
});
test('provider accepted but ledger unavailable is reported without re-send',async()=>{
 let sent=0;const q=[job,{state:'empty'}];const result=await processPanelUpdates({enabled:true,claim:async()=>q.shift(),send:async()=>{sent++;return 'accepted-2';},finish:async()=>{throw Error('db');}});assert.equal(sent,1);assert.equal(result.accepted,1);assert.equal(result.historyPending,1);
});

test('Gmail sender uses secure SMTP, a generic notice and the same persistent message identifier',async()=>{
 const send=createGmailPanelUpdateMailer({from:'auditar-test@gmail.com',appPassword:'abcd efgh ijkl mnop',createTransport:options=>{
  assert.equal(options.host,'smtp.gmail.com');assert.equal(options.port,465);assert.equal(options.secure,true);assert.equal(options.tls.rejectUnauthorized,true);assert.equal(options.auth.pass,'abcdefghijklmnop');assert.equal(options.debug,false);
  return {sendMail:async p=>{assert.deepEqual(p.to,[job.to]);assert.equal(p.from.address,'auditar-test@gmail.com');assert.equal(p.messageId,'<auditar-panel-'+id+'@gmail.com>');assert.ok(p.text.includes('https://br-noisy-mode-bess53yc-auditarsst.compute.c-9.us-east-2.aws.neon.tech/'));assert.equal(p.attachments,undefined);return {accepted:[job.to],rejected:[]};}};
 }});assert.equal(await send(job),'auditar-panel-'+id);
});
test('Gmail rejects missing credentials and unconfirmed acceptance',async()=>{
 assert.throws(()=>createGmailPanelUpdateMailer({from:'auditar-test@gmail.com',appPassword:'',createTransport:()=>{throw Error('unexpected');}}));
 const send=createGmailPanelUpdateMailer({from:'auditar-test@gmail.com',appPassword:'abcdefghijklmnop',createTransport:()=>({sendMail:async()=>({accepted:[],rejected:[job.to]})})});await assert.rejects(()=>send(job),/provider_not_confirmed/);
});
