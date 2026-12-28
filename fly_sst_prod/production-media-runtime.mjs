// Production-only composition of the original private media protocol.
// Neon keeps original rows/bytes and receipts; R2 is a verified private copy.
// No new feature, no public URL, and no success until the durable copy exists.
import {createPrivateMediaRoute} from '../central_neon/private-media-route.mjs';
import {postgresPrivateMedia,postgresRondaPhoto} from '../central_neon/private-media-postgres.mjs';
import {createR2BridgeStorage} from '../central_neon/cloudflare-r2-media-v1.mjs';
import {createR2PrimaryInternalUpload,isPrimaryInternalQaCompany} from '../central_neon/r2-primary-internal-v1.mjs';
import {targetMediaBridges} from './media-bridges.mjs';
import {productionConfig,EPOCH} from './config.mjs';
const UUID='[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}';
const PATH=new RegExp('^/api/v1/companies/'+UUID+'/media/(photo|signature|pdf)/([A-Za-z0-9_-]{1,120})/'+UUID+'$');
export const isOriginalMediaPath=path=>PATH.test(path);
const denied=()=>({status:403,data:{ok:false,error:'forbidden'}});
const fail=()=>({status:503,data:{ok:false,error:'media_replication_pending'},headers:{'Cache-Control':'private, no-store'}});
const ext={'image/jpeg':'jpg','image/png':'png','image/webp':'webp','application/pdf':'pdf'};
export function createProductionMediaRoute({env,verify,transaction,binding,makePrimary=postgresPrivateMedia,makeRonda=postgresRondaPhoto,makeBridges=targetMediaBridges}){
 productionConfig(env);
 if(env.SST_MEDIA_PRIVATE_CANDIDATE!=='true'&&env.SST_MEDIA_STAGE!=='true')throw Error('production_media_disabled');
 const bridge=makeBridges({env,transaction,binding});
 const candidate=env.SST_R2_PRIMARY_INTERNAL_QA==='true'?createR2PrimaryInternalUpload({env,transaction,storage:createR2BridgeStorage(binding,'auditar-sst-qa-media')}):null;
 return createPrivateMediaRoute({verify,syncEpoch:EPOCH,serviceFor:({subject,scope})=>{
  const ronda=scope.recordId.startsWith('ronda-');
  if(ronda&&!(scope.kind==='photo'&&new RegExp('^ronda-'+UUID+'$').test(scope.recordId)))return {upload:denied,download:denied};
  const primary=(ronda?makeRonda:makePrimary)({subject,scope,transaction});
  const args={subject,company:scope.companyId,recordId:scope.recordId,kind:scope.kind,assetId:scope.assetId};
  const same=m=>m&&m.companyId===scope.companyId&&m.recordId===scope.recordId&&m.kind===scope.kind&&m.assetId===scope.assetId;
  async function legacyUpload(input){
    const result=await primary.upload(input);
    if(result.status!==200&&result.status!==201)return result;
    try{
     const copy=await (ronda?bridge.rondaPhoto:bridge.internalMedia)({...args,confirmedNewDataSource:true});
     const a=result.data?.asset;
     if(!same(copy)||copy.shadowVerified!==true||copy.sha256!==a?.sha256||copy.size!==a?.size)return fail();
     return result;
    }catch{return fail();}
  }
  return {
   async upload(input){
    if(candidate&&!ronda&&isPrimaryInternalQaCompany(scope.companyId))return candidate(input,legacyUpload);
    return legacyUpload(input);
   },
   async download(){
    try{
     const {bytes,meta}=await (ronda?bridge.recoverRonda:bridge.recoverInternal)(args);
     if(!same(meta)||!ext[meta.mime]||!Buffer.isBuffer(bytes)||bytes.length!==meta.size)return fail();
     return {status:200,bytes,headers:{'Content-Type':meta.mime,'Content-Length':String(meta.size),
       'X-Content-SHA256':meta.sha256,'Content-Disposition':'attachment; filename="auditar-media.'+ext[meta.mime]+'"'}};
    }catch(e){return e?.code==='42501'?denied():fail();}
   }
  };
 }});
}
