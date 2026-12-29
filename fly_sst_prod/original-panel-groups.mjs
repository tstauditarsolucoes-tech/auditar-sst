// Original group UI, against the existing Neon business catalog. No Apps Script
// fallback, no change to the client-only PDF permission or to group login.
import {createHash} from 'node:crypto';
import {createAdminPublishedMedia} from './original-admin-published-media.mjs';

export const groupActionMethods=Object.freeze(['agGroupRollup','agUnitPortalData','agUnitCompanyLogo','agGetFile','agSaveGroup','agSaveUnit','agGetPanelPdf','agUnitPublishedPdfList','agUnitPublishedPdfFile','agPhotoEvidenceList','agPhotoEvidenceFile','clientPortalAdminPublishedPdfList','clientPortalAdminPublishedPdfFile','clientPortalAdminReportPdf','clientPortalAdminPhotoEvidenceList','clientPortalAdminPhotoEvidenceFile']);
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const isId=v=>typeof v==='string'&&uuid.test(v);
const isObject=v=>v!==null&&typeof v==='object'&&!Array.isArray(v);
const arr=v=>Array.isArray(v)?v:[];
const n=v=>Number.isSafeInteger(v)&&v>=0?v:null;
const sum=(items,key)=>items.length&&items.every(x=>n(x[key])!==null)?items.reduce((t,x)=>t+x[key],0):null;
const limits={name:150,legalName:180,cnpj:20,address:240,district:90,city:100,state:2,manager:140,segment:40};
const MAX_UNITS=200;
const row=async(q,s,p=[]) => (await q(s,p)).rows[0]?.result;
const en=(v)=>v===true||v==='true';
const validBool=v=>typeof v==='boolean'||v==='true'||v==='false';

export function createGroupActions({transaction,fail,mapError,binding=null}){
 const media=createAdminPublishedMedia({binding,fail});
 const need=(ok)=>{if(!ok)throw fail(400,'Confira os dados do grupo ou da unidade.');};
 const unavailable=()=>fail(404,'Unidade ou arquivo indisponível.');
 const invalid=()=>fail(503,'Central indisponível.');
 const authorized=async q=>{
  const p=await row(q,'SELECT auditar_sst.panel_session_v1() AS result');
  if(p?.ok!==true||p.role!=='admin'||p.globalAdmin!==true)throw fail(403,'Acesso não autorizado.');
 };
 const run=async(subject,write,fn)=>{
  try{return await transaction(subject,async q=>{
   if(!write)await q('SET TRANSACTION READ ONLY',[]);
   await authorized(q);return fn(q);
  });}catch(e){throw mapError(e);}
 };
 const catalog=async q=>{
  const c=await row(q,'SELECT auditar_sst.business_catalog() AS result');
  if(c?.ok!==true||!Array.isArray(c.groups)||!Array.isArray(c.units))throw invalid();
  return c;
 };
 const unit=async(q,id)=>{
  const c=await catalog(q),matches=c.units.filter(u=>u.id===id&&c.groups.some(g=>g.id===u.groupId));
  if(matches.length!==1)throw unavailable();
  const u=matches[0];if(u.companyId!==''&&!isId(u.companyId))throw invalid();
  return u;
 };
 const linkedCompany=async(q,u,full=true)=>{
  if(!u.companyId)return null;
  const r=await row(q,'SELECT auditar_sst.original_visible_catalog_v1($1::uuid,$2::boolean) AS result',[u.companyId,full]);
  if(r?.ok!==true||r.company?.id!==u.companyId)throw unavailable();
  return r.company;
 };
 const recordCount=(records,key)=>{
  const r=records?.[key];if(!Array.isArray(r)||r.length>=50)return null;
  // Free-form statuses are not a reliable complete life-cycle vocabulary.
  // Count only explicit known open statuses; unexpected values => unknown.
  const open=new Set(['aberto','aberta','pendente','em andamento','em análise','em analise','aguardando','em atendimento']);
  const closed=new Set(['concluído','concluida','concluída','concluido','encerrado','encerrada','atendido','atendida','resolvido','resolvida','cancelado','cancelada']);
  const statuses=r.map(x=>String(x?.status??'').trim().toLowerCase());
  return statuses.every(s=>open.has(s)||closed.has(s))?statuses.filter(s=>open.has(s)).length:null;
 };
 const rollup=async(q,id)=>{
  const cat=await catalog(q);
  if(!cat.groups.some(g=>g.id===id))throw unavailable();
  const units=cat.units.filter(u=>u.groupId===id);
  if(units.length>MAX_UNITS)throw fail(409,'Grupo acima do limite desta consulta.');
  // This independently filters inactive, archived and inaccessible companies.
  const visible=await row(q,'SELECT auditar_sst.original_visible_catalog_v1(NULL,false) AS result');
  if(visible?.ok!==true||!Array.isArray(visible.companies))throw invalid();
  const ids=[...new Set(units.filter(u=>isId(u.companyId)&&visible.companies.some(c=>c.id===u.companyId)).map(u=>u.companyId))];
  const stats=ids.length?await row(q,`SELECT coalesce(jsonb_object_agg(c.id,auditar_sst.original_company_management_v1(c.id::uuid)),'{}'::jsonb) AS result FROM jsonb_array_elements_text($1::jsonb) AS c(id)`,[JSON.stringify(ids)]):{};
  const records=ids.length?(await row(q,'SELECT auditar_sst.original_management_record_v1($1,$2::uuid,$3::jsonb) AS result',['read_many',null,JSON.stringify(ids)]))?.records:{};
  if(!isObject(stats)||!isObject(records))throw invalid();
  const rows=units.map(u=>{
   const linked=ids.includes(u.companyId),s=linked?stats[u.companyId]:null,m=linked?records[u.companyId]:null;
   if(linked&&(s?.ok!==true||s.companyId!==u.companyId))throw invalid();
   const p=s?.published??{};
   const activities=arr(s?.recentInspections).filter(x=>isId(x?.id)&&typeof x.inspected_at==='string').map(x=>({id:x.id,type:'Vistoria publicada',title:x.title??'',date:x.inspected_at,unitId:u.id,unitName:u.name}));
   return {unitId:u.id,name:u.name,cnpj:u.cnpj,linked,workers:n(s?.app?.workers?.count),opportunities:null,trainingExpired:null,
    pendingValidations:n(p.awaiting),photoEvidence:n(p.photoLinks),incidentsOpen:recordCount(m,'incidents'),requestsOpen:recordCount(m,'requests'),
    openNcs:n(p.open)!==null&&n(p.awaiting)!==null?p.open+p.awaiting:null,publishedInspections:n(p.publishedInspections),unsafeActs:null,unsafeConditions:null,activities,improvements:[]};
  });
  const data=rows.filter(u=>u.linked);
  const counts=Object.fromEntries(['workers','opportunities','trainingExpired','pendingValidations','photoEvidence','incidentsOpen','requestsOpen','unsafeActs','unsafeConditions'].map(k=>[k,sum(data,k)]));
  counts.withPublication=data.length;
  return {ok:true,partial:true,counts,units:rows,recentActivities:data.flatMap(u=>u.activities).sort((a,b)=>b.date.localeCompare(a.date)||a.id.localeCompare(b.id)),coverage:{linked:data.length,total:rows.length,recentLimitPerUnit:12}};
 };
 const externalList=async(q,co)=>{
  const r=await row(q,'SELECT auditar_sst.external_report_v1($1::uuid,NULL,$2,NULL) AS result',[co.id,'list']);
  if(r?.ok!==true||!Array.isArray(r.items))throw invalid();
  return r;
 };
 const externalPdfs=async(q,co)=>{
  const inspections=arr(co.inspections).filter(i=>isId(i.id)&&i.status==='published');
  const ex=await externalList(q,co),ids=new Set(inspections.map(i=>i.id));
  return ex.items.filter(x=>x.status==='published'&&ids.has(x.inspection_id)&&isId(x.id)).map(x=>({inspectionId:x.inspection_id,fileId:x.id,filename:x.filename,source:'external'}));
 };
 const scope=async(q,id,individual)=>{
  const co=await linkedCompany(q,individual?{companyId:id}:await unit(q,id));
  if(!co)throw unavailable();return co;
 };
 const pdfList=async(q,co)=>{
  const external=await externalPdfs(q,co),app=await media.list(q,co.id,'pdf');
  const all=[...app.items,...external],keys=new Map();
  for(const f of all){const k=f.inspectionId+':'+f.fileId;keys.set(k,(keys.get(k)??0)+1);}
  return {ok:true,items:all.filter(f=>keys.get(f.inspectionId+':'+f.fileId)===1),limited:true,appAvailable:app.appAvailable};
 };
 const getPdf=async(subject,id,individual,i,fileId)=>{
  const result=await run(subject,false,async q=>{
   const co=await scope(q,id,individual);
   const external=(await externalPdfs(q,co)).filter(f=>f.inspectionId===i&&(!fileId||f.fileId===fileId));
   const appId=fileId??(await media.list(q,co.id,'pdf')).items.find(f=>f.inspectionId===i)?.fileId;
   const app=appId?await media.manifest(q,co.id,'pdf',i,appId):null;
   if(app){
    if(external.some(f=>f.fileId===app.fileId))throw unavailable();
    return {co:co.id,app};
   }
   const f=external[0];
   if(!f||external.filter(x=>x.fileId===f.fileId).length!==1)throw unavailable();
   const r=await row(q,'SELECT auditar_sst.external_report_v1($1::uuid,$2::uuid,$3,NULL) AS result',[co.id,f.fileId,'file']);
   if(r?.ok!==true||r.id!==f.fileId||typeof r.base64!=='string'||r.base64.length>2796204||typeof r.sha256!=='string')throw unavailable();
   const bytes=Buffer.from(r.base64,'base64');
   if(bytes.length<16||bytes.length>2097152||bytes.toString('base64')!==r.base64||bytes.subarray(0,5).toString()!=='%PDF-'||createHash('sha256').update(bytes).digest('hex')!==r.sha256)throw unavailable();
   return {co:co.id,file:f,base64:r.base64};
  });
  if(result.app)return media.download(result.app,()=>run(subject,false,async q=>{
   const co=await scope(q,id,individual);
   if(co.id!==result.co)throw unavailable();
   return media.manifest(q,co.id,'pdf',i,result.app.fileId);
  }));
  const f=result.file;
  return {ok:true,inspectionId:i,fileId:f.fileId,filename:f.filename,fileName:f.filename,base64:result.base64,mime:'application/pdf',mimeType:'application/pdf'};
 };
 const getPhoto=async(subject,id,individual,i,asset)=>{
  const r=await run(subject,false,async q=>{
   const co=await scope(q,id,individual);
   return {co:co.id,app:await media.manifest(q,co.id,'photo',i,asset)};
  });
  return media.download(r.app,()=>run(subject,false,async q=>{
   const co=await scope(q,id,individual);
   if(co.id!==r.co)throw unavailable();
   return media.manifest(q,co.id,'photo',i,asset);
  }));
 };
 return async({method,args,subject})=>{
  const [a,b,c]=args;
  switch(method){
   case 'agSaveGroup':
   case 'agSaveUnit':{
    const p=a,group=method==='agSaveGroup';
    const keys=group?['id','name','notes','showCipa']:['id','groupId','companyId','showCipa',...Object.keys(limits)];
    need(args.length===1&&isObject(p)&&Object.keys(p).length===keys.length&&keys.every(k=>Object.hasOwn(p,k))&&(p.id===''||isId(p.id))&&validBool(p.showCipa));
    if(group)need(typeof p.name==='string'&&p.name.trim().length>=3&&p.name.length<=150&&typeof p.notes==='string'&&p.notes.length<=500);
    else need(isId(p.groupId)&&(p.companyId===''||isId(p.companyId))&&Object.entries(limits).every(([k,len])=>typeof p[k]==='string'&&p[k].length<=len)&&p.name.trim().length>=2&&/^[\d.\/\- ]+$/.test(p.cnpj)&&p.cnpj.replace(/\D/g,'').length===14);
    const payload={...p,showCipa:en(p.showCipa),...(!group?{cnpj:p.cnpj.replace(/\D/g,'')}: {})};
    return run(subject,true,async q=>{
     if(!group&&payload.companyId)await linkedCompany(q,{companyId:payload.companyId},false);
     const r=await row(q,group?'SELECT auditar_sst.save_business_group($1::jsonb) AS result':'SELECT auditar_sst.save_business_unit($1::jsonb) AS result',[JSON.stringify(payload)]);
     if(r?.ok!==true||!isId(r.id)||(p.id&&r.id!==p.id))throw invalid();
     return {ok:true,id:r.id};
    });
   }
   case 'agGroupRollup':
    need(args.length===1&&isId(a));return run(subject,false,q=>rollup(q,a));
   case 'agUnitPortalData':
    need(args.length===1&&isId(a));return run(subject,false,async q=>{
     const u=await unit(q,a),co=await linkedCompany(q,u);
     return {ok:true,linked:!!co,companies:co?[{...co,agUnitId:u.id}]:[]};
    });
   case 'agUnitCompanyLogo':
    need(args.length===1&&isId(a));return run(subject,false,async q=>{
     const u=await unit(q,a);await linkedCompany(q,u,false);
     // Same initials fallback as the original individual company logo action.
     return {ok:true,available:false};
    });
   case 'agGetFile':
    need(args.length===2&&['report','evidence'].includes(a)&&isId(b));
    return run(subject,false,async q=>{
     // business_catalog explicitly has empty visits/actions; no manual-file
     // store or grant exists. Do not reinterpret a bare id as an app asset.
     await catalog(q);throw fail(404,'Arquivo manual do grupo indisponível neste ambiente.');
    });
   case 'agUnitPublishedPdfList':
   case 'clientPortalAdminPublishedPdfList':
    need(args.length===1&&isId(a));return run(subject,false,async q=>pdfList(q,await scope(q,a,method.startsWith('clientPortalAdmin'))));
   case 'agGetPanelPdf':
   case 'agUnitPublishedPdfFile':
   case 'clientPortalAdminReportPdf':
   case 'clientPortalAdminPublishedPdfFile':{
    const explicit=method.endsWith('PdfFile');
    need(args.length===(explicit?3:2)&&isId(a)&&isId(b)&&(!explicit||isId(c)));
    return getPdf(subject,a,method.startsWith('clientPortalAdmin'),b,c);
   }
   case 'agPhotoEvidenceList':
   case 'clientPortalAdminPhotoEvidenceList':
    need(args.length===1&&isId(a));return run(subject,false,async q=>{
     const co=await scope(q,a,method.startsWith('clientPortalAdmin')),r=await media.list(q,co.id,'photo');
     if(!r.appAvailable)throw fail(503,'Consulta das fotos do aplicativo ainda indisponível.');
     return r;
    });
   case 'agPhotoEvidenceFile':
   case 'clientPortalAdminPhotoEvidenceFile':{
    need(args.length===2&&isId(a)&&typeof b==='string');
    const [i,u,...extra]=b.split(':');need(extra.length===0&&isId(i)&&isId(u));
    return getPhoto(subject,a,method.startsWith('clientPortalAdmin'),i,u);
   }
   default:throw fail(404,'Função indisponível.');
  }
 };
}
