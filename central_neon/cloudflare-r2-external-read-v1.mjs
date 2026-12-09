// Optional staff-only R2 read path for ORIGINAL external attachments. Fallback is the original router.
import {createCloudflareMediaBridges} from './cloudflare-r2-media-v1.mjs';
const uuid='[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}';
const report=new RegExp('^/api/v1/companies/('+uuid+')/external-reports/('+uuid+')/file$');
const photo=new RegExp('^/api/v1/companies/('+uuid+')/findings/('+uuid+')/external-photos/('+uuid+')$');
export function matchesR2ExternalPath(path,env){
 const m=report.exec(path)??photo.exec(path);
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
