// Private QA only. Individual client accounts. No fallback to Apps Script.
import {ClientPanelSession} from './client-panel-session.mjs';
export function createPortalBridge(fetcher,revoked,makeId=()=>crypto.randomUUID(),{allowPublishedMedia=false,productionPreview=false,allowAdminPreview=false}={}){
 const session=new ClientPanelSession(fetcher,()=>{reset();revoked?.();});
 let key='',generation=0,queue=Promise.resolve(),adminUser=null;
 function reset(){adminUser=null;key='';generation++;session.logout();queue=Promise.resolve();}
 function catalog(d){
  if(d.truncated)throw Error('Catálogo incompleto. Consulte a Central.');
  return {ok:true,user:{role:'cliente',name:d.profile.name},companies:d.companies};
 }
 async function detail(c){
  if(c.findingsTruncated||c.inspectionsTruncated)throw Error('Dados incompletos. Consulte a Central.');
  const p=c.permissions,s=c.summary;
  const out={id:c.id,name:c.name,cnpj:c.cnpj,permissions:p,dataLevel:'partial'};
  if(p.indicadores===true&&s)out.summary={inspections:s.inspections,openNcs:s.open+s.awaitingValidation,overdueNcs:s.overdue,resolvedNcs:s.resolved};
  if(p.naoConformidades===true)out.nonConformities=c.findings.map(f=>({
   id:f.id,title:f.title,description:f.description,sector:f.site,priority:f.priority,
   dueDate:f.due_at,recommendation:f.recommendation,
   status:({open:'Aberta',awaiting_validation:'Aguardando validação',resolved:'Resolvida'})[f.status]||f.status
  }));
  if(p.relatorios===true){
   out.inspections=c.inspections.map(i=>({id:i.id,title:i.title,sector:i.site,date:i.inspected_at}));
   if(allowPublishedMedia){
    // Keep existing report cards. Discover PDFs from actual shared assets,
    // never from a synthesized filename or unverified count.
    out.reports=[];
    const photos=[];
    // Bounded concurrent reads, only within the currently selected company.
    for(let offset=0;offset<c.inspections.length;offset+=4){
     const batch=c.inspections.slice(offset,offset+4);
     const lists=await Promise.all(batch.map(i=>session.portalMediaList(c.id,i.id)));
     for(const [index,i] of batch.entries()){
     const files=lists[index];
     for(const f of files.filter(x=>x.kind==='photo'))photos.push({id:i.id+':'+f.assetId,recordId:i.id,category:'Inspeção',title:i.title,sector:i.site,date:i.inspected_at});
     const pdfs=files.filter(x=>x.kind==='pdf');
     if(!productionPreview&&!pdfs.length)out.reports.push({id:i.id,title:i.title,date:i.inspected_at,status:'Publicado',hasPdf:false});
     for(const file of pdfs)out.reports.push({id:i.id+':'+file.assetId,title:i.title,date:i.inspected_at,status:'Publicado',hasPdf:true});
     }
    }
    if(productionPreview)out.photoEvidenceSummary={total:photos.length,byType:photos.length?{'Inspeção':photos.length}:{},recent:photos.slice(0,6)};
   }
  }
  if(productionPreview){
   const keys=['summary','workforce','improvements','safetyObservations','actions','corrections','auditarActivities','photoEvidence','evolution','training','dds','integrations','cipa','incidents','documents','agenda','reports','history','requests','evidence','conformity'];
   const modules=Object.fromEntries(keys.map(k=>[k,false]));
   modules.summary=p.indicadores===true&&p.naoConformidades===true;
   modules.actions=p.naoConformidades===true&&(p.acoesCorretivas===true||p.enviarEvidencia===true);
   modules.safetyObservations=p.naoConformidades===true;
   modules.corrections=modules.evidence=p.naoConformidades===true&&p.enviarEvidencia===true;
   modules.reports=modules.photoEvidence=p.relatorios===true&&allowPublishedMedia;
   // Do not invent missing statistics for modules not yet connected.
   const home={summary:modules.summary&&modules.actions,actions:modules.actions&&p.indicadores===true,reports:modules.reports&&p.indicadores===true,photoEvidence:modules.photoEvidence&&p.indicadores===true};
   out.panelConfig={audience:'gerencia',modules,home,highlights:modules.summary&&modules.actions?['actions']:[],order:keys};
  }
  return out;
 }
 async function run(name,[handle,id,topic,input,evidence]){
  if(!key||handle!==key||!session.signedIn)throw Error('Entre novamente.');
  if(session.role==='admin'){
   if(!allowAdminPreview||!adminUser)throw Error('Acesso administrativo não autorizado.');
   if(name==='clientPortalStartData'){
    const companies=await session.adminDirectory(),archived=await session.adminRead('archived');
    if(!Array.isArray(archived.items)||archived.items.some(i=>typeof i.companyId!=='string'))throw Error('Lista de arquivados inválida.');
    const ids=new Set(archived.items.map(i=>i.companyId));
    return {ok:true,user:adminUser,companies:companies.map(c=>({...c,portalArchived:ids.has(c.id)})),partial:true};
   }
   if(name==='clientPortalCompanyData')return session.adminRead('companies/'+id);
   if(name==='clientPortalAdminOverview')return {ok:true,data:await session.adminRead('overview')};
   if(name==='clientPortalAdminStats')return session.adminRead('stats');
   if(name==='clientPortalAdminUsers')return {ok:true,users:await session.adminRead('client-users'),staff:await session.adminUsers()};
   if(name==='clientPortalAdminPendingValidations')return session.adminRead('pending');
   if(name==='clientPortalAdminEvidenceDetail'){
    const rows=await session.adminCorrectionList(id,topic),row=rows.find(x=>x.id===input);
    if(!row)throw Error('Correção não encontrada.');
    return {ok:true,correction:row};
   }
   if(name==='clientPortalAdminEvidencePhoto'){
    const blob=await session.adminCorrectionPhoto(id,topic,input,evidence);
    const bytes=new Uint8Array(await blob.arrayBuffer());let binary='';
    for(let i=0;i<bytes.length;i+=8192)binary+=String.fromCharCode(...bytes.subarray(i,i+8192));
    return {ok:true,mimeType:'image/jpeg',base64:btoa(binary)};
   }
   if(name==='clientPortalAdminReviewEvidence')return session.adminReviewCorrection(id,topic,input,evidence);
   if(name==='clientPortalAdminArchivedPanels')return session.adminRead('archived');
   if(name==='clientPortalAdminArchivePanel')return session.adminArchivePanel(id,true,topic??'');
   if(name==='clientPortalAdminRestorePanel')return session.adminArchivePanel(id,false,'');
   if(name==='agBootstrap')return session.adminRead('business');
   if(name==='clientPortalAdminCompanySave')return session.adminSaveCompany(id,topic);
   if(name==='clientPortalAdminSaveClientPermissions')return session.adminSaveClientPermissions(id,topic);
   if(name==='clientPortalAdminTechnicianDetail')return session.adminTechnician(id);
   if(name==='clientPortalAdminTechnicianSave')return session.adminTechnician(id,topic);
   throw Error('Operação administrativa ainda não integrada nesta prévia.');
  }
  if(name==='clientPortalStartData')return {...catalog(await session.catalog()),partial:true};
  if(name==='clientPortalData'){
   const d=catalog(await session.catalog()),companies=[];
   for(const c of d.companies)companies.push(await detail(await session.company(c.id)));
   return {...d,companies,partial:true};
  }
  if(name==='clientPortalCompanyData')return {ok:true,company:await detail(await session.company(id))};
  if(allowPublishedMedia&&['clientPortalReportPdf','clientPortalPhotoEvidenceList','clientPortalPhotoEvidenceFile'].includes(name)){
   const c=await session.company(id);
   if(c.permissions.relatorios!==true||!Array.isArray(c.inspections)||c.inspectionsTruncated)throw Error('Documentos não autorizados ou incompletos.');
   const encode=async blob=>{
    const bytes=new Uint8Array(await blob.arrayBuffer());let binary='';
    for(let i=0;i<bytes.length;i+=8192)binary+=String.fromCharCode(...bytes.subarray(i,i+8192));
    return {ok:true,mimeType:blob.type,base64:btoa(binary)};
   };
   if(name==='clientPortalPhotoEvidenceList'){
    const items=[];
    for(const i of c.inspections){
     for(const f of await session.portalMediaList(id,i.id))if(f.kind==='photo')items.push({id:i.id+':'+f.assetId,recordId:i.id,category:'Inspeção',title:i.title,sector:i.site,date:i.inspected_at});
    }
    return {ok:true,items};
   }
   const [inspection,asset,...rest]=String(topic??'').split(':');
   if(rest.length||!asset||!c.inspections.some(i=>i.id===inspection))throw Error('Arquivo não publicado.');
   const kind=name==='clientPortalReportPdf'?'pdf':'photo';
   const files=await session.portalMediaList(id,inspection);
   if(!files.some(f=>f.assetId===asset&&f.kind===kind))throw Error('Arquivo não publicado.');
   const file=await encode(await session.portalMediaFile(id,inspection,kind,asset));
   return kind==='pdf'?{...file,fileName:'Relatorio_Auditar.pdf'}:file;
  }
  if(['clientPortalSubmitEvidence','clientPortalMyEvidence','clientPortalEvidencePhoto'].includes(name)){
   const c=await session.company(id);
   if(c.permissions.naoConformidades!==true||c.permissions.enviarEvidencia!==true||!Array.isArray(c.findings))throw Error('Acesso não autorizado.');
   if(name==='clientPortalMyEvidence'){
    if(c.findingsTruncated)throw Error('Histórico incompleto. Consulte a Central.');
    const evidences=[];
    for(const f of c.findings){
     const rows=await session.correctionList(id,f.id);
     for(const row of rows)evidences.push({id:row.id,ncId:f.id,date:row.created_at,note:row.description,
      status:({pending:'PENDENTE_VALIDACAO',submitted:'PENDENTE_VALIDACAO',approved:'VALIDADA',rejected:'REJEITADA'})[row.status]||row.status,
      hasPhoto:row.photos.some(x=>x.kind==='after')});
    }
    return {ok:true,evidences:evidences.sort((a,b)=>Date.parse(b.date)-Date.parse(a.date))};
   }
   const f=c.findings.find(x=>x.id===topic);
   if(!f)throw Error('Ocorrência não publicada.');
   if(name==='clientPortalEvidencePhoto'){
    const rows=await session.correctionList(id,topic);
    if(!rows.some(x=>x.id===input&&x.photos.some(p=>p.kind==='after')))throw Error('Foto não disponível.');
    const blob=await session.correctionPhoto(id,topic,input,'after');
    const bytes=new Uint8Array(await blob.arrayBuffer());
    let binary='';
    for(let i=0;i<bytes.length;i+=8192)binary+=String.fromCharCode(...bytes.subarray(i,i+8192));
    return {ok:true,mimeType:'image/jpeg',base64:btoa(binary)};
   }
   if(f.status!=='open')throw Error('A ocorrência não está aberta. Atualize o painel.');
   if(typeof input!=='string'||input.length>1000||!evidence?.operationId)throw Error('Envio inválido.');
   const {operationId,after,reviewedForPrivacy}=evidence;
   const description=input.trim()||(after?'Fotografia da correção enviada pelo cliente.':'');
   if(after!==undefined){
    if(!after||reviewedForPrivacy!==true||evidence.confirmed!==true)throw Error('Confirme a revisão da fotografia.');
    await session.submitCorrection(id,topic,{operationId,description,after,confirmed:evidence.confirmed,reviewedForPrivacy});
   }else await session.submitTextCorrection(id,topic,{operationId,description});
   return {ok:true,message:'Correção enviada para validação da Auditar.'};
  }
  if(name==='clientTreatmentEmailPrefsGet'||name==='clientTreatmentEmailPrefsSet'){
   if(name==='clientTreatmentEmailPrefsSet'&&!topic)throw Error('Preferências ausentes.');
   await session.company(id);
   return session.emailPreferences(id,name==='clientTreatmentEmailPrefsSet'?topic:undefined);
  }
  if(['clientPortalTreatmentTopics','clientPortalTreatmentList','clientPortalTreatmentPost'].includes(name)){
   await session.company(id);
   if(name==='clientPortalTreatmentTopics')return session.topics(id);
   if(name==='clientPortalTreatmentList')return session.timeline(id,topic);
   return session.sendTreatment(id,topic,input);
  }
  throw Error('Operação ainda não integrada na homologação.');
 }
 return async function dispatch(name,args){
  if(name==='agUnifiedLogin'){
   reset();const g=generation;
   if(!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(args[0]))throw Error('Use o e-mail de cliente individual na homologação.');
   const raw=await session.login(args[0],args[1],allowAdminPreview);
   const d=raw.protocol==='admin-panel-v1'&&allowAdminPreview?{ok:true,user:{role:'admin',name:raw.profile.name},companies:[]}:catalog(raw);
   if(d.user.role==='admin')adminUser=d.user;
   if(g!==generation)throw Error('Sessão encerrada.');
   key=makeId();return {ok:true,user:d.user,portalMode:'individual',token:key};
  }
  if(name==='clientPortalLogout'&&key&&args[0]===key){reset();return {ok:true};}
  const g=generation;
  const job=queue.then(()=>run(name,args)).then(d=>{
   if(g!==generation)throw Error('Sessão encerrada.');
   return d;
  });
  queue=job.catch(()=>{});return job;
 };
}
