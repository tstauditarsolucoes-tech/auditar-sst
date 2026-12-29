// QA: write and file actions of the original client panel that deployment 52 did
// not serve. Each action reuses the tested central routers or fixed SQL; the
// database remains the authority for permissions.
import {createHash,randomBytes,randomUUID} from 'node:crypto';
import {createTreatmentRouter} from '../central_neon/treatment-router.mjs';
import {createCorrectionEvidenceRouter} from '../central_neon/correction-evidence-router.mjs';
import {createNotificationsRouter} from '../central_neon/notifications-router.mjs';
import {createPortalMediaRouter} from '../central_neon/portal-media-router.mjs';
import {createGroupActions,groupActionMethods} from './original-panel-groups.mjs';
import {createGroupManualActions,manualGroupMethods,GROUP_MANUAL_BODY_LIMIT} from './original-group-manual.mjs';
import {patchGroupManualUi} from './original-group-manual-ui.mjs';
import {patchDirectorUi} from './original-director-ui.mjs';

const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const BASE='https://panel.internal';
const MAX_PHOTO_INSPECTIONS=60,MAX_REVIEW_COMPANIES=200;
export const panelActionMethods=Object.freeze([...new Set([...groupActionMethods,...manualGroupMethods]),'clientPortalTreatmentPost','clientTreatmentEmailPrefsSet','clientPortalReportPdf','clientPortalPublishedPdfFile','clientPortalPhotoEvidenceList','clientPortalPhotoEvidenceFile','clientPortalMyEvidence','clientPortalSubmitEvidence','clientPortalReviewEvidence','clientPortalAdminArchivePanel','clientPortalAdminRestorePanel','clientPortalCompanyLogo','clientPortalAdminPanelConfig','clientPortalAdminSavePanelConfig','clientPortalAdminCopyPanelConfig','clientPortalAdminUsers','clientPortalAdminSaveClient',
 'clientPortalAdminCancelClientInvite','clientPortalAdminDeleteManagementRecord','clientPortalAdminSaveManagementRecord','clientPortalSubmitRequest','clientPortalTreatmentInbox']);
export const isPanelAction=method=>panelActionMethods.includes(method);
// Explicit larger limits only for bounded upload and manual record forms.
export const panelActionMaxBytes=method=>method==='agUploadFile'?GROUP_MANUAL_BODY_LIMIT:['agSaveVisit','agSaveAction'].includes(method)?12000:method==='clientPortalSubmitEvidence'?1000000:4096;

export class PanelActionError extends Error{constructor(status,message){super(message);this.status=status;}}
const fail=(status,message)=>new PanelActionError(status,message);
const routerMessages={forbidden:'Acesso não autorizado.',not_found:'Registro indisponível ou não publicado.',invalid_event:'Mensagem inválida.',invalid_request:'Solicitação inválida.',invalid_scope:'Solicitação inválida.',invalid_preferences:'Preferências inválidas.',invalid_role_preferences:'Esta opção não está disponível para o seu perfil.',verified_email_required:'Cadastre e confirme seu e-mail para receber avisos.',invalid_evidence:'Envio inválido. Confira a descrição e a fotografia.',invalid_description:'Descreva a correção realizada.',evidence_conflict_or_limit:'Este envio já foi registrado ou atingiu o limite.',operation_conflict:'Esta operação já foi registrada.',invalid_review:'Validação inválida.',share_limit:'Limite de arquivos atingido.'};
const sqlFailure=e=>e instanceof PanelActionError?e:e?.code==='42501'?fail(403,'Acesso não autorizado.'):e?.code==='P0002'?fail(404,'Registro indisponível ou não publicado.'):['22023','22P02'].includes(e?.code)?fail(400,'Parâmetros inválidos.'):['54000','23514','23505'].includes(e?.code)?fail(409,'Limite atingido ou operação já registrada.'):fail(503,'Central indisponível.');
const text=(v,max)=>typeof v==='string'&&v.length<=max?v:null;
// Client access by e-mail invitation (20261228). The panel never sets a password:
// the client confirms the e-mail and creates it in Primeiro acesso.
const CLIENT_PERMISSION_KEYS=['indicadores','naoConformidades','acoesCorretivas','relatorios','enviarEvidencia','tratativas'];
const CLIENT_FORM_KEYS='active,clientPermissions,companyId,email,id,name';
const emailRe=/^[^\s@]+@[^\s@]+\.[^\s@]+$/;
const inviteMessages={
 'registration unavailable':[409,'Este e-mail já tem acesso cadastrado.'],
 'invitation conflict':[409,'Este e-mail já tem um convite pendente da Minha CIPA ou da diretoria. Cancele o outro convite ou use outro e-mail.'],
 'invitation unavailable':[409,'Este convite não está mais disponível. Atualize a lista.'],
 'company change unavailable':[400,'Para trocar a empresa, crie um novo acesso com outro e-mail.'],
 'company unavailable':[403,'Empresa indisponível para novos acessos.'],
 'company scope unavailable':[403,'Empresa fora do seu acesso administrativo.'],
 'client access unavailable':[403,'Este acesso não pode ser editado aqui.']
};

export function createPanelActions({transaction,createMedia=null,groupManualBinding=null,firstAccessUrl='https://auditar-sst-qa.fly.dev/primeiro-acesso'}){
 if(typeof transaction!=='function'||(createMedia!==null&&typeof createMedia!=='function'))throw TypeError('panel actions configuration required');
 return async({method,args,subject})=>{
  if(!isPanelAction(method)||!Array.isArray(args)||typeof subject!=='string'||!subject)throw fail(400,'Solicitação inválida.');
  // The central routers accept only JWT-shaped bearers: use a one-use internal one.
  const internal='fp.'+randomBytes(24).toString('base64url')+'.panel';
  const options={verify:async t=>{if(t!==internal)throw Error('invalid internal token');return subject;},transaction};
  const send=async(createRouter,path,{verb='GET',body}={})=>{
   const headers={Authorization:'Bearer '+internal};if(body!==undefined)headers['Content-Type']='application/json';
   const res=await createRouter(options)(new Request(BASE+path,{method:verb,headers,...(body!==undefined?{body:JSON.stringify(body)}:{})}));
   if(!res)throw fail(404,'Função indisponível.');
   if(res.ok)return res;
   const e=await res.json().catch(()=>({}));
   throw fail(res.status,routerMessages[e?.error]??(res.status===401?'Sessão inválida.':'Central indisponível.'));
  };
  const sql=async(statement,params)=>{try{return await transaction(subject,async q=>(await q(statement,params)).rows[0]?.result);}catch(e){throw sqlFailure(e);}};
  const company=async c=>{const r=await sql('SELECT auditar_sst.original_visible_catalog_v1($1::uuid,true) AS result',[c]);if(r?.ok!==true||!r.company||typeof r.company!=='object')throw fail(503,'Central indisponível.');return r.company;};
  // App PDFs and inspection photos have a verified R2 receipt. Never use
  // the original bytea download as a fallback if the object or share is lost.
  // The incoming opaque session has already been resolved by fullPanelApi.
  const verifiedMedia=async (path,kind)=>{
   if(!createMedia)throw fail(503,'Arquivo indisponível.');
   const media=createMedia(options);
   const request=new Request(BASE+path,{headers:{Authorization:'Bearer '+internal}});
   const res=await media(request);
   if(!res?.ok)throw fail(res?.status===403?403:res?.status===404?404:503,res?.status===403?'Acesso não autorizado.':'Arquivo indisponível.');
   const mime=res.headers.get('content-type'),length=res.headers.get('content-length'),hash=res.headers.get('x-content-sha256');
   const types=kind==='pdf'?['application/pdf']:['image/jpeg','image/png','image/webp'];
   if(!types.includes(mime)||!/^\d+$/.test(length??'')||Number(length)<1||Number(length)>3145728||!/^[0-9a-f]{64}$/.test(hash??''))throw fail(503,'Arquivo indisponível.');
   const bytes=Buffer.from(await res.arrayBuffer());
   const magic=mime==='application/pdf'?bytes.subarray(0,5).toString()==='%PDF-':mime==='image/jpeg'?bytes.length>=4&&bytes[0]===255&&bytes[1]===216&&bytes[2]===255:mime==='image/png'?bytes.subarray(0,8).equals(Buffer.from([137,80,78,71,13,10,26,10])):bytes.length>=12&&bytes.toString('ascii',0,4)==='RIFF'&&bytes.toString('ascii',8,12)==='WEBP';
   if(!magic||bytes.length!==Number(length)||createHash('sha256').update(bytes).digest('hex')!==hash)throw fail(503,'Arquivo indisponível.');
   return {mime,base64:bytes.toString('base64')};
  };
  const pdfFile=async (companyId,inspectionId,file)=>{
   if(file.source==='app'){
    const r=await verifiedMedia(`/api/v1/companies/${companyId}/published-inspections/${inspectionId}/media/pdf/${file.fileId}`,'pdf');
    return {ok:true,inspectionId,fileId:file.fileId,filename:'relatorio-'+file.fileId+'.pdf',...r};
   }
   // Uploaded external reports predate the app R2 protocol. Preserve their
   // existing, independently authorized SQL read until their own migration.
   if(file.source!=='external')throw fail(503,'Arquivo indisponível.');
   const r=await sql('SELECT auditar_sst.original_client_pdfs_v1($1::uuid,$2::uuid,$3::uuid) AS result',[companyId,inspectionId,file.fileId]);
   if(r?.ok!==true||typeof r.base64!=='string'||!r.base64)throw fail(503,'Arquivo indisponível.');
   return {ok:true,inspectionId,fileId:file.fileId,filename:typeof r.filename==='string'?r.filename:'Relatorio_Auditar.pdf',mime:'application/pdf',base64:r.base64};
  };
  const need=(ok)=>{if(!ok)throw fail(400,'Solicitação inválida.');};
  const mgmt=async(mode,companyId,payload)=>{
   try{return await transaction(subject,async q=>(await q('SELECT auditar_sst.original_management_record_v1($1,$2::uuid,$3::jsonb) AS result',[mode,companyId,JSON.stringify(payload)])).rows[0]?.result);}
   catch(e){if(e?.code==='22023')throw fail(400,'Confira os campos do registro.');if(e?.code==='23514'&&mode==='request')throw fail(429,'Limite diário de solicitações atingido.');if(e?.code==='23505'&&mode==='archive')throw fail(409,'O registro foi alterado. Atualize a lista antes de excluir.');throw sqlFailure(e);}
  };
  const invite=async(mode,id,payload)=>{
   try{return await transaction(subject,async q=>(await q('SELECT auditar_sst.original_client_invite_v1($1,$2::uuid,$3::jsonb) AS result',[mode,id,payload===null?null:JSON.stringify(payload)])).rows[0]?.result);}
   catch(e){const m=['23505','22023','42501'].includes(e?.code)?inviteMessages[e?.message]:null;if(m)throw fail(m[0],m[1]);throw e?.code==='42883'?e:sqlFailure(e);}
  };
  if(manualGroupMethods.includes(method)&&(method!=='agGetFile'||groupManualBinding!==null||args.length===3))return createGroupManualActions({transaction,binding:groupManualBinding,fail,mapError:sqlFailure})({method,args,subject});
  if(groupActionMethods.includes(method))return createGroupActions({transaction,fail,mapError:sqlFailure,binding:groupManualBinding})({method,args,subject});
  const [a,b,c3,d]=args;
  switch(method){
   case 'clientPortalAdminUsers':{
    need(args.length===0);
    const users=await sql('SELECT auditar_sst.legacy_client_users() AS result',[]);
    if(!Array.isArray(users))throw fail(503,'Central indisponível.');
    let pending=[];
    // Without the invitation migration the list shows only existing accesses.
    try{const r=await invite('list',null,null);if(r?.ok!==true||!Array.isArray(r.invites))throw fail(503,'Central indisponível.');pending=r.invites;}
    catch(e){if(e?.code!=='42883')throw e instanceof PanelActionError?e:sqlFailure(e);}
    return {ok:true,users:[...users,...pending.map(x=>({id:'convite:'+x.id,name:x.name,email:x.email,username:x.email,active:x.active,role:'cliente',
     clientPermissions:x.permissions,companyIds:[x.companyId],pending:true,expired:x.expired===true}))]};
   }
   case 'clientPortalAdminSaveClient':{
    const p=a&&typeof a==='object'&&!Array.isArray(a)?a:{},cp=p.clientPermissions;
    need(args.length===1&&Object.keys(p).sort().join()===CLIENT_FORM_KEYS&&typeof p.id==='string'&&typeof p.name==='string'&&typeof p.email==='string'
     &&typeof p.active==='boolean'&&uuid.test(p.companyId??'')&&cp&&typeof cp==='object'&&!Array.isArray(cp)
     &&Object.keys(cp).length===CLIENT_PERMISSION_KEYS.length&&CLIENT_PERMISSION_KEYS.every(k=>typeof cp[k]==='boolean'));
    const name=p.name.trim(),email=p.email.trim().toLowerCase(),permissions=Object.fromEntries(CLIENT_PERMISSION_KEYS.map(k=>[k,cp[k]]));
    need(name.length>=3&&name.length<=200&&!/[\x00-\x1f\x7f]/.test(name));
    if(p.id===''||p.id.startsWith('convite:')){
     const id=p.id===''?null:p.id.slice(8);
     need((id===null||uuid.test(id))&&email.length<=254&&emailRe.test(email));
     const r=await invite('save',id,{name,email,companyId:p.companyId,active:p.active,permissions});
     if(r?.ok!==true||!uuid.test(r.id??''))throw fail(503,'Central indisponível.');
     return {ok:true,id:'convite:'+r.id,message:'Convite salvo para '+r.email+'. Peça ao cliente para abrir '+firstAccessUrl+' com este e-mail: ele recebe um código e cria a própria senha.'};
    }
    need(uuid.test(p.id));
    const r=await invite('edit_user',p.id,{name,companyId:p.companyId,active:p.active,permissions});
    if(r?.ok!==true)throw fail(503,'Central indisponível.');
    return {ok:true,id:p.id,message:'Acesso atualizado.'};
   }
   case 'clientPortalAdminCancelClientInvite':{
    need(args.length===1&&typeof a==='string'&&a.startsWith('convite:')&&uuid.test(a.slice(8)));
    const id=a.slice(8),r=await invite('cancel',id,null);
    if(r?.ok!==true||r.id!==id||r.status!=='cancelled')throw fail(503,'Central indisponível.');
    return {ok:true,id:a,message:'Convite cancelado.'};
   }
   case 'clientPortalAdminDeleteManagementRecord':{
    const p=a&&typeof a==='object'&&!Array.isArray(a)?a:{};
    need(args.length===1&&Object.keys(p).sort().join()==='companyId,id,type,updatedAt'&&Object.values(p).every(v=>typeof v==='string')
     &&uuid.test(p.companyId)&&uuid.test(p.id)&&['agenda','document','incident','request'].includes(p.type)
     &&/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d{1,6})?(Z|[+-]\d{2}:\d{2})$/.test(p.updatedAt));
    const {companyId,...record}=p,r=await mgmt('archive',companyId,record);
    if(r?.ok!==true||r.id!==p.id||r.archived!==true||typeof r.changed!=='boolean')throw fail(503,'Central indisponível.');
    return {ok:true,id:r.id,message:'Registro excluído da lista. Histórico preservado.'};
   }
   // Management records (agenda, documents, incidents, requests) and the treatment inbox (20261228).
   case 'clientPortalAdminSaveManagementRecord':{
    const p=a&&typeof a==='object'&&!Array.isArray(a)?a:{},keys=['companyId','description','dueDate','id','priority','status','title','type'];
    need(args.length===1&&Object.keys(p).sort().join()===keys.join()&&keys.every(k=>typeof p[k]==='string')&&uuid.test(p.companyId)&&p.title.length<=200&&p.description.length<=4000&&p.status.length<=60);
    const {companyId,...record}=p;
    const r=await mgmt('save',companyId,record);
    if(r?.ok!==true||!uuid.test(r.id??''))throw fail(503,'Central indisponível.');
    return {ok:true,id:r.id,message:'Registro salvo.'};
   }
   case 'clientPortalSubmitRequest':{
    need(args.length===4&&uuid.test(a??'')&&typeof b==='string'&&b.length<=200&&typeof c3==='string'&&c3.length<=4000&&['normal','alta'].includes(d));
    const r=await mgmt('request',a,{title:b,description:c3,priority:d});
    if(r?.ok!==true)throw fail(503,'Central indisponível.');
    return {ok:true,message:'Solicitação enviada à Auditar.'};
   }
   case 'clientPortalTreatmentInbox':{
    need(args.length===1&&uuid.test(a??''));
    const r=await sql('SELECT auditar_sst.treatment_inbox_v1($1::uuid) AS result',[a]);
    if(r?.ok!==true||!Array.isArray(r.threads))throw fail(503,'Central indisponível.');
    return r;
   }
   case 'clientPortalCompanyLogo':
    need(args.length===1&&uuid.test(a??''));
    // No logo storage yet: the page keeps the company initials.
    return {ok:true,available:false};
   case 'clientPortalAdminPanelConfig':{
    need(args.length===2&&['company','group'].includes(a)&&uuid.test(b??''));
    if(a!=='company')throw fail(404,'A personalização por grupo ainda não está disponível.');
    const r=await sql('SELECT auditar_sst.original_panel_config_v1($1,$2::uuid,NULL,NULL) AS result',['read',b]);
    if(r?.ok!==true)throw fail(503,'Central indisponível.');
    return {ok:true,scopeType:'company',scopeId:b,resolved:r.config&&typeof r.config==='object'?r.config:null};
   }
   case 'clientPortalAdminSavePanelConfig':{
    need(args.length===1&&a&&typeof a==='object'&&!Array.isArray(a)&&['company','group'].includes(a.scopeType)&&uuid.test(a.scopeId??''));
    if(a.scopeType!=='company')throw fail(404,'A personalização por grupo ainda não está disponível.');
    const config={preset:typeof a.preset==='string'?a.preset:'PERSONALIZADO',audience:a.audience,modules:a.modules,home:a.home,highlights:a.highlights,order:a.order};
    const r=await sql('SELECT auditar_sst.original_panel_config_v1($1,$2::uuid,$3::jsonb,NULL) AS result',['save',a.scopeId,JSON.stringify(config)]);
    if(r?.ok!==true)throw fail(503,'Central indisponível.');
    return {ok:true,message:'Personalização do painel salva.'};
   }
   case 'clientPortalAdminCopyPanelConfig':{
    need(args.length===2&&uuid.test(a??'')&&uuid.test(b??'')&&a!==b);
    const r=await sql('SELECT auditar_sst.original_panel_config_v1($1,$2::uuid,NULL,$3::uuid) AS result',['copy',a,b]);
    if(r?.ok!==true)throw fail(503,'Central indisponível.');
    return {ok:true,message:'Configuração copiada.'};
   }
   case 'clientPortalTreatmentPost':{
    need(args.length===3&&uuid.test(a??'')&&(b==='GERAL'||uuid.test(b??''))&&c3&&typeof c3==='object'&&!Array.isArray(c3));
    const r=await (await send(createTreatmentRouter,`/api/v1/companies/${a}/treatments/${b}/events`,{verb:'POST',body:c3})).json();
    return {...(r.data&&typeof r.data==='object'?r.data:{}),ok:true};
   }
   case 'clientTreatmentEmailPrefsSet':{
    need(args.length===2&&uuid.test(a??'')&&b&&typeof b==='object'&&!Array.isArray(b));
    const r=await (await send(createNotificationsRouter,`/api/v1/companies/${a}/notifications/preferences`,{verb:'POST',body:b})).json();
    return {...(r.data&&typeof r.data==='object'?r.data:{}),ok:true};
   }
   case 'clientPortalReportPdf':
   case 'clientPortalPublishedPdfFile':{
    const explicit=method==='clientPortalPublishedPdfFile';
    need(args.length===(explicit?3:2)&&uuid.test(a??'')&&uuid.test(b??'')&&(!explicit||uuid.test(c3??'')));
    const list=await sql('SELECT auditar_sst.original_client_pdfs_v1($1::uuid,NULL,NULL) AS result',[a]);
    if(list?.ok!==true||!Array.isArray(list.items))throw fail(503,'Central indisponível.');
    const files=list.items.filter(x=>x?.inspectionId===b&&uuid.test(x.fileId??''));
    const file=explicit?files.find(x=>x.fileId===c3):files.find(x=>x.source==='app')??files[0];
    if(!file)throw fail(404,'PDF ainda não publicado para este relatório.');
    if(files.filter(x=>x.fileId===file.fileId).length!==1)throw fail(503,'Arquivo indisponível.');
    const r=await pdfFile(a,b,file);
    if(explicit)return r;
    return {ok:true,mimeType:'application/pdf',mime:'application/pdf',base64:r.base64,fileName:r.filename};
   }
   case 'clientPortalPhotoEvidenceList':{
    need(args.length===1&&uuid.test(a??''));
    const co=await company(a);
    if(co.permissions?.relatorios!==true||!Array.isArray(co.inspections))throw fail(403,'Relatórios não autorizados.');
    const items=[];
    for(const i of co.inspections.slice(0,MAX_PHOTO_INSPECTIONS)){
     if(!uuid.test(i?.id??''))continue;
     const r=await (await send(createPortalMediaRouter,`/api/v1/companies/${a}/published-inspections/${i.id}/media`)).json();
     for(const f of Array.isArray(r.items)?r.items:[])if(f?.kind==='photo'&&uuid.test(f.assetId??''))items.push({id:i.id+':'+f.assetId,recordId:i.id,category:'Inspeção',title:i.title??'',sector:i.site??'',date:i.date??''});
    }
    return {ok:true,items,limited:co.inspections.length>MAX_PHOTO_INSPECTIONS};
   }
   case 'clientPortalPhotoEvidenceFile':{
    need(args.length===2&&uuid.test(a??'')&&typeof b==='string');
    const [inspection,asset,...rest]=b.split(':');
    need(!rest.length&&uuid.test(inspection??'')&&uuid.test(asset??''));
    const r=await verifiedMedia(`/api/v1/companies/${a}/published-inspections/${inspection}/media/photo/${asset}`,'photo');
    return {ok:true,mimeType:r.mime,base64:r.base64};
   }
   case 'clientPortalMyEvidence':{
    need(args.length===1&&uuid.test(a??''));
    const co=await company(a);
    if(co.permissions?.naoConformidades!==true||co.permissions?.enviarEvidencia!==true||!Array.isArray(co.nonConformities))throw fail(403,'Envio de evidências não autorizado.');
    const evidences=[];
    for(const f of co.nonConformities){
     if(!uuid.test(f?.id??''))continue;
     const r=await (await send(createCorrectionEvidenceRouter,`/api/v1/companies/${a}/findings/${f.id}/correction-evidence`)).json();
     for(const row of Array.isArray(r.items)?r.items:[])evidences.push({id:row.id,ncId:f.id,date:row.created_at??row.createdAt??'',note:row.description??'',
      status:({pending:'PENDENTE_VALIDACAO',submitted:'PENDENTE_VALIDACAO',approved:'VALIDADA',rejected:'REJEITADA'})[row.status]??row.status,
      hasPhoto:Array.isArray(row.photos)&&row.photos.some(x=>x?.kind==='after')});
    }
    return {ok:true,evidences:evidences.sort((x,y)=>(Date.parse(y.date)||0)-(Date.parse(x.date)||0))};
   }
   case 'clientPortalSubmitEvidence':{
    need(args.length===4&&uuid.test(a??'')&&uuid.test(b??'')&&text(c3,1000)!==null&&(d===null||(d&&typeof d==='object'&&!Array.isArray(d))));
    const note=c3.trim(),operationId=randomUUID();
    if(d===null){
     if(!note)throw fail(400,'Descreva a correção realizada.');
     await send(createTreatmentRouter,`/api/v1/companies/${a}/findings/${b}/corrections`,{verb:'POST',body:{operationId,description:note}});
    }else{
     // The page converts the photo to JPEG and asks for the privacy review first.
     if(d.mimeType!=='image/jpeg'||typeof d.base64!=='string'||d.reviewedForPrivacy!==true||Object.keys(d).some(k=>!['mimeType','base64','reviewedForPrivacy'].includes(k)))throw fail(400,'Envie a fotografia em JPG e confirme a revisão de privacidade.');
     await send(createCorrectionEvidenceRouter,`/api/v1/companies/${a}/findings/${b}/correction-evidence`,{verb:'POST',body:{operationId,description:note||'Fotografia da correção enviada pelo cliente.',after:d.base64,confirmed:true,reviewedForPrivacy:true}});
    }
    return {ok:true,message:'Correção enviada para validação da Auditar.'};
   }
   case 'clientPortalReviewEvidence':{
    need(args.length===2&&uuid.test(a??'')&&['VALIDADA','REJEITADA'].includes(b));
    const catalog=await sql('SELECT auditar_sst.original_visible_catalog_v1(NULL,false) AS result',[]);
    const companies=Array.isArray(catalog?.companies)?catalog.companies.slice(0,MAX_REVIEW_COMPANIES):[];
    let found=null;
    for(const co of companies){
     if(!uuid.test(co?.id??''))continue;
     let queue;try{queue=await sql('SELECT auditar_sst.original_evidence_queue_v1($1::uuid) AS result',[co.id]);}catch(e){if(e?.status===403)continue;throw e;}
     const hit=Array.isArray(queue?.evidences)?queue.evidences.find(x=>x?.id===a):null;
     if(hit&&uuid.test(hit.ncId??'')){found={company:co.id,finding:hit.ncId};break;}
    }
    if(!found)throw fail(404,'Evidência não encontrada ou já conferida.');
    const approved=b==='VALIDADA';
    await send(createCorrectionEvidenceRouter,`/api/v1/companies/${found.company}/findings/${found.finding}/correction-evidence/${a}/review`,{verb:'POST',body:{operationId:randomUUID(),decision:approved?'approved':'rejected',reason:approved?'':'Complemento solicitado pela Auditar no painel.',confirmed:true}});
    return {ok:true,message:approved?'Evidência validada.':'Complemento solicitado ao cliente.'};
   }
   case 'clientPortalAdminArchivePanel':
   case 'clientPortalAdminRestorePanel':{
    const archive=method==='clientPortalAdminArchivePanel';
    need(args.length===(archive?2:1)&&uuid.test(a??'')&&(!archive||text(b,1000)!==null));
    const r=await sql('SELECT auditar_sst.original_panel_archive_change_v1($1::uuid,$2::boolean,$3::text) AS result',[a,archive,archive?(b.trim()||'Arquivado pela Central ADM.'):'']);
    if(r?.ok!==true||r.archived!==archive)throw fail(503,'Central indisponível.');
    return {ok:true,message:archive?'Painel arquivado. Ele pode ser restaurado em "Painéis arquivados".':'Painel restaurado.'};
   }
  }
  throw fail(404,'Função ainda não habilitada.');
 };
}

// Page patch: the original form sent any image type without a privacy review.
const SEND_PHOTO="const raw=String(reader.result||'');send({mimeType:file.type,base64:raw.split(',')[1]||''});";
const SEND_JPEG="const raw=String(reader.result||'');auditarFlyJpeg(raw,image=>{if(!image){message.textContent='Não foi possível preparar a fotografia. Use uma foto JPG ou PNG.';message.className='error';submit.disabled=false;return;}if(!window.confirm('Antes de enviar: a fotografia não mostra rostos, documentos ou outros dados pessoais?')){message.textContent='Envio cancelado. Revise a fotografia antes de enviar.';message.className='error';submit.disabled=false;return;}send({mimeType:'image/jpeg',base64:image,reviewedForPrivacy:true});});";
const JPEG_HELPER="\nfunction auditarFlyJpeg(dataUrl,done){const img=new Image();img.onerror=()=>done(null);img.onload=()=>{let scale=Math.min(1,1600/Math.max(img.naturalWidth||1,img.naturalHeight||1));for(let attempt=0;attempt<8;attempt++){const cv=document.createElement('canvas');cv.width=Math.max(1,Math.round((img.naturalWidth||1)*scale));cv.height=Math.max(1,Math.round((img.naturalHeight||1)*scale));const ctx=cv.getContext('2d');ctx.fillStyle='#fff';ctx.fillRect(0,0,cv.width,cv.height);ctx.drawImage(img,0,0,cv.width,cv.height);const out=(cv.toDataURL('image/jpeg',attempt<4?0.85-attempt*0.12:0.6).split(',')[1]||'');if(out&&Math.floor(out.length*3/4)<=500000)return done(out);if(attempt>=3)scale*=0.75;}done(null);};img.src=dataUrl;}\n";
export function patchEvidencePhotoUpload(source){
 const parts=source.split(SEND_PHOTO);
 if(parts.length!==2)throw Error('evidence_upload_patch_failed');
 return parts.join(SEND_JPEG)+JPEG_HELPER;
}

// Client form of the Central ADM: the login is the client's e-mail and the
// password is created by the client in Primeiro acesso. Every target must
// match exactly once in the hash-verified original assets.
const CLIENT_FORM_JS=[
 ["if(!id&&password.length<8){adminNotice('Defina uma senha de pelo menos 8 caracteres.',true);return;}",''],
 ["if(!/^[a-z0-9][a-z0-9._-]{2,59}$/.test(username)){adminNotice('Use um usuário de 3 a 60 caracteres com letras, números, ponto, traço ou sublinhado.',true);return;}",
  "if(username.length>254||!/^[^\\s@]+@[^\\s@]+\\.[^\\s@]+$/.test(username)){adminNotice('Informe um e-mail válido para o acesso do cliente.',true);return;}"],
 ['username:username,contactEmail:contactEmail,','email:username,'],
 ['password:password,companyId:companyId,','companyId:companyId,'],
 ["$('clientEmail').value=user?(user.username||String(user.email||'').split('@')[0]):'';","$('clientEmail').value=user?String(user.email||''):'';$('clientEmail').readOnly=!!user&&!user.pending;"],
 ["adminNotice(user?'Editando acesso existente.':'Defina uma senha inicial para o novo cliente.');",
  "adminNotice(user?(user.pending?'Editando convite pendente.':'Editando acesso existente. O e-mail de acesso não muda.'):'Informe o e-mail do cliente. Ele recebe um código e cria a própria senha no Primeiro acesso.');"],
 ["text('div','Usuário: '+(user.username||String(user.email||'').split('@')[0]||'—'),'muted'),","text('div','E-mail: '+(user.email||'—'),'muted'),"],
 ["text('div',(user.active?'Ativo':'Inativo')+' • Empresa vinculada: '+",
  "text('div',(user.pending?(user.expired?'Convite vencido: salve de novo para renovar':'Convite pendente: aguardando o primeiro acesso'):user.active?'Ativo':'Inativo')+' • Empresa vinculada: '+"]
];
const MANAGEMENT_UI_JS=[
 ["edit.onclick=()=>adminForm(user);head.append(label,edit);line.append(head);holder.append(line);",
  "edit.onclick=()=>adminForm(user);head.append(label,edit);if(user.pending===true){const cancel=text('button','Cancelar convite','secondary');cancel.type='button';cancel.onclick=()=>{if(!confirm('Cancelar este convite? O cliente não poderá concluir o primeiro acesso com ele.'))return;cancel.disabled=true;const session=token;call('clientPortalAdminCancelClientInvite',[session,user.id],r=>{if(session!==token)return;cancel.disabled=false;if(r&&r.ok){adminForm(null);adminLoadUsers();adminNotice(r.message);}else adminNotice(r&&r.message||'Não foi possível cancelar.',true);},err=>{if(session===token){cancel.disabled=false;adminNotice(err,true);}});};head.append(cancel);}line.append(head);holder.append(line);"],
 ["if(current&&current.user&&current.user.role==='admin')r.append(vButton('Editar',()=>v54AdminRecordForm(box,c,type,title,x),'secondary'));",
  "if(current&&current.user&&current.user.role==='admin'){r.append(vButton('Editar',()=>v54AdminRecordForm(box,c,type,title,x),'secondary'));if(x.id&&x.updatedAt){const del=vButton('Excluir',()=>{if(!confirm('Excluir este registro da lista? O histórico será preservado.'))return;del.disabled=true;const session=token;call('clientPortalAdminDeleteManagementRecord',[session,{companyId:c.id,id:x.id,type,updatedAt:x.updatedAt}],res=>{if(session!==token)return;del.disabled=false;if(res&&res.ok){setMessage(res.message);load();}else setMessage(res&&res.message||'Não foi possível excluir.',true);},err=>{if(session===token){del.disabled=false;setMessage(err,true);}});},'secondary');r.append(del);}}"]
];
const GROUP_UI_JS=[
 ["form.onsubmit=e=>{e.preventDefault();save.disabled=true;vRequest('agSaveGroup',[token,{...vFormValues(form),id:existing&&existing.id||''}],res=>{selectedGroupId=res.id;loadGroup();});save.disabled=false;};",
  "form.onsubmit=e=>{e.preventDefault();if(save.disabled)return;save.disabled=true;const session=token;call('agSaveGroup',[session,{...vFormValues(form),id:existing&&existing.id||''}],res=>{if(session!==token||!form.isConnected)return;save.disabled=false;if(!res||!res.ok)return setMessage(res&&res.message||'Não foi possível salvar o grupo.',true);selectedGroupId=res.id;if(portalMode==='individual'&&v53AdminView==='groups')v53AdminGroups();else loadGroup();},err=>{if(session===token&&form.isConnected){save.disabled=false;setMessage(err,true);}});};"],
 ["form.onsubmit=e=>{e.preventDefault();save.disabled=true;vRequest('agSaveUnit',[token,{...vFormValues(form),id:existing&&existing.id||'',groupId:groupId}],()=>loadGroup());save.disabled=false;};",
  "form.onsubmit=e=>{e.preventDefault();if(save.disabled)return;save.disabled=true;const session=token;call('agSaveUnit',[session,{...vFormValues(form),id:existing&&existing.id||'',groupId:groupId}],res=>{if(session!==token||!form.isConnected)return;save.disabled=false;if(!res||!res.ok)return setMessage(res&&res.message||'Não foi possível salvar a unidade.',true);if(portalMode==='individual'&&v53AdminView==='groups')v53AdminGroups();else loadGroup();},err=>{if(session===token&&form.isConnected){save.disabled=false;setMessage(err,true);}});};"],
 ["call('agUnitPortalData',[token,unitId],res=>{if(!res||!res.ok)",
  "const requested=token,groupId=selectedGroupId;call('agUnitPortalData',[token,unitId],res=>{if(token!==requested||selectedGroupId!==groupId||selectedUnitId!==unitId||portalMode!=='group-unit')return;if(!res||!res.ok)"],
 ["call('agGroupRollup',[token,g.id],res=>{if(!res||!res.ok||selectedGroupId!==g.id||selectedUnitId)return;",
  "const rollupToken=token;call('agGroupRollup',[token,g.id],res=>{if(rollupToken!==token||(portalMode!=='group'&&!(portalMode==='individual'&&v53AdminView==='groups'))||selectedGroupId!==g.id||selectedUnitId||!host.contains(summary))return;if(!res||!res.ok){host.append(vEmpty(res&&res.message||'Não foi possível carregar os indicadores das unidades.'));return;}summary.append(vNode('p','small-note','Indicadores dos painéis vinculados e visíveis. — significa dado não disponível; atividades exibem até 12 vistorias recentes por unidade. Registros manuais do grupo ainda não têm armazenamento nesta central.'));"],
 ["['Melhorias executadas',(res.units||[]).reduce((t,u)=>t+(u.improvements||[]).filter(x=>x.kind==='EXECUTADA'&&v51InPeriod(x.completedDate||x.date)).length,0),'good']","['Melhorias executadas',null,'good']"],
 ["['Atividades no período',filteredActivities.length,'good']","['Vistorias recentes no período',filteredActivities.length,'good']"],
 ["['Melhorias período',periodDone.length],['Atividades período',periodActs.length]","['Melhorias período',null],['Vistorias recentes no período',u.linked?periodActs.length:null]"],
 ["vNode('b','',n||0),vNode('span','',l)","vNode('b','',n==null?'—':n),vNode('span','',l)"],
 ["res.counts.photoEvidence||0","res.counts.photoEvidence==null?'—':res.counts.photoEvidence"],
 ["'fotografia(s) disponíveis nas unidades com painel publicado'","'vínculo(s) de fotografia em vistorias publicadas nas unidades com painel'"],
 ["(res.counts.pendingValidations||0)?vNode('div','v54-top-alert','Há '+res.counts.pendingValidations+' correção(ões) aguardando validação nas unidades.'):v54Empty('Nenhuma correção aguardando validação.')","res.counts.pendingValidations==null?v54Empty('Dados de correções indisponíveis.'):res.counts.pendingValidations?vNode('div','v54-top-alert','Há '+res.counts.pendingValidations+' não conformidade(s) aguardando validação nas unidades.'):v54Empty('Nenhuma não conformidade aguardando validação nas unidades vinculadas.')"],
 ["res.counts.incidentsOpen||0","res.counts.incidentsOpen==null?'—':res.counts.incidentsOpen"],
 ["res.counts.requestsOpen||0","res.counts.requestsOpen==null?'—':res.counts.requestsOpen"],
 ["c[1]==='periodDone'?done:c[1]==='periodActs'?acts:u[c[1]]","c[1]==='periodDone'?null:c[1]==='periodActs'?(u.linked?acts:null):u[c[1]]"],
 ["call('clientPortalPublishedPdfList',[session,c.id],r=>{","call(c.agUnitId?'agUnitPublishedPdfList':current?.user?.role==='admin'?'clientPortalAdminPublishedPdfList':'clientPortalPublishedPdfList',[session,c.agUnitId||c.id],r=>{"],
 ["note.textContent=r.items.length+' PDF(s) disponível(is)'+(r.limited?' • limite da consulta atingido':'');","note.textContent=r.items.length+' PDF(s) disponível(is)'+(r.limited?' • consulta parcial':'')+(r.appAvailable===false?' • Consulta administrativa dos PDFs do aplicativo ainda indisponível neste ambiente.':'');"],
 ["call('clientPortalPublishedPdfFile',[session,c.id,x.inspectionId,x.fileId],r=>{","call(c.agUnitId?'agUnitPublishedPdfFile':current?.user?.role==='admin'?'clientPortalAdminPublishedPdfFile':'clientPortalPublishedPdfFile',[session,c.agUnitId||c.id,x.inspectionId,x.fileId],r=>{"],
 ["call('clientPortalReportPdf',[token,company.id,report.id],res=>{","call(company.agUnitId?'agGetPanelPdf':current?.user?.role==='admin'?'clientPortalAdminReportPdf':'clientPortalReportPdf',[token,company.agUnitId||company.id,report.id],res=>{"],
 ["else{method='clientPortalReportPdf';args=[token,company.id,r.id];}","else{method=current?.user?.role==='admin'?'clientPortalAdminReportPdf':'clientPortalReportPdf';args=[token,company.id,r.id];}"],
 ["if(v55EvidenceCache[key])return done(v55EvidenceCache[key]);const method=c&&c.agUnitId?'agPhotoEvidenceList':'clientPortalPhotoEvidenceList'","const admin=!!c?.agUnitId||current?.user?.role==='admin',session=token;if(!admin&&v55EvidenceCache[key])return done(v55EvidenceCache[key]);const method=c&&c.agUnitId?'agPhotoEvidenceList':admin?'clientPortalAdminPhotoEvidenceList':'clientPortalPhotoEvidenceList'"],
 ["call(method,args,res=>{if(!res||!res.ok){setMessage(res&&res.message||'Não foi possível consultar as evidências.'","call(method,args,res=>{if(session!==token)return;if(!res||!res.ok){setMessage(res&&res.message||'Não foi possível consultar as evidências.'"],
 ["v55EvidenceCache[key]=res.items||[];done(v55EvidenceCache[key]);","if(admin){if(res.limited)setMessage('Consulta parcial: até 120 fotografias publicadas por empresa.');return done(res.items||[]);}v55EvidenceCache[key]=res.items||[];done(v55EvidenceCache[key]);"],
 ["const method=c&&c.agUnitId?'agPhotoEvidenceFile':'clientPortalPhotoEvidenceFile',args=","const session=token,method=c&&c.agUnitId?'agPhotoEvidenceFile':current?.user?.role==='admin'?'clientPortalAdminPhotoEvidenceFile':'clientPortalPhotoEvidenceFile',args="],
 ["call(method,args,res=>{button.disabled=false;button.textContent='Abrir foto';","call(method,args,res=>{if(session!==token||!holder.isConnected)return;button.disabled=false;button.textContent='Abrir foto';"],
 ["if(total){box.append(vButton('📷 Abrir Central de Evidências'","if(total||c.agUnitId||current?.user?.role==='admin'){box.append(vButton('📷 Abrir Central de Evidências'"],
 ["base.concat(scoped).forEach(([label,kind])=>toolbar.append(vButton(label,()=>{","base.concat(scoped).forEach(([label,kind])=>toolbar.append(vButton(label,()=>{if(!['central','group','editGroup','unit'].includes(kind))return setMessage('Esta função de cadastro manual, importação ou configuração de grupo ainda não está integrada à central.',true);"],
 ["Crie o primeiro grupo empresarial ou sincronize os grupos que já chegam do aplicativo.","Crie o primeiro grupo empresarial. A sincronização automática de grupos ainda não está integrada à central."]
];
const CLIENT_FORM_HTML=[
 ['<label for="clientEmail">Usuário de acesso</label><input id="clientEmail" type="text" required minlength="3" maxlength="60" autocomplete="off" autocapitalize="none" spellcheck="false" placeholder="ex.: grupoideal">',
  '<label for="clientEmail">E-mail de acesso do cliente</label><input id="clientEmail" type="email" required maxlength="254" autocomplete="off" autocapitalize="none" spellcheck="false" placeholder="ex.: gestor@empresa.com.br">'],
 ['<div><label for="clientContactEmail">','<div class="hidden"><label for="clientContactEmail">'],
 ['<div><label for="clientPassword">Senha inicial (mínimo 8 caracteres; deixe vazia ao editar)</label><input id="clientPassword" type="password" minlength="8" autocomplete="new-password"></div>',
  '<div><small class="muted">Sem senha aqui: o cliente cria a própria senha no Primeiro acesso, com um código enviado a este e-mail.</small><input id="clientPassword" type="hidden"></div>']
];
const replaceOnce=(source,pairs)=>pairs.reduce((out,[from,to])=>{const parts=out.split(from);if(parts.length!==2)throw Error('client_form_patch_failed');return parts.join(to);},source);
export const patchClientAccessHtml=html=>replaceOnce(html,CLIENT_FORM_HTML);
export const patchClientAccessJs=js=>patchDirectorUi(patchGroupManualUi(replaceOnce(replaceOnce(replaceOnce(js,CLIENT_FORM_JS),MANAGEMENT_UI_JS),GROUP_UI_JS)));
export function patchClientAccessForm({html,js}){return {html:patchClientAccessHtml(html),js:patchClientAccessJs(js)};}
