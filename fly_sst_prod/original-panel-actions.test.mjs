import test from 'node:test';
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {createPanelActions,isPanelAction,panelActionMaxBytes,patchEvidencePhotoUpload,patchClientAccessForm,PanelActionError} from './original-panel-actions.mjs';
import {createClientPanelStage} from './client-panel-runtime.mjs';
import {APP,ENVIRONMENT,BRANCH,EPOCH} from './config.mjs';

const C='2da52ca8-53b8-4df2-8588-c3812aa12b05',F='11111111-1111-4111-8111-111111111111',I='22222222-2222-4222-8222-222222222222';
const K='33333333-3333-4333-8333-333333333333',A='44444444-4444-4444-8444-444444444444',P='55555555-5555-4555-8555-555555555555';
const SUB='00d07c3a-13b2-4228-bbbe-c5dac34336f3';
const jpeg=Buffer.concat([Buffer.from([255,216,255,224]),Buffer.alloc(40,7),Buffer.from([255,217])]);
const pdf=Buffer.from('%PDF-1.4 test file content');

function db({role='cliente',globalAdmin=false,permissions={relatorios:true,naoConformidades:true,enviarEvidencia:true},mediaError=null,corruptMedia=false,noMedia=false,archived=false}={}){
 const calls=[];
 const mediaCalls=[];
 const objectReads=[];
 const keyFor=kind=>'companies/'+C+'/inspections/fixture-record/'+kind+'/'+A+'/'+createHash('sha256').update(kind==='pdf'?pdf:jpeg).digest('hex');
 const transaction=async(subject,cb)=>cb(async(sql,args=[])=>{
  calls.push({subject,sql,args});
  const r=v=>({rows:[{result:v}]});
  if(sql.includes('panel_session_v1()'))return r({ok:true,role,globalAdmin});
  if(sql.includes('client_panel_visible_v1('))return r(args[0]===C&&!archived);
  if(sql.includes('r2_shadow_receipt_v1(')){
   const [company,family,inspection,asset,finding,kind,mode]=args;
   mediaCalls.push({subject,company,inspectionId:inspection,kind,assetId:asset});
   assert.equal(family,'portal');assert.equal(mode,'recover');assert.equal(finding,null);
   if(mediaError)throw Object.assign(Error('media failure'),{code:mediaError});
   if(subject!==SUB||company!==C||inspection!==I||asset!==A||role!=='cliente'||permissions.relatorios!==true)throw Object.assign(Error('forbidden'),{code:'42501'});
   const bytes=kind==='pdf'?pdf:jpeg;
   return r({ok:true,provider:'cloudflare-r2',reserved:true,verified:true,recordId:'fixture-record',objectKey:keyFor(kind),companyId:C,inspectionId:I,assetId:A,kind,mime:kind==='pdf'?'application/pdf':'image/jpeg',size:bytes.length,sha256:createHash('sha256').update(bytes).digest('hex')});
  }
  if(sql.includes('treatment_post('))return r({ok:true,duplicate:false,eventId:'e1'});
  if(sql.includes('treatment_email_preferences('))return r({ok:true,enabled:JSON.parse(args[1]).enabled});
  if(sql.includes('submit_correction('))return r({ok:true,correction_id:K});
  if(sql.includes('finding_correction_evidence_v1(')){
   const mode=args[2];
   if(mode==='list')return r({ok:true,companyId:args[0],findingId:args[1],items:[{id:K,status:'pending',created_at:'2026-12-25T10:00:00Z',description:'Corrigido',photos:[{kind:'after'}]}]});
   if(mode==='submit')return r({ok:true,companyId:args[0],findingId:args[1],correctionId:K,submissionStatus:'submitted'});
  }
  if(sql.includes('review_correction('))return r({correction_id:args[1],finding_status:args[2]==='approved'?'resolved':'open'});
  if(sql.includes('original_client_pdfs_v1($1::uuid,NULL,NULL)'))return r({ok:true,items:[{inspectionId:I,fileId:P,filename:'externo.pdf',source:'external'},{inspectionId:I,fileId:A,filename:'relatorio-'+A+'.pdf',source:'app'}]});
  if(sql.includes('original_client_pdfs_v1($1::uuid,$2::uuid,$3::uuid)'))return r({ok:true,filename:'relatorio-'+args[2]+'.pdf',base64:pdf.toString('base64')});
  if(sql.includes('original_visible_catalog_v1($1::uuid,true)'))return r({ok:true,company:{id:C,permissions,inspections:[{id:I,title:'Vistoria',site:'Obra',date:'2026-12-20'}],nonConformities:[{id:F,status:'AGUARDANDO VALIDACAO'}]}});
  if(sql.includes('original_visible_catalog_v1(NULL,false)'))return r({ok:true,companies:[{id:'99999999-9999-4999-8999-999999999999'},{id:C}]});
  if(sql.includes('original_evidence_queue_v1(')){
   if(args[0]!==C)throw Object.assign(Error('forbidden'),{code:'42501'});
   return r({ok:true,evidences:[{id:K,ncId:F,status:'PENDENTE_VALIDACAO'}]});
  }
  if(sql.includes('portal_media_v1(')){
   if(args[2]==='list')return r({ok:true,items:[{kind:'photo',assetId:A},{kind:'pdf',assetId:P}]});
   return r({ok:true,kind:'photo',assetId:args[4],mime:'image/jpeg',size:jpeg.length,base64:jpeg.toString('base64'),sha256:createHash('sha256').update(jpeg).digest('hex')});
  }
  if(sql.includes('original_panel_archive_change_v1('))return r({ok:true,archived:args[1],changed:true});
  if(sql.includes('original_panel_config_v1(')){
   if(args[0]==='read')return r({ok:true,companyId:args[1],config:args[1]===C?{audience:'diretoria',modules:{cipa:false},home:{},highlights:[],order:[]}:null});
   if(args[0]==='save'){const cfg=JSON.parse(args[2]);if(cfg.audience!=='gerencia'&&cfg.audience!=='diretoria')throw Object.assign(Error('invalid'),{code:'22023'});return r({ok:true,companyId:args[1],config:cfg});}
   if(args[0]==='copy')return r({ok:true,companyId:args[3],config:null});
  }
  throw Error('unexpected sql '+sql);
 });
 const binding={put:async()=>{throw Error('unexpected write');},get:async key=>{
   objectReads.push(key);
   const kind=['pdf','photo'].find(k=>key===keyFor(k));
   if(!kind)return null;
   const bytes=Buffer.from(kind==='pdf'?pdf:jpeg);
   if(corruptMedia)bytes[bytes.length-1]^=1;
   return {key,size:bytes.length,httpMetadata:{contentType:kind==='pdf'?'application/pdf':'image/jpeg'},arrayBuffer:async()=>Uint8Array.from(bytes).buffer};
 }};
 const createMedia=options=>createClientPanelStage({...options,mediaOptions:{env:{
  FLY_APP_NAME:APP,SST_ENVIRONMENT:ENVIRONMENT,NEON_BRANCH_ID:BRANCH,SST_SYNC_EPOCH:EPOCH,SST_CLIENT_MEDIA_STAGE:'true'
 },binding}});
 return {calls,mediaCalls,objectReads,run:createPanelActions({transaction,createMedia:noMedia?null:createMedia})};
}
const run=(h,method,args)=>h.run({method,args,subject:SUB});
const rejects=async(p,status,re)=>{await assert.rejects(p,e=>e instanceof PanelActionError&&e.status===status&&(!re||re.test(e.message)));};

test('action list and body limits',()=>{
 assert.equal(isPanelAction('clientPortalSubmitEvidence'),true);
 assert.equal(isPanelAction('clientPortalCompanyData'),false);
 assert.equal(panelActionMaxBytes('clientPortalSubmitEvidence'),1000000);
 assert.equal(panelActionMaxBytes('clientPortalTreatmentPost'),4096);
});

test('treatment message and e-mail preferences go through the central routers as the session subject',async()=>{
 const h=db();
 const post=await run(h,'clientPortalTreatmentPost',[C,'GERAL',{type:'mensagem',message:'Olá',requestId:'req-12345678'}]);
 assert.deepEqual(post,{duplicate:false,eventId:'e1',ok:true});
 const call=h.calls.find(x=>x.sql.includes('treatment_post('));
 assert.equal(call.subject,SUB);assert.deepEqual(call.args.slice(0,2),[C,'GERAL']);
 await rejects(run(h,'clientPortalTreatmentPost',[C,'GERAL',{type:'resposta_tecnica',message:'x',requestId:'req-12345678'}]),403);
 await rejects(run(h,'clientPortalTreatmentPost',[C,'not-a-topic',{message:'x'}]),400);
 const prefs=await run(h,'clientTreatmentEmailPrefsSet',[C,{enabled:true,correcoes:false,apoio:false,respostas:true,validacoes:false}]);
 assert.equal(prefs.ok,true);assert.equal(prefs.enabled,true);
 await rejects(run(h,'clientTreatmentEmailPrefsSet',[C,{enabled:true}]),400,/Preferências/);
});

test('report PDF prefers the app report of the inspection and returns base64',async()=>{
 const h=db();
 const r=await run(h,'clientPortalReportPdf',[C,I]);
 assert.equal(r.ok,true);assert.equal(Buffer.from(r.base64,'base64').toString(),pdf.toString());assert.equal(r.mimeType,'application/pdf');
 assert.deepEqual(h.mediaCalls,Array(2).fill({subject:SUB,company:C,inspectionId:I,kind:'pdf',assetId:A}));
 assert.ok(!h.calls.some(x=>x.sql.includes('original_client_pdfs_v1($1::uuid,$2::uuid,$3::uuid)')));
 await rejects(run(h,'clientPortalReportPdf',[C,F]),404,/PDF/);
 await rejects(run(h,'clientPortalReportPdf',[C,'x']),400);
});

test('explicit published PDF uses the same R2 path, preserving the external PDF contract',async()=>{
 const h=db();
 const app=await run(h,'clientPortalPublishedPdfFile',[C,I,A]);
 assert.deepEqual(app,{ok:true,inspectionId:I,fileId:A,filename:'relatorio-'+A+'.pdf',mime:'application/pdf',base64:pdf.toString('base64')});
 const external=await run(h,'clientPortalPublishedPdfFile',[C,I,P]);
 assert.equal(external.fileId,P);assert.equal(external.base64,pdf.toString('base64'));
 assert.deepEqual(h.calls.at(-1).args,[C,I,P]);
 assert.equal(h.mediaCalls.length,2);
 await rejects(run(h,'clientPortalPublishedPdfFile',[C,I,F]),404);
});

test('app PDFs and photos fail closed after revocation, R2 failure or corruption, without raw SQL fallback',async()=>{
 for(const [opts,status] of [[{mediaError:'42501'},403],[{mediaError:'P0002'},404],[{mediaError:'23514'},503],[{corruptMedia:true},503],[{noMedia:true},503],[{permissions:{relatorios:false}},403],[{archived:true},403],[{role:'admin'},403]]){
  const h=db(opts);
  for(const [method,args] of [['clientPortalReportPdf',[C,I]],['clientPortalPublishedPdfFile',[C,I,A]],['clientPortalPhotoEvidenceFile',[C,I+':'+A]]]){
   await rejects(run(h,method,args),status);
  }
  assert.ok(!h.calls.some(x=>x.sql.includes('original_client_pdfs_v1($1::uuid,$2::uuid,$3::uuid)')||(x.sql.includes('portal_media_v1(')&&x.args[2]==='get')));
  if(opts.archived||opts.role==='admin')assert.equal(h.objectReads.length,0);
 }
});

test('published photos are listed per inspection and opened with integrity checks',async()=>{
 const h=db();
 const list=await run(h,'clientPortalPhotoEvidenceList',[C]);
 assert.deepEqual(list,{ok:true,items:[{id:I+':'+A,recordId:I,category:'Inspeção',title:'Vistoria',sector:'Obra',date:'2026-12-20'}],limited:false});
 const file=await run(h,'clientPortalPhotoEvidenceFile',[C,I+':'+A]);
 assert.equal(file.mimeType,'image/jpeg');assert.equal(file.base64,jpeg.toString('base64'));
 await rejects(run(h,'clientPortalPhotoEvidenceFile',[C,I+':'+A+':x']),400);
 await rejects(run(db({permissions:{relatorios:false}}),'clientPortalPhotoEvidenceList',[C]),403);
});

test('client evidence: history, text-only correction and reviewed JPEG photo',async()=>{
 const h=db();
 const mine=await run(h,'clientPortalMyEvidence',[C]);
 assert.deepEqual(mine,{ok:true,evidences:[{id:K,ncId:F,date:'2026-12-25T10:00:00Z',note:'Corrigido',status:'PENDENTE_VALIDACAO',hasPhoto:true}]});
 const textOnly=await run(h,'clientPortalSubmitEvidence',[C,F,'  Trocado o extintor  ',null]);
 assert.equal(textOnly.ok,true);
 const sub=h.calls.find(x=>x.sql.includes('submit_correction('));assert.equal(sub.args[2],'Trocado o extintor');
 await rejects(run(h,'clientPortalSubmitEvidence',[C,F,'   ',null]),400,/Descreva/);
 const photo=await run(h,'clientPortalSubmitEvidence',[C,F,'',{mimeType:'image/jpeg',base64:jpeg.toString('base64'),reviewedForPrivacy:true}]);
 assert.equal(photo.ok,true);
 const sent=JSON.parse(h.calls.find(x=>x.sql.includes('finding_correction_evidence_v1(')&&x.args[2]==='submit').args[3]);
 assert.equal(sent.after,jpeg.toString('base64'));assert.equal(sent.reviewedForPrivacy,true);assert.match(sent.description,/Fotografia/);
 await rejects(run(h,'clientPortalSubmitEvidence',[C,F,'x',{mimeType:'image/png',base64:'AAAA',reviewedForPrivacy:true}]),400,/JPG/);
 await rejects(run(h,'clientPortalSubmitEvidence',[C,F,'x',{mimeType:'image/jpeg',base64:jpeg.toString('base64')}]),400,/privacidade/);
});

test('staff review finds the evidence company and records the decision',async()=>{
 const h=db({role:'admin',globalAdmin:true});
 const ok=await run(h,'clientPortalReviewEvidence',[K,'VALIDADA']);
 assert.equal(ok.ok,true);
 const review=h.calls.find(x=>x.sql.includes('review_correction('));
 assert.deepEqual(review.args.slice(0,4),[C,K,'approved','']);
 await run(h,'clientPortalReviewEvidence',[K,'REJEITADA']);
 assert.equal(h.calls.filter(x=>x.sql.includes('review_correction(')).at(-1).args[2],'rejected');
 await rejects(run(h,'clientPortalReviewEvidence',[A,'VALIDADA']),404);
 await rejects(run(db(),'clientPortalReviewEvidence',[K,'VALIDADA']),403);
});

test('archive and restore panel, logo and invalid calls',async()=>{
 const h=db({role:'admin',globalAdmin:true});
 assert.equal((await run(h,'clientPortalAdminArchivePanel',[C,''])).ok,true);
 assert.deepEqual(h.calls.at(-1).args,[C,true,'Arquivado pela Central ADM.']);
 assert.equal((await run(h,'clientPortalAdminRestorePanel',[C])).ok,true);
 assert.deepEqual(h.calls.at(-1).args,[C,false,'']);
 assert.deepEqual(await run(h,'clientPortalCompanyLogo',[C]),{ok:true,available:false});
 await rejects(run(h,'clientPortalCompanyData',[C]),400);
});

test('photo upload patch converts to JPEG and asks for the privacy review',()=>{
 const src="a;reader.onload=()=>{\n   const raw=String(reader.result||'');send({mimeType:file.type,base64:raw.split(',')[1]||''});\n  };b";
 const out=patchEvidencePhotoUpload(src);
 assert.ok(out.includes("send({mimeType:'image/jpeg',base64:image,reviewedForPrivacy:true})"));
 assert.ok(out.includes('window.confirm('));assert.ok(out.includes('function auditarFlyJpeg('));
 assert.equal(out.includes('mimeType:file.type'),false);
 assert.throws(()=>patchEvidencePhotoUpload('nothing'),/evidence_upload_patch_failed/);
});

test('panel configuration: read, save and copy per company; groups are not yet available',async()=>{
 const h=db({role:'admin',globalAdmin:true});
 const cfg=await run(h,'clientPortalAdminPanelConfig',['company',C]);
 assert.deepEqual(cfg,{ok:true,scopeType:'company',scopeId:C,resolved:{audience:'diretoria',modules:{cipa:false},home:{},highlights:[],order:[]}});
 assert.equal((await run(h,'clientPortalAdminPanelConfig',['company',F])).resolved,null);
 await rejects(run(h,'clientPortalAdminPanelConfig',['group',C]),404,/grupo/);
 const saved=await run(h,'clientPortalAdminSavePanelConfig',[{scopeType:'company',scopeId:C,preset:'PERSONALIZADO',audience:'gerencia',modules:{summary:true},home:{summary:true},highlights:['actions'],order:['summary']}]);
 assert.equal(saved.ok,true);
 const call=h.calls.find(x=>x.sql.includes('original_panel_config_v1(')&&x.args[0]==='save');
 assert.deepEqual(JSON.parse(call.args[2]),{preset:'PERSONALIZADO',audience:'gerencia',modules:{summary:true},home:{summary:true},highlights:['actions'],order:['summary']});
 await rejects(run(h,'clientPortalAdminSavePanelConfig',[{scopeType:'company',scopeId:C,audience:'x',modules:{},home:{},highlights:[],order:[]}]),400);
 await rejects(run(h,'clientPortalAdminSavePanelConfig',[{scopeType:'group',scopeId:C,audience:'gerencia'}]),404);
 assert.equal((await run(h,'clientPortalAdminCopyPanelConfig',[C,F])).ok,true);
 assert.deepEqual(h.calls.at(-1).args,['copy',C,F]);
 await rejects(run(h,'clientPortalAdminCopyPanelConfig',[C,C]),400);
});

test('client access: invitation by e-mail, edit of an existing client and the list with pending invitations',async()=>{
 const U='66666666-6666-4666-8666-666666666666';
 const perms={indicadores:true,naoConformidades:true,acoesCorretivas:true,relatorios:true,enviarEvidencia:false,tratativas:false};
 const users=[{id:U,name:'Cliente B',email:'b@empresa.com',username:'b',active:true,role:'cliente',clientPermissions:perms,companyIds:[C]}];
 const invites=[{id:K,name:'Novo Cliente',email:'novo@empresa.com',companyId:C,active:true,permissions:perms,expiresAt:'2027-01-11T12:00:00Z',expired:false}];
 const calls=[];let fault=null,missing=false;
 const transaction=async(subject,cb)=>cb(async(sql,args=[])=>{
  calls.push({subject,sql,args});
  if(sql.includes('legacy_client_users()'))return {rows:[{result:users}]};
  if(sql.includes('original_client_invite_v1($1,$2::uuid,$3::jsonb)')){
   if(missing)throw Object.assign(Error('function does not exist'),{code:'42883'});
   if(fault)throw fault;
   const [mode,id,payload]=args;
   if(mode==='list')return {rows:[{result:{ok:true,invites}}]};
   if(mode==='save')return {rows:[{result:{ok:true,id:id??K,status:'pending',email:JSON.parse(payload).email}}]};
   if(mode==='edit_user')return {rows:[{result:{ok:true,id}}]};
  }
  throw Error('unexpected statement');
 });
 const h={run:createPanelActions({transaction})};
 assert.equal(isPanelAction('clientPortalAdminUsers'),true);assert.equal(isPanelAction('clientPortalAdminSaveClient'),true);
 const list=await run(h,'clientPortalAdminUsers',[]);
 assert.deepEqual(list,{ok:true,users:[users[0],{id:'convite:'+K,name:'Novo Cliente',email:'novo@empresa.com',username:'novo@empresa.com',active:true,role:'cliente',clientPermissions:perms,companyIds:[C],pending:true,expired:false}]});
 assert.ok(calls.every(c=>c.subject===SUB));
 missing=true;
 assert.deepEqual(await run(h,'clientPortalAdminUsers',[]),{ok:true,users});
 missing=false;
 // New invitation: e-mail normalised, no password, fixed SQL arguments.
 const saved=await run(h,'clientPortalAdminSaveClient',[{id:'',name:' Novo Cliente ',email:' Novo@Empresa.com ',companyId:C,active:true,clientPermissions:perms}]);
 assert.equal(saved.ok,true);assert.equal(saved.id,'convite:'+K);
 assert.match(saved.message,/novo@empresa\.com/);assert.match(saved.message,/https:\/\/auditar-sst-qa\.fly\.dev\/primeiro-acesso/);
 let c=calls.at(-1);assert.deepEqual(c.args.slice(0,2),['save',null]);
 assert.deepEqual(JSON.parse(c.args[2]),{name:'Novo Cliente',email:'novo@empresa.com',companyId:C,active:true,permissions:perms});
 // A pending invitation is edited by its own id.
 await run(h,'clientPortalAdminSaveClient',[{id:'convite:'+K,name:'Novo Cliente',email:'novo@empresa.com',companyId:C,active:false,clientPermissions:perms}]);
 c=calls.at(-1);assert.deepEqual(c.args.slice(0,2),['save',K]);assert.equal(JSON.parse(c.args[2]).active,false);
 // An existing client keeps the e-mail; name, active and permissions change.
 const edited=await run(h,'clientPortalAdminSaveClient',[{id:U,name:'Cliente B',email:'ignorado@empresa.com',companyId:C,active:false,clientPermissions:{...perms,tratativas:true}}]);
 assert.equal(edited.message,'Acesso atualizado.');
 c=calls.at(-1);assert.deepEqual(c.args.slice(0,2),['edit_user',U]);
 assert.deepEqual(JSON.parse(c.args[2]),{name:'Cliente B',companyId:C,active:false,permissions:{...perms,tratativas:true}});
 // Invalid requests never reach the database.
 const before=calls.length;
 for(const bad of [
  {id:'',name:'Novo Cliente',email:'sem-arroba',companyId:C,active:true,clientPermissions:perms},
  {id:'',name:'Novo Cliente',email:'a@b.com',companyId:C,active:true,clientPermissions:{indicadores:true}},
  {id:'',name:'Novo Cliente',email:'a@b.com',companyId:C,active:true,clientPermissions:perms,password:'x'},
  {id:'convite:nao-e-uuid',name:'Novo Cliente',email:'a@b.com',companyId:C,active:true,clientPermissions:perms},
  {id:'',name:'No',email:'a@b.com',companyId:C,active:true,clientPermissions:perms},
  {id:'',name:'Novo Cliente',email:'a@b.com',companyId:'x',active:'sim',clientPermissions:perms}
 ])await rejects(run(h,'clientPortalAdminSaveClient',[bad]),400);
 await rejects(run(h,'clientPortalAdminUsers',['extra']),400);
 assert.equal(calls.length,before+0);
 // Database refusals become clear messages.
 const save=()=>run(h,'clientPortalAdminSaveClient',[{id:'',name:'Novo Cliente',email:'a@b.com',companyId:C,active:true,clientPermissions:perms}]);
 fault=Object.assign(Error('registration unavailable'),{code:'23505'});await rejects(save(),409,/já tem acesso/);
 fault=Object.assign(Error('invitation conflict'),{code:'23505'});await rejects(save(),409,/convite pendente da Minha CIPA ou da diretoria/);
 fault=Object.assign(Error('company change unavailable'),{code:'22023'});await rejects(save(),400,/trocar a empresa/);
 fault=Object.assign(Error('company scope unavailable'),{code:'42501'});await rejects(save(),403);
 fault=Object.assign(Error('boom'),{code:'08006'});await rejects(save(),503);
});

test('client form patch fails closed when the original panel changes',()=>{
 assert.throws(()=>patchClientAccessForm({html:'<html></html>',js:'x'}),/client_form_patch_failed/);
});

test('management records, client requests and the treatment inbox call fixed functions with validated arguments',async()=>{
 const calls=[];let fault=null;
 const transaction=async(subject,cb)=>cb(async(sql,args=[])=>{
  calls.push({subject,sql,args});if(fault)throw fault;
  if(sql.includes('original_management_record_v1($1,$2::uuid,$3::jsonb)'))return {rows:[{result:{ok:true,id:K}}]};
  if(sql.includes('treatment_inbox_v1($1::uuid)'))return {rows:[{result:{ok:true,companyId:C,threads:[{topicId:'GERAL',title:'Comunicação geral',status:'Aguardando Auditar'}],summary:{awaitingAuditar:1,awaitingClient:0,overdue:0}}}]};
  throw Error('unexpected statement');
 });
 const h={run:createPanelActions({transaction})};
 for(const m of ['clientPortalAdminSaveManagementRecord','clientPortalSubmitRequest','clientPortalTreatmentInbox'])assert.equal(isPanelAction(m),true,m);
 const record={id:'',companyId:C,type:'document',title:'PGR',description:'Programa de gerenciamento de riscos',status:'vigente',priority:'media',dueDate:'2027-03-01'};
 const saved=await run(h,'clientPortalAdminSaveManagementRecord',[record]);
 assert.deepEqual(saved,{ok:true,id:K,message:'Registro salvo.'});
 let c=calls.at(-1);assert.equal(c.subject,SUB);assert.deepEqual(c.args.slice(0,2),['save',C]);
 assert.deepEqual(JSON.parse(c.args[2]),{id:'',type:'document',title:'PGR',description:'Programa de gerenciamento de riscos',status:'vigente',priority:'media',dueDate:'2027-03-01'});
 const sent=await run(h,'clientPortalSubmitRequest',[C,'Preciso de treinamento','NR-35','alta']);
 assert.deepEqual(sent,{ok:true,message:'Solicitação enviada à Auditar.'});
 c=calls.at(-1);assert.deepEqual(c.args.slice(0,2),['request',C]);assert.deepEqual(JSON.parse(c.args[2]),{title:'Preciso de treinamento',description:'NR-35',priority:'alta'});
 const inbox=await run(h,'clientPortalTreatmentInbox',[C]);
 assert.equal(inbox.ok,true);assert.equal(inbox.threads[0].topicId,'GERAL');assert.deepEqual(inbox.summary,{awaitingAuditar:1,awaitingClient:0,overdue:0});
 assert.deepEqual(calls.at(-1).args,[C]);
 const before=calls.length;
 for(const bad of [{...record,companyId:'x'},{...record,extra:'1'},{...record,title:7},{...record,description:'d'.repeat(4001)}])
  await rejects(run(h,'clientPortalAdminSaveManagementRecord',[bad]),400);
 await rejects(run(h,'clientPortalSubmitRequest',[C,'Assunto','Texto']),400);
 await rejects(run(h,'clientPortalSubmitRequest',['x','Assunto','Texto','normal']),400);
 await rejects(run(h,'clientPortalTreatmentInbox',[C,'extra']),400);
 assert.equal(calls.length,before);
 fault=Object.assign(Error('request limit'),{code:'23514'});
 await rejects(run(h,'clientPortalSubmitRequest',[C,'Assunto','Texto','normal']),429,/Limite diário/);
 fault=Object.assign(Error('invalid record'),{code:'22023'});
 await rejects(run(h,'clientPortalAdminSaveManagementRecord',[record]),400,/Confira os campos/);
 fault=Object.assign(Error('forbidden'),{code:'42501'});
 await rejects(run(h,'clientPortalTreatmentInbox',[C]),403);
});

test('cancel invitation: only pending invitation ids, actor forwarded, accepted or stale invites rejected',async()=>{
 let result={ok:true,id:K,status:'cancelled'},err=null;const calls=[];
 const h={run:createPanelActions({transaction:async(subject,fn)=>fn(async(sql,args)=>{
  calls.push({subject,sql,args});if(err)throw err;return {rows:[{result}]};
 })})};
 for(const args of [[K],['convite:x'],['convite:'+K,'extra'],[{'id':'convite:'+K}]])await rejects(run(h,'clientPortalAdminCancelClientInvite',args),400);
 assert.equal(calls.length,0);
 assert.deepEqual(await run(h,'clientPortalAdminCancelClientInvite',['convite:'+K]),{ok:true,id:'convite:'+K,message:'Convite cancelado.'});
 assert.deepEqual(calls[0].args,['cancel',K,null]);assert.equal(calls[0].subject,SUB);assert.match(calls[0].sql,/original_client_invite_v1/);
 err=Object.assign(Error('invitation unavailable'),{code:'23505'});await rejects(run(h,'clientPortalAdminCancelClientInvite',['convite:'+K]),409);
 err=Object.assign(Error('forbidden'),{code:'42501'});await rejects(run(h,'clientPortalAdminCancelClientInvite',['convite:'+K]),403);
 err=null;result={ok:true,id:K,status:'accepted'};await rejects(run(h,'clientPortalAdminCancelClientInvite',['convite:'+K]),503);
});
test('archive management record: explicit company, id, type and precise revision, no physical delete',async()=>{
 let result={ok:true,id:K,archived:true,changed:true},err=null;const calls=[];
 const h={run:createPanelActions({transaction:async(subject,fn)=>fn(async(sql,args)=>{
  calls.push({subject,sql,args});if(err)throw err;return {rows:[{result}]};
 })})};
 const p={companyId:C,id:K,type:'document',updatedAt:'2026-12-28T12:00:00.123456+00:00'};
 for(const bad of [{...p,companyId:'x'},{...p,type:'other'},{...p,updatedAt:'yesterday'},{...p,id:'x'},{...p,extra:'delete'},{...p,updatedAt:'2026-12-28T12:00:00'}])
  await rejects(run(h,'clientPortalAdminDeleteManagementRecord',[bad]),400);
 assert.equal(calls.length,0);
 assert.equal((await run(h,'clientPortalAdminDeleteManagementRecord',[p])).ok,true);
 assert.deepEqual(calls[0].args,['archive',C,JSON.stringify({id:K,type:'document',updatedAt:p.updatedAt})]);assert.equal(calls[0].subject,SUB);
 for(const [code,status] of [['42501',403],['P0002',404],['23505',409],['22023',400]]){err=Object.assign(Error('record changed'),{code});await rejects(run(h,'clientPortalAdminDeleteManagementRecord',[p]),status);}
 err=null;result={ok:true,id:K,archived:true,changed:false};assert.equal((await run(h,'clientPortalAdminDeleteManagementRecord',[p])).ok,true);
 result={ok:true,id:K,archived:false,changed:true};await rejects(run(h,'clientPortalAdminDeleteManagementRecord',[p]),503);
});

const G='11110000-1111-4111-8111-111111111111',G2='22220000-2222-4222-8222-222222222222',U='33330000-3333-4333-8333-333333333333',U2='44440000-4444-4444-8444-444444444444',U3='55550000-5555-4555-8555-555555555555',CO2='66660000-6666-4666-8666-666666666666';
const groupFixture=({role='admin',globalAdmin=true,companyRole=null,archived=false,badHash=false}={})=>{
 const calls=[],data={groups:[{id:G,name:'QA Grupo A'},{id:G2,name:'QA Grupo B'}],units:[
  {id:U,groupId:G,companyId:C,name:'QA Unidade A',cnpj:'11111111111111'},
  {id:U2,groupId:G,companyId:'',name:'QA Sem vínculo',cnpj:'22222222222222'},
  {id:U3,groupId:G2,companyId:CO2,name:'QA Unidade B',cnpj:'33333333333333'}]};
 const co={id:C,inspections:[{id:I,title:'Vistoria QA',status:'published',date:'2026-12-25T12:00:00Z'},{id:K,status:'draft'}],permissions:{relatorios:true}};
 const stats={ok:true,companyId:C,app:{workers:{count:4}},published:{awaiting:2,open:1,photoLinks:3,publishedInspections:1,publishedAppInspections:0},
  recentInspections:[{id:I,source:'external',title:'Vistoria QA',inspected_at:'2026-12-25T12:00:00Z'}]};
 const transaction=async(subject,fn)=>fn(async(sql,args=[])=>{
  calls.push({subject,sql,args});const r=result=>({rows:[{result}]});
  if(sql==='SET TRANSACTION READ ONLY')return {};
  if(sql.includes('panel_session_v1()'))return r({ok:true,role,globalAdmin});
  if(sql.includes('business_catalog()'))return r({ok:true,...data});
  if(sql.includes('original_visible_catalog_v1(NULL,false)'))return r({ok:true,companies:[...(!archived?[{id:C}]:[]),{id:CO2}]});
  if(sql.includes('original_visible_catalog_v1($1::uuid,$2::boolean)')){
   if(archived||args[0]!==C)throw Object.assign(Error('forbidden'),{code:'42501'});return r({ok:true,company:co});
  }
  if(sql.includes('jsonb_object_agg(c.id')){
   assert.deepEqual(JSON.parse(args[0]),[C]);return r({[C]:stats});
  }
  if(sql.includes('original_company_management_v1($1::uuid)'))return r(stats);
  if(sql.includes('original_management_record_v1')){
   assert.deepEqual(JSON.parse(args[2]),[C]);return r({ok:true,records:{[C]:{incidents:[{status:'aberto'}],requests:[{status:'concluído'}]}}});
  }
  if(sql.includes('save_business_group'))return r({ok:true,id:JSON.parse(args[0]).id||G});
  if(sql.includes('save_business_unit'))return r({ok:true,id:JSON.parse(args[0]).id||U});
  if(sql.includes('external_report_v1($1::uuid,NULL'))return r({ok:true,items:[{id:P,inspection_id:I,status:'published',filename:'relatorio-qa.pdf'},{id:K,inspection_id:K,status:'draft'}]});
  if(sql.includes('company_role($1::uuid)'))return r(companyRole);
  if(sql.includes('external_report_v1($1::uuid,$2::uuid')){assert.deepEqual(args,[C,P,'file']);return r({ok:true,id:P,base64:pdf.toString('base64'),sha256:badHash?'0'.repeat(64):createHash('sha256').update(pdf).digest('hex')});}
  throw Error('unexpected SQL '+sql);
 });
 return {calls,data,stats,run:createPanelActions({transaction})};
};
test('groups: global admin only; group rollup includes scoped linked company, unlinked unit and unknown fields',async()=>{
 const h=groupFixture(),r=await run(h,'agGroupRollup',[G]);
 assert.equal(r.ok,true);assert.deepEqual(r.units.map(x=>x.unitId),[U,U2]);assert.equal(r.counts.workers,4);assert.equal(r.counts.photoEvidence,3);assert.equal(r.counts.pendingValidations,2);assert.equal(r.counts.incidentsOpen,1);assert.equal(r.counts.requestsOpen,0);
 assert.equal(r.counts.trainingExpired,null);assert.equal(r.units[1].workers,null);assert.equal(r.units[0].openNcs,3);assert.equal(r.recentActivities[0].date,'2026-12-25T12:00:00Z');assert.equal(r.coverage.linked,1);
 assert.equal(h.calls[0].sql,'SET TRANSACTION READ ONLY');assert.ok(h.calls.every(x=>x.subject===SUB));
 await rejects(run(h,'agGroupRollup',[F]),404);
 const archived=groupFixture({archived:true}),r2=await run(archived,'agGroupRollup',[G]);assert.equal(r2.coverage.linked,0);assert.equal(r2.counts.workers,null);
 for(const profile of [{role:'cliente'},{role:'tecnico'},{role:'admin',globalAdmin:false}]){
  const no=groupFixture(profile);for(const [m,args] of [['agGroupRollup',[G]],['agUnitPortalData',[U]],['agUnitCompanyLogo',[U]],['agGetFile',['report',P]],['agUnitPublishedPdfList',[U]],['agUnitPublishedPdfFile',[U,I,P]]])await rejects(run(no,m,args),403);
  assert.ok(no.calls.every(x=>x.sql==='SET TRANSACTION READ ONLY'||x.sql.includes('panel_session_v1()')));
 }
});
test('groups: unit scope, initial logo fallback and no bare-id manual-media access',async()=>{
 const h=groupFixture();
 const r=await run(h,'agUnitPortalData',[U]);assert.equal(r.linked,true);assert.equal(r.companies[0].id,C);assert.equal(r.companies[0].agUnitId,U);
 assert.deepEqual(await run(h,'agUnitPortalData',[U2]),{ok:true,linked:false,companies:[]});
 assert.deepEqual(await run(h,'agUnitCompanyLogo',[U]),{ok:true,available:false});
 await rejects(run(h,'agUnitPortalData',[F]),404);await rejects(run(h,'agUnitPortalData',['x']),400);
 await rejects(run(groupFixture({archived:true}),'agUnitPortalData',[U]),403);
 await rejects(run(h,'agGetFile',['report',P]),404);await rejects(run(h,'agGetFile',['other',P]),400);
});
test('groups: save original group/unit forms, normalize boolean and CNPJ, reject arbitrary fields and other profiles',async()=>{
 const h=groupFixture(),g={id:'',name:'Grupo QA',notes:'Teste',showCipa:'false'};
 assert.deepEqual(await run(h,'agSaveGroup',[g]),{ok:true,id:G});assert.deepEqual(JSON.parse(h.calls.at(-1).args[0]),{...g,showCipa:false});
 const u={id:'',groupId:G,companyId:C,name:'Unidade QA',legalName:'Unidade QA',cnpj:'11.111.111/1111-11',address:'',district:'',city:'Teresina',state:'PI',manager:'',segment:'outro',showCipa:'true'};
 assert.deepEqual(await run(h,'agSaveUnit',[u]),{ok:true,id:U});assert.equal(JSON.parse(h.calls.at(-1).args[0]).cnpj,'11111111111111');
 await rejects(run(h,'agSaveUnit',[{...u,cnpj:'x11111111111111'}]),400);
 await rejects(run(h,'agSaveGroup',[{...g,extra:1}]),400);
 await rejects(run(groupFixture({role:'cliente'}),'agSaveGroup',[g]),403);
 await rejects(run(groupFixture({archived:true}),'agSaveUnit',[u]),403);
});
test('group PDFs: published external report only; exact unit and inspection, checksum, no implicit app media grant',async()=>{
 const h=groupFixture(),list=await run(h,'agUnitPublishedPdfList',[U]);
 assert.equal(list.appAvailable,false);assert.equal(list.limited,true);assert.deepEqual(list.items.map(f=>f.fileId),[P]);
 const r=await run(h,'agUnitPublishedPdfFile',[U,I,P]);assert.equal(r.base64,pdf.toString('base64'));assert.equal(r.mime,'application/pdf');
 assert.equal((await run(h,'agGetPanelPdf',[U,I])).fileId,P);
 await rejects(run(h,'agUnitPublishedPdfFile',[U,I,K]),404);
 await rejects(run(h,'agUnitPublishedPdfFile',[U,K,P]),404);
 await rejects(run(h,'agUnitPublishedPdfFile',[U2,I,P]),404);
 await rejects(run(groupFixture({badHash:true}),'agUnitPublishedPdfFile',[U,I,P]),404);
 assert.equal(h.calls.some(x=>x.sql.includes('portal_media_v1')),false);
});

// Group manual media uses a synthetic private bucket and a manifest-aware
// database double; no real customer files, credentials or database writes.
const manualPdf=Buffer.from('%PDF-1.4\nsynthetic QA document\n%%EOF\n');
const manualPhoto=Buffer.concat([Buffer.from([255,216,255,224]),Buffer.alloc(40,5),Buffer.from([255,217])]);
const manualRecord='88880000-8888-4888-8888-888888888888',manualReceipt='99990000-9999-4999-8999-999999999999';
function manualHarness({role='admin',globalAdmin=true,missing=false,corrupt=false,deniedAfterRead=false,quota=false,wrongKey=false,writeFails=false}={}){
 let manifest=null,status='draft',evidenceStatus='',readCalls=0;
 const calls=[],objects=new Map(),io=[];
 const result=x=>({rows:[{result:x}]});
 const reject=code=>Object.assign(Error('fixture refusal'),{code});
 const transaction=async(subject,fn)=>fn(async(sql,args=[])=>{
  calls.push({subject,sql,args});
  if(sql==='SET TRANSACTION READ ONLY')return {};
  if(sql.includes('panel_session_v1()'))return result({ok:true,role,globalAdmin});
  if(!sql.includes('original_group_manual_v1'))throw Error('unknown SQL');
  if(missing)throw reject('42883');
  const [mode,raw]=args,p=JSON.parse(raw);
  if(mode==='list')return result({ok:true,visits:[],actions:[]});
  if(p.unitId!==U||p.id!==manualRecord)throw reject('P0002');
  if(mode==='save_visit'||mode==='save_action'){status=mode==='save_visit'?'draft':'em_aberto';return result({ok:true,id:p.id,unitId:p.unitId,status});}
  if(mode==='reserve'){
   if(quota)throw reject('54000');
   if(manifest&&(manifest.sha256!==p.sha256||manifest.kind!==p.kind))throw reject('23505');
   if(!manifest)manifest={ok:true,id:p.id,unitId:p.unitId,groupId:G,mediaId:manualReceipt,kind:p.kind,filename:p.filename,mime:p.mime,sha256:p.sha256,size:p.size,
    objectKey:'groups/'+G+'/units/'+U+'/manual/'+manualRecord+'/'+p.kind+'/'+p.sha256+(p.kind==='report'?'.pdf':'.jpg'),verified:false};
   return result({...manifest,...(wrongKey?{objectKey:'groups/'+G2+'/units/'+U+'/manual/'+manualRecord+'/report/'+p.sha256+'.pdf'}:{})});
  }
  if(!manifest)throw reject('P0002');
  if(mode==='verify'){
   if(p.mediaId!==manualReceipt||p.sha256!==manifest.sha256)throw reject('23505');
   manifest.verified=true;
   if(manifest.kind==='evidence'){status='aguardando_verificacao';evidenceStatus='pending';}
   return result({...manifest});
  }
  if(mode==='metadata'||mode==='publish_metadata'){
   if(!manifest.verified||mode==='metadata'&&p.kind!==manifest.kind||mode==='metadata'&&manifest.kind==='report'&&status!=='published')throw reject('P0002');
   if(deniedAfterRead&&mode==='metadata'&&++readCalls>1)throw reject('42501');
   return result({...manifest});
  }
  if(mode==='publish'){
   if(p.mediaId!==manifest.mediaId||!manifest.verified||p.sha256!==manifest.sha256||manifest.kind!=='report')throw reject('23505');
   status='published';return result({ok:true,id:p.id,unitId:p.unitId,status});
  }
  if(mode==='review'){
   if(p.mediaId!==manifest.mediaId||p.sha256!==manifest.sha256||!manifest.verified)throw reject('23505');
   evidenceStatus=p.verdict;return result({ok:true,id:p.id,unitId:p.unitId,evidenceStatus});
  }
  throw Error('unexpected mode '+mode);
 });
 const binding={
  async put(key,bytes,opts){io.push(['put',key]);assert.equal(opts.onlyIf.get('if-none-match'),'*');assert.equal(opts.httpMetadata.cacheControl,'private, no-store');if(writeFails)throw Error('store offline');if(objects.has(key))return null;objects.set(key,{bytes:Buffer.from(bytes),mime:opts.httpMetadata.contentType});return {key,size:bytes.length};},
  async get(key){io.push(['get',key]);const o=objects.get(key);if(!o)return null;const bytes=Buffer.from(o.bytes);if(corrupt)bytes[9]^=1;return {key,size:bytes.length,httpMetadata:{contentType:o.mime},arrayBuffer:async()=>Uint8Array.from(bytes).buffer};}
 };
 return {run:createPanelActions({transaction,groupManualBinding:binding}),transaction,binding,calls,io,objects,get manifest(){return manifest;},get status(){return status;},get evidenceStatus(){return evidenceStatus;}};
}
const manualVisit={id:manualRecord,unitId:U,date:'2026-12-28',type:'Vistoria QA',technician:'Técnico fictício',summary:'Teste sintético',publish:'yes'};
const manualAction={id:manualRecord,unitId:U,title:'Correção QA',description:'Descrição',recommendation:'Corrigir',normative:'NR',priority:'media',responsible:'QA',due:'2027-01-01'};
const manualUpload=(kind='report')=>({kind,entityId:manualRecord,unitId:U,fileName:kind==='report'?'vistoria-qa.pdf':'evidencia.jpg',mimeType:kind==='report'?'application/pdf':'image/jpeg',base64:(kind==='report'?manualPdf:manualPhoto).toString('base64'),reviewedForPrivacy:kind==='evidence'});
test('manual visit: draft -> reserve -> immutable R2 -> readback -> receipt -> publish -> scoped download',async()=>{
 const h=manualHarness();
 const saved=await run(h,'agSaveVisit',[manualVisit]);assert.equal(saved.status,'draft');
 assert.deepEqual(JSON.parse(h.calls.at(-1).args[1]),Object.fromEntries(Object.entries(manualVisit).filter(([k])=>k!=='publish')));
 await rejects(run(h,'agPublishVisit',[U,manualRecord,manualReceipt,true]),404);
 await rejects(run(h,'agGetFile',['report',U,manualRecord]),404);
 const up=await run(h,'agUploadFile',[manualUpload()]);
 assert.equal(up.verified,true);assert.equal(up.mediaId,manualReceipt);
 assert.deepEqual(h.io.map(x=>x[0]),['put','get']);assert.equal(h.manifest.verified,true);assert.equal(h.status,'draft');
 assert.equal(h.calls.filter(x=>x.sql.includes('original_group_manual_v1')).at(-2).args[0],'reserve');
 assert.equal(h.calls.at(-1).args[0],'verify');
 await rejects(run(h,'agGetFile',['report',U,manualRecord]),404);
 await rejects(run(h,'agPublishVisit',[U,manualRecord,F,true]),409);
 const published=await run(h,'agPublishVisit',[U,manualRecord,up.mediaId,true]);assert.equal(published.status,'published');
 const file=await run(h,'agGetFile',['report',U,manualRecord]);assert.equal(file.base64,manualPdf.toString('base64'));assert.equal(file.mimeType,'application/pdf');
 const last=h.calls.filter(x=>x.sql.includes('original_group_manual_v1')).slice(-2);assert.deepEqual(last.map(x=>x.args[0]),['metadata','metadata']);
 const reads=h.io.length;
 await rejects(run(h,'agGetFile',['report',U3,manualRecord]),404);
 await rejects(run(h,'agGetFile',['report',U,F]),404);
 await rejects(run(h,'agGetFile',['evidence',U,manualRecord]),404);
 assert.equal(h.io.length,reads);
 await run(h,'agUploadFile',[manualUpload()]);assert.equal(h.io.filter(x=>x[0]==='put').length,1);
 assert.ok(h.calls.every(x=>x.subject===SUB));
 assert.ok(h.calls.every(x=>!JSON.stringify(x.args).includes(manualUpload().base64)));
});
test('manual upload rejects invalid formats, missing privacy review, unauthenticated profiles, quota and scope before R2',async()=>{
 for(const opts of [{role:'cliente'},{role:'tecnico'},{globalAdmin:false},{quota:true},{missing:true},{wrongKey:true}]){
  const h=manualHarness(opts);await rejects(run(h,'agUploadFile',[manualUpload()]),opts.quota?409:opts.missing||opts.wrongKey?503:403);assert.equal(h.io.length,0);
 }
 const h=manualHarness();
 for(const bad of [{...manualUpload(),base64:Buffer.from('%PDF-fake').toString('base64')},{...manualUpload(),fileName:'../x.pdf'},{...manualUpload(),mimeType:'text/html'},{...manualUpload('evidence'),reviewedForPrivacy:false},{...manualUpload(),base64:'==notbase64'},{...manualUpload(),objectKey:'groups/other'}])
  await rejects(run(h,'agUploadFile',[bad]),400);
 assert.equal(h.calls.length,0);assert.equal(h.io.length,0);
 await rejects(run(h,'agUploadFile',[{...manualUpload(),unitId:U3}]),404);assert.equal(h.io.length,0);
});
test('manual R2 upload failure and corrupt readback do not verify or publish; revocation before return prevents download',async()=>{
 for(const opts of [{writeFails:true},{corrupt:true}]){
  const h=manualHarness(opts);
  await rejects(run(h,'agUploadFile',[manualUpload()]),503);
  assert.equal(h.manifest.verified,false);
  assert.ok(!h.calls.some(x=>x.args?.[0]==='verify'));
  await rejects(run(h,'agPublishVisit',[U,manualRecord,manualReceipt,true]),404);
 }
 const h=manualHarness({deniedAfterRead:true});await run(h,'agUploadFile',[manualUpload()]);await run(h,'agPublishVisit',[U,manualRecord,manualReceipt,true]);
 await rejects(run(h,'agGetFile',['report',U,manualRecord]),403);
});
test('manual action evidence requires explicit privacy, verified JPEG and current revision before review',async()=>{
 const h=manualHarness();assert.equal((await run(h,'agSaveAction',[manualAction])).status,'em_aberto');
 const up=await run(h,'agUploadFile',[manualUpload('evidence')]);assert.equal(up.kind,'evidence');assert.equal(h.evidenceStatus,'pending');
 assert.equal((await run(h,'agGetFile',['evidence',U,manualRecord])).base64,manualPhoto.toString('base64'));
 await rejects(run(h,'agVerifyEvidence',[U,manualRecord,F,'approved']),409);
 const reviewed=await run(h,'agVerifyEvidence',[U,manualRecord,up.mediaId,'approved']);assert.equal(reviewed.evidenceStatus,'approved');
 await rejects(run(h,'agVerifyEvidence',[U,manualRecord,up.mediaId,'anything']),400);
});
test('manual catalog stays disabled before migration or without private binding',async()=>{
 const {readGroupManualCatalog}=await import('./original-group-manual.mjs');
 const h=manualHarness();assert.deepEqual(await readGroupManualCatalog({transaction:h.transaction,subject:SUB,binding:null}),{manualAvailable:false,visits:[],actions:[]});assert.equal(h.calls.length,0);
 assert.deepEqual(await readGroupManualCatalog({transaction:h.transaction,subject:SUB,binding:h.binding}),{manualAvailable:true,visits:[],actions:[]});
 const missing=manualHarness({missing:true});assert.equal((await readGroupManualCatalog({transaction:missing.transaction,subject:SUB,binding:missing.binding})).manualAvailable,false);
 const no=manualHarness({role:'cliente'});await assert.rejects(readGroupManualCatalog({transaction:no.transaction,subject:SUB,binding:no.binding}),e=>e.code==='42501');
});

function adminPublishedFixture({role='admin',globalAdmin=true,migration=true,bindingReady=true,corrupt=false,badMime=false,badKey=false,wrongManifest=false,withdraw=false,relink=false,archived=false,duplicate=false}={}){
 const queries=[],reads=[];
 let visible=!archived,shared=true,coId=C;
 const asset=(kind)=>{const raw=kind==='pdf'?pdf:jpeg,h=createHash('sha256').update(raw).digest('hex');return {inspectionId:I,fileId:A,kind,mime:kind==='pdf'?'application/pdf':'image/jpeg',size:raw.length,sha256:h,objectKey:'companies/'+(wrongManifest?CO2:C)+'/inspections/qa-legacy/'+kind+'/'+A+'/'+h,title:'Inspeção QA',date:'2026-12-28T10:00:00Z'};};
 const transaction=async(subject,cb)=>cb(async(sql,args=[])=>{
  queries.push({subject,sql,args});const r=result=>({rows:[{result}]});
  if(sql==='SET TRANSACTION READ ONLY')return {};
  if(sql.includes('panel_session_v1()'))return r({ok:true,role,globalAdmin});
  if(sql.includes('business_catalog()'))return r({ok:true,groups:[{id:G}],units:[{id:U,groupId:G,companyId:coId}]});
  if(sql.includes('original_visible_catalog_v1($1::uuid,$2::boolean)')){
   if(!visible||![C,CO2].includes(args[0]))throw Object.assign(Error('forbidden'),{code:'42501'});
   return r({ok:true,company:{id:args[0],inspections:[{id:I,status:'published'}]}});
  }
  if(sql.includes('external_report_v1($1::uuid,NULL'))return r({ok:true,items:[{id:duplicate?A:P,inspection_id:I,status:'published',filename:'externo.pdf'}]});
  if(sql.includes('external_report_v1($1::uuid,$2::uuid'))return r({ok:true,id:args[1],base64:pdf.toString('base64'),sha256:createHash('sha256').update(pdf).digest('hex')});
  if(sql.includes('to_regprocedure('))return r(migration);
  if(sql.includes('original_admin_published_media_v1($1')){
   const [company,i,mode,kind,u]=args;
   assert.equal(subject,SUB);assert.equal(role,'admin');assert.equal(globalAdmin,true);
   const items=company===C&&shared&&(mode==='list'||i===I&&u===A)?[asset(kind)]:[];
   return r({ok:true,companyId:company,items,limited:false});
  }
  throw Error('unexpected '+sql);
 });
 const binding={async get(key){
  reads.push(key);const kind=key.includes('/photo/')?'photo':'pdf',a=asset(kind),raw=kind==='pdf'?pdf:jpeg;
  assert.equal(key,a.objectKey);
  if(withdraw)shared=false;if(relink)coId=CO2;
  return {key:badKey?key+'wrong':key,size:raw.length,httpMetadata:{contentType:badMime?'text/html':a.mime},arrayBuffer:async()=>Uint8Array.from(corrupt?Buffer.alloc(raw.length,0):raw).buffer};
 }};
 return {queries,reads,run:createPanelActions({transaction,groupManualBinding:bindingReady?binding:null})};
}
test('ADM published PDFs: individual and linked group, exact shared app id, external preserved, no storage manifest in response',async()=>{
 const h=adminPublishedFixture();
 for(const [list,read,id,legacy] of [['clientPortalAdminPublishedPdfList','clientPortalAdminPublishedPdfFile',C,'clientPortalAdminReportPdf'],['agUnitPublishedPdfList','agUnitPublishedPdfFile',U,'agGetPanelPdf']]){
  const r=await run(h,list,[id]);
  assert.equal(r.appAvailable,true);assert.deepEqual(r.items.map(x=>x.fileId),[A,P]);
  assert.ok(!JSON.stringify(r).includes('objectKey')&&!JSON.stringify(r).includes('sha256'));
  const a=await run(h,read,[id,I,A]);assert.equal(a.base64,pdf.toString('base64'));assert.equal(a.mime,'application/pdf');assert.equal(a.fileId,A);
  assert.equal((await run(h,legacy,[id,I])).fileId,A);
  assert.equal((await run(h,read,[id,I,P])).fileId,P);
  await rejects(run(h,read,[id,K,A]),404);await rejects(run(h,read,[id,I,F]),404);
 }
 assert.ok(h.queries.every(x=>x.subject===SUB));
 assert.ok(h.queries.every(x=>!x.sql.includes('original_client_pdfs_v1')&&!x.sql.includes('r2_shadow_receipt_v1')));
});
test('ADM photos: list and download only published linked photos; no key/hash exposed',async()=>{
 const h=adminPublishedFixture();
 for(const [l,f,id] of [['clientPortalAdminPhotoEvidenceList','clientPortalAdminPhotoEvidenceFile',C],['agPhotoEvidenceList','agPhotoEvidenceFile',U]]){
  const r=await run(h,l,[id]);assert.deepEqual(r.items,[{id:I+':'+A,recordId:I,category:'Inspeção',title:'Inspeção QA',sector:'',date:'2026-12-28T10:00:00Z'}]);
  assert.equal((await run(h,f,[id,I+':'+A])).base64,jpeg.toString('base64'));
  await rejects(run(h,f,[id,I+':'+P]),404);
  await rejects(run(h,f,[id,I+':'+A+':x']),400);
 }
});
test('ADM media: rejects clients, technicians, non-global ADM, unknown and archived scopes before storage',async()=>{
 for(const profile of [{role:'cliente'},{role:'tecnico'},{role:'admin',globalAdmin:false},{archived:true}]){
  const h=adminPublishedFixture(profile);
  for(const [m,args] of [['clientPortalAdminPublishedPdfList',[C]],['agUnitPublishedPdfFile',[U,I,A]],['agPhotoEvidenceList',[U]],['clientPortalAdminPhotoEvidenceFile',[C,I+':'+A]]])await rejects(run(h,m,args),403);
  assert.equal(h.reads.length,0);
 }
 const h=adminPublishedFixture();await rejects(run(h,'agPhotoEvidenceList',[U2]),404);
 await rejects(run(h,'clientPortalAdminPhotoEvidenceFile',[CO2,I+':'+A]),404);
 assert.equal(h.reads.length,0);
});
test('ADM media remains closed before migration or private binding, and external PDF still works',async()=>{
 for(const state of [{migration:false},{bindingReady:false}]){
  const h=adminPublishedFixture(state),r=await run(h,'agUnitPublishedPdfList',[U]);
  assert.equal(r.appAvailable,false);assert.deepEqual(r.items.map(x=>x.fileId),[P]);
  assert.equal((await run(h,'agGetPanelPdf',[U,I])).fileId,P);
  await rejects(run(h,'agUnitPublishedPdfFile',[U,I,A]),404);
  await rejects(run(h,'agPhotoEvidenceList',[U]),503);
  assert.equal(h.reads.length,0);
 }
});
test('ADM media: corruption, substituted object key/MIME, cross-company manifest and conflicting ids fail closed',async()=>{
 for(const state of [{corrupt:true},{badKey:true},{badMime:true},{wrongManifest:true}]){
  const h=adminPublishedFixture(state);
  await rejects(run(h,'agUnitPublishedPdfFile',[U,I,A]),503);
  await rejects(run(h,'agPhotoEvidenceFile',[U,I+':'+A]),503);
  if(state.wrongManifest)assert.equal(h.reads.length,0);
 }
 const h=adminPublishedFixture({duplicate:true});
 assert.deepEqual((await run(h,'agUnitPublishedPdfList',[U])).items,[]);
 await rejects(run(h,'agUnitPublishedPdfFile',[U,I,A]),404);assert.equal(h.reads.length,0);
});
test('ADM media: unshare or unit relink during R2 read prevents bytes leaving server',async()=>{
 for(const state of [{withdraw:true},{relink:true}]){
  const h=adminPublishedFixture(state);await rejects(run(h,'agUnitPublishedPdfFile',[U,I,A]),404);assert.equal(h.reads.length,1);
  const photo=adminPublishedFixture(state);await rejects(run(photo,'agPhotoEvidenceFile',[U,I+':'+A]),404);assert.equal(photo.reads.length,1);
 }
});
