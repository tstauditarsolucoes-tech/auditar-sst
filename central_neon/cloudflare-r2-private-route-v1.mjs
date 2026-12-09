// Opt-in Cloudflare R2 media pilot using the ORIGINAL authenticated binary endpoint.
// Only a designated new QA company is eligible; other environments retain Neon.
import {createPrivateMediaRoute} from './private-media-route.mjs';
import {postgresPrivateMedia} from './private-media-postgres.mjs';
import {createCloudflareMediaBridges} from './cloudflare-r2-media-v1.mjs';
const uuid='[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}';
const mediaPath=new RegExp('^/api/v1/companies/('+uuid+')/media/(photo|signature|pdf)/([A-Za-z0-9_-]{1,120})/('+uuid+')$');
export function matchesR2QaMediaPath(path,env){
 const m=mediaPath.exec(path);
 return Boolean(m&&env?.SST_ENVIRONMENT==='homologacao'&&env.SST_R2_MEDIA_HTTP_QA==='true'&&
  env.SST_R2_SHADOW_ENABLED==='true'&&env.SST_R2_PROVIDER_RECEIPTS_QA==='true'&&
  env.SST_R2_QA_COMPANY_ID===m[1]&&!m[3].startsWith('ronda-'));
}
const failed=()=>({status:503,data:{ok:false,error:'media_replication_pending'},headers:{'Cache-Control':'private, no-store'}});
const ext={'image/jpeg':'jpg','image/png':'png','image/webp':'webp','application/pdf':'pdf'};
export function createR2PrivateMediaRoute({env,verify,transaction,syncEpoch,makePrimary=postgresPrivateMedia,makeBridges=createCloudflareMediaBridges}){
 return async request=>{
  if(!matchesR2QaMediaPath(new URL(request.url).pathname,env))return undefined;
  const handle=createPrivateMediaRoute({verify,syncEpoch,serviceFor:({subject,scope})=>{
   const primary=makePrimary({subject,scope,transaction});
   const args={subject,company:scope.companyId,recordId:scope.recordId,kind:scope.kind,assetId:scope.assetId};
   const bridges=()=>makeBridges({env,transaction});
   return {
    async upload(input){
     // Neon commits the immutable original first. Never acknowledge success to
     // the client until its R2 receipt is verified. Retry keeps the same ID.
     const result=await primary.upload(input);
     if(result.status!==200&&result.status!==201)return result;
     try{
      const copied=await bridges().internalMedia({...args,confirmedNewDataSource:true});
      const m=result.data?.asset;
      if(copied?.shadowVerified!==true||copied.companyId!==scope.companyId||copied.recordId!==scope.recordId||
         copied.kind!==scope.kind||copied.assetId!==scope.assetId||copied.sha256!==m?.sha256||copied.size!==m?.size)return failed();
      return result;
     }catch{return failed();}
    },
    async download(input){
     // If R2 is missing, damaged or inaccessible, the original authorization
     // and Neon bytes are used; no unverified R2 bytes are ever returned.
     try{
      const {bytes,meta}=await bridges().recoverInternal(args);
      return {status:200,bytes,headers:{'Content-Type':meta.mime,'Content-Length':String(meta.size),
       'X-Content-SHA256':meta.sha256,'Content-Disposition':'attachment; filename="auditar-media.'+ext[meta.mime]+'"'}};
     }catch{return primary.download(input);}
    }
   };
  }});
  return handle(request);
 };
}
