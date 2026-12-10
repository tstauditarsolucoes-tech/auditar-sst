// Optional staff-only R2 read path for ORIGINAL external attachments. Fallback is the original router.
import {createCloudflareMediaBridges} from './cloudflare-r2-media-v1.mjs';
const uuid='[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}';
const report=new RegExp('^/api/v1/companies/('+uuid+')/external-reports/('+uuid+')/file$');
const uploadReport=new RegExp('^/api/v1/companies/('+uuid+')/external-reports/('+uuid+')$');
const photo=new RegExp('^/api/v1/companies/('+uuid+')/findings/('+uuid+')/external-photos/('+uuid+')$');
export function matchesR2ExternalPath(path,env,method='GET'){
 const m=method==='GET'?(report.exec(path)??photo.exec(path)):method==='PUT'?(uploadReport.exec(path)??photo.exec(path)):null;
 return Boolean(m&&env?.SST_ENVIRONMENT==='homologacao'&&env.SST_R2_MEDIA_HTTP_QA==='true'&&env.SST_R2_EXTERNAL_QA==='true'&&env.SST_R2_SHADOW_ENABLED==='true'&&env.SST_R2_PROVIDER_RECEIPTS_QA==='true'&&env.SST_R2_QA_COMPANY_ID===m[1]);
}
export function createR2ExternalReadRoute({env,verify,transaction,makeBridges=createCloudflareMediaBridges}){
 return async request=>{
  const u=new URL(request.url),r=report.exec(u.pathname),p=photo.exec(u.pathname);
  if(request.method!=='GET'||u.search||request.body!==null||!matchesR2ExternalPath(u.pathname,env))return undefined;
  const token=/^Bearer ([A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+)$/.exec(request.headers.get('authorization')??'')?.[1];
  if(!token||token.length>8192)return undefined;
  try{
   const subject=await verify(token);
   if(typeof subject!=='string'||!subject.trim()||subject.length>512)return undefined;
   const bridge=makeBridges({env,transaction});
   const result=r?await bridge.recoverExternalReport({subject,company:r[1],reportId:r[2]}):await bridge.recoverExternalPhoto({subject,company:p[1],findingId:p[2],assetId:p[3]});
   return new Response(result.bytes,{status:200,headers:{'Cache-Control':'private, no-store','X-Content-Type-Options':'nosniff','Content-Type':'application/octet-stream','Content-Length':String(result.meta.size),'X-Content-SHA256':result.meta.sha256,'Content-Disposition':'attachment; filename="'+(r?'relatorio-externo.pdf':'evidencia-relatorio.jpg')+'"'}});
  }catch{return undefined;}
 };
}

// The original PUT route owns validation, authentication, privacy and DB commit.
// No success is returned for QA uploads before an immutable R2 copy is verified.
// Non-QA routes and all client publication/sharing operations remain unchanged.
const pending=()=>Response.json({ok:false,error:'media_replication_pending'},{status:503,headers:{'Cache-Control':'private, no-store','X-Content-Type-Options':'nosniff'}});
export function createR2ExternalWriteRoute({env,verify,transaction,reportRouter,photoRouter,makeBridges=createCloudflareMediaBridges}){
 return async request=>{
  const u=new URL(request.url),r=uploadReport.exec(u.pathname),p=photo.exec(u.pathname);
  if(request.method!=='PUT'||u.search||!matchesR2ExternalPath(u.pathname,env,'PUT'))return undefined;
  const token=/^Bearer ([A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+)$/.exec(request.headers.get('authorization')??'')?.[1];
  // Never inspect or replicate the request bytes directly: the original
  // router validates input, writes to Neon and checks the staff permission.
  const result=await (r?reportRouter:photoRouter)(request);
  if(!result||!result.ok)return result??pending();
  if(!token||token.length>8192)return pending();
  try{
   const saved=await result.clone().json();
   const expected=r?{companyId:r[1],reportId:r[2]}:{companyId:p[1],findingId:p[2],assetId:p[3]};
   if(saved?.ok!==true||(r?saved.id!==r[2]:saved.findingId!==p[2]||saved.assetId!==p[3])||!/^[0-9a-f]{64}$/.test(saved.sha256??''))return pending();
   const subject=await verify(token);
   if(typeof subject!=='string'||!subject.trim()||subject.length>512)return pending();
   const bridge=makeBridges({env,transaction});
   const args=r?{subject,company:r[1],reportId:r[2]}:{subject,company:p[1],findingId:p[2],assetId:p[3]};
   // Idempotent re-upload of a published PDF is allowed only if its
   // previously verified object remains intact. No historical backfill.
   const copy=r&&saved.status==='published'
    ? {...(await bridge.recoverExternalReport(args)).meta,shadowVerified:true}
    : await (r?bridge.externalReport:bridge.externalPhoto)({...args,confirmedNewDataSource:true});
   if(copy?.shadowVerified!==true||copy.sha256!==saved.sha256||!Object.entries(expected).every(([k,v])=>copy[k]===v))return pending();
   return result;
  }catch{return pending();}
 };
}
