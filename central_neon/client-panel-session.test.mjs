import test from 'node:test';
import {createHash,webcrypto} from 'node:crypto';
if(!globalThis.crypto)Object.defineProperty(globalThis,'crypto',{value:webcrypto});
import assert from 'node:assert/strict';
import {ClientPanelSession} from './client-panel-session.mjs';
const a='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa',b='bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb',f='cccccccc-cccc-4ccc-cccc-cccccccccccc';
const perms={naoConformidades:true,indicadores:true,acoesCorretivas:true,tratativas:true,enviarEvidencia:true};
const jpeg=Buffer.from('ffd8ffe000104a46494600010100000100010000ffd9','hex');
const photoHash=createHash('sha256').update(jpeg).digest('hex');
function fixture(){
 let permissions={...perms},blocked=false,hold=null,wrong=false,corrupt=false;
 const calls=[];
 const session=new ClientPanelSession(async(path,opts)=>{
  calls.push({path,opts});
  assert.match(path,/^\/api\/v1\//);assert.equal(opts.redirect,'error');assert.equal(opts.cache,'no-store');
  if(path.endsWith('/login'))return Response.json({ok:true,protocol:'client-panel-v1',token:'qa.qa.qa',profile:{role:'cliente'},companies:[{id:a,name:'A'},{id:b,name:'B'}]});
  assert.equal(opts.headers.Authorization,'Bearer qa.qa.qa');
  if(blocked)return Response.json({ok:false},{status:403});
  if(path.includes('/panels/client/companies/'))return Response.json({ok:true,protocol:'client-panel-v1',source:'published_only',company:{id:path.split('/').at(-1),permissions}});
  if(path.includes('/followup?')){
   if(hold)await hold;
   return Response.json({ok:true,protocol:'company-followup-v1',companyId:wrong?b:a,items:[{id:f,title:'QA'}],total:1,summary:{open:1}});
  }
  if(path.endsWith('/action'))return Response.json({ok:true,companyId:a,findingId:f,canEdit:false,history:[]});
  if(path.endsWith('/events')){
   if(opts.method==='POST'){const p=JSON.parse(opts.body);return Response.json({ok:true,data:{ok:true,id:'treat_'+p.requestId}});}
   return Response.json({ok:true,data:{ok:true,companyId:a,topicId:f,events:[]}});
  }
  if(path.includes('/correction-evidence/')||path.includes('/external-photos/')){
   if(hold)await hold;
   assert.equal(opts.headers.Accept,'application/octet-stream');
   return new Response(jpeg,{headers:{'Content-Type':'application/octet-stream','Content-Length':String(jpeg.length),'X-Content-SHA256':corrupt?'0'.repeat(64):photoHash}});
  }
  if(path.endsWith('/correction-evidence')){
   if(opts.method==='POST')return Response.json({ok:true,companyId:a,findingId:f,correctionId:b,submissionStatus:'submitted'});
   return Response.json({ok:true,companyId:a,findingId:f,items:[{id:b,photos:[{kind:'after'}]}]});
  }
  if(path.endsWith('/external-photos'))return Response.json({ok:true,findingId:f,canManage:false,items:[{assetId:b,shared:true}]});
  throw Error('unexpected request');
 });
 return {session,calls,deny:()=>blocked=true,permissions:p=>permissions=p,hold:p=>hold=p,wrong:()=>wrong=true,corrupt:()=>corrupt=true};
}
test('client follows selected company, filters, read-only actions, shared evidence and treatment',async()=>{
 const x=fixture(),s=x.session;
 const catalog=await s.login('qa@example.com','qa');assert.equal(catalog.token,undefined);
 await assert.rejects(s.followup(a));
 await s.company(a);
 assert.equal((await s.followup(a,{classification:'Média',site:'Obra A',source:'external_report'})).total,1);
 assert.match(x.calls.at(-1).path,/classification=M%C3%A9dia/);
 assert.equal((await s.action(a,f)).canEdit,false);
 assert.deepEqual((await s.timeline(a,f)).events,[]);
 assert.equal((await s.sendTreatment(a,f,{message:'QA',requestId:'qa-request-1'})).id,'treat_qa-request-1');
 assert.equal((await s.photoList(a,f)).length,1);
 await assert.rejects(s.sendTreatment(a,f,{type:'revisao_tecnica',message:'QA',requestId:'qa-request-2'}));
 await assert.rejects(s.followup(b));
 x.permissions({...perms,acoesCorretivas:false,tratativas:false,indicadores:false});
 await s.company(a);
 await assert.rejects(s.action(a,f));await assert.rejects(s.timeline(a,f));
 assert.equal((await s.followup(a)).summary,null);
 x.deny();await assert.rejects(s.followup(a));assert.equal(s.signedIn,false);
});
test('stale company selection cannot display previous company response',async()=>{
 const x=fixture(),s=x.session;await s.login('qa@example.com','qa');await s.company(a);
 let release;const p=new Promise(r=>release=r);x.hold(p);
 const pending=s.followup(a);await s.company(b);release();
 await assert.rejects(pending,/Seleção alterada/);
});

test('client submits evidence only with permission and explicit confirmation',async()=>{
 const x=fixture(),s=x.session;await s.login('qa@example.com','qa');await s.company(a);
 const input={operationId:b,description:'Adequado',after:'A'.repeat(24),confirmed:true,reviewedForPrivacy:true};
 assert.equal((await s.correctionList(a,f)).length,1);
 assert.equal((await s.submitCorrection(a,f,input)).submissionStatus,'submitted');
 assert.equal(JSON.parse(x.calls.at(-1).opts.body).operationId,b);
 await assert.rejects(s.submitCorrection(a,f,{...input,reviewedForPrivacy:false}));
 await assert.rejects(s.submitCorrection(a,f,{...input,before:input.after}));
 await assert.rejects(s.submitCorrection(b,f,input));
 x.permissions({...perms,enviarEvidencia:false});await s.company(a);
 await assert.rejects(s.correctionList(a,f));await assert.rejects(s.submitCorrection(a,f,input));
});

test('private photographs are verified and returned as JPEG blobs',async()=>{
 const x=fixture(),s=x.session;await s.login('qa@example.com','qa');await s.company(a);
 for(const blob of [await s.correctionPhoto(a,f,b,'after'),await s.externalPhoto(a,f,b)]){
  assert.equal(blob.type,'image/jpeg');assert.deepEqual(Buffer.from(await blob.arrayBuffer()),jpeg);
 }
 await assert.rejects(s.correctionPhoto(a,f,b,'other'));
 await assert.rejects(s.externalPhoto(b,f,b));
 x.corrupt();await assert.rejects(s.correctionPhoto(a,f,b,'after'),/Integridade/);
 x.permissions({...perms,enviarEvidencia:false});await s.company(a);
 await assert.rejects(s.correctionPhoto(a,f,b,'after'),/Acesso/);
});
test('photo from previous selection or logged out session is discarded',async()=>{
 const x=fixture(),s=x.session;await s.login('qa@example.com','qa');await s.company(a);
 let release; x.hold(new Promise(r=>release=r));
 const p=s.correctionPhoto(a,f,b,'after');const checked=assert.rejects(p,/Seleção alterada/);
 await s.company(b);release();await checked;
 await s.company(a);x.hold(new Promise(r=>release=r));
 const q=s.externalPhoto(a,f,b);const checked2=assert.rejects(q,/Sessão encerrada/);
 s.logout();release();await checked2;
});
