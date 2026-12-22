// Private QA only. Individual client accounts. No fallback to Apps Script.
import {ClientPanelSession} from './client-panel-session.mjs';
export function createPortalBridge(fetcher,revoked,makeId=()=>crypto.randomUUID()){
 const session=new ClientPanelSession(fetcher,()=>{reset();revoked?.();});
 let key='',generation=0,queue=Promise.resolve();
 function reset(){key='';generation++;session.logout();queue=Promise.resolve();}
 function catalog(d){
  if(d.truncated)throw Error('Catálogo incompleto. Consulte a Central.');
  return {ok:true,user:{role:'cliente',name:d.profile.name},companies:d.companies};
 }
 function detail(c){
  if(c.findingsTruncated||c.inspectionsTruncated)throw Error('Dados incompletos. Consulte a Central.');
  const p=c.permissions,s=c.summary;
  const out={id:c.id,name:c.name,cnpj:c.cnpj,permissions:p,dataLevel:'partial'};
  if(p.indicadores===true&&s)out.summary={inspections:s.inspections,openNcs:s.open+s.awaitingValidation,overdueNcs:s.overdue,resolvedNcs:s.resolved};
  if(p.naoConformidades===true)out.nonConformities=c.findings.map(f=>({
   id:f.id,title:f.title,description:f.description,sector:f.site,priority:f.priority,
   dueDate:f.due_at,recommendation:f.recommendation,
   status:({open:'Aberta',awaiting_validation:'Aguardando validação',resolved:'Resolvida'})[f.status]||f.status
  }));
  if(p.relatorios===true)out.inspections=c.inspections.map(i=>({id:i.id,title:i.title,sector:i.site,date:i.inspected_at}));
  return out;
 }
 async function run(name,[handle,id,topic,input,evidence]){
  if(!key||handle!==key||!session.signedIn)throw Error('Entre novamente.');
  if(name==='clientPortalStartData')return {...catalog(await session.catalog()),partial:true};
  if(name==='clientPortalData'){
   const d=catalog(await session.catalog()),companies=[];
   for(const c of d.companies)companies.push(detail(await session.company(c.id)));
   return {...d,companies,partial:true};
  }
  if(name==='clientPortalCompanyData')return {ok:true,company:detail(await session.company(id))};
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
   const d=catalog(await session.login(...args));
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
