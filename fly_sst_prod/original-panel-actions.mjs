// QA: write and file actions of the original client panel that deployment 52 did
// not serve. Each action reuses the tested central routers or fixed SQL; the
// database remains the authority for permissions.
import {randomBytes,randomUUID} from 'node:crypto';
import {createTreatmentRouter} from '../central_neon/treatment-router.mjs';
import {createCorrectionEvidenceRouter} from '../central_neon/correction-evidence-router.mjs';
import {createNotificationsRouter} from '../central_neon/notifications-router.mjs';
import {createPortalMediaRouter} from '../central_neon/portal-media-router.mjs';

const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const BASE='https://panel.internal';
const MAX_PHOTO_INSPECTIONS=60,MAX_REVIEW_COMPANIES=200;
export const panelActionMethods=Object.freeze(['clientPortalTreatmentPost','clientTreatmentEmailPrefsSet','clientPortalReportPdf','clientPortalPhotoEvidenceList','clientPortalPhotoEvidenceFile','clientPortalMyEvidence','clientPortalSubmitEvidence','clientPortalReviewEvidence','clientPortalAdminArchivePanel','clientPortalAdminRestorePanel','clientPortalCompanyLogo','clientPortalAdminPanelConfig','clientPortalAdminSavePanelConfig','clientPortalAdminCopyPanelConfig']);
export const isPanelAction=method=>panelActionMethods.includes(method);
// Only the evidence upload carries a photo; every other action stays small.
export const panelActionMaxBytes=method=>method==='clientPortalSubmitEvidence'?1000000:4096;

export class PanelActionError extends Error{constructor(status,message){super(message);this.status=status;}}
const fail=(status,message)=>new PanelActionError(status,message);
const routerMessages={forbidden:'Acesso não autorizado.',not_found:'Registro indisponível ou não publicado.',invalid_event:'Mensagem inválida.',invalid_request:'Solicitação inválida.',invalid_scope:'Solicitação inválida.',invalid_preferences:'Preferências inválidas.',invalid_role_preferences:'Esta opção não está disponível para o seu perfil.',verified_email_required:'Cadastre e confirme seu e-mail para receber avisos.',invalid_evidence:'Envio inválido. Confira a descrição e a fotografia.',invalid_description:'Descreva a correção realizada.',evidence_conflict_or_limit:'Este envio já foi registrado ou atingiu o limite.',operation_conflict:'Esta operação já foi registrada.',invalid_review:'Validação inválida.',share_limit:'Limite de arquivos atingido.'};
const sqlFailure=e=>e instanceof PanelActionError?e:e?.code==='42501'?fail(403,'Acesso não autorizado.'):e?.code==='P0002'?fail(404,'Registro indisponível ou não publicado.'):['22023','22P02'].includes(e?.code)?fail(400,'Parâmetros inválidos.'):['54000','23514','23505'].includes(e?.code)?fail(409,'Limite atingido ou operação já registrada.'):fail(503,'Central indisponível.');
const text=(v,max)=>typeof v==='string'&&v.length<=max?v:null;

export function createPanelActions({transaction}){
 if(typeof transaction!=='function')throw TypeError('panel actions configuration required');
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
  const base64=async res=>Buffer.from(await res.arrayBuffer()).toString('base64');
  const need=(ok)=>{if(!ok)throw fail(400,'Solicitação inválida.');};
  const [a,b,c3,d]=args;
  switch(method){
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
   case 'clientPortalReportPdf':{
    need(args.length===2&&uuid.test(a??'')&&uuid.test(b??''));
    const list=await sql('SELECT auditar_sst.original_client_pdfs_v1($1::uuid,NULL,NULL) AS result',[a]);
    const files=Array.isArray(list?.items)?list.items.filter(x=>x?.inspectionId===b&&uuid.test(x.fileId??'')):[];
    const file=files.find(x=>x.source==='app')??files[0];
    if(!file)throw fail(404,'PDF ainda não publicado para este relatório.');
    const r=await sql('SELECT auditar_sst.original_client_pdfs_v1($1::uuid,$2::uuid,$3::uuid) AS result',[a,b,file.fileId]);
    if(r?.ok!==true||typeof r.base64!=='string'||!r.base64)throw fail(503,'Arquivo indisponível.');
    return {ok:true,mimeType:'application/pdf',mime:'application/pdf',base64:r.base64,fileName:typeof r.filename==='string'?r.filename:'Relatorio_Auditar.pdf'};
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
    const res=await send(createPortalMediaRouter,`/api/v1/companies/${a}/published-inspections/${inspection}/media/photo/${asset}`);
    return {ok:true,mimeType:res.headers.get('content-type')??'image/jpeg',base64:await base64(res)};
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
