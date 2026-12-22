// Client-only media stage. The original SQL owns privacy, sharing and submission.
// Successful evidence upload requires an immutable verified R2 copy. Reads
// require a verified receipt and independently rechecked original authorization.
import {createHash} from 'node:crypto';
import {createCorrectionEvidenceRouter} from '../central_neon/correction-evidence-router.mjs';
import {createExternalPhotosRouter} from '../central_neon/external-photos-router.mjs';
import {createPortalMediaRouter} from '../central_neon/portal-media-router.mjs';
import {createProductionCloudflareMediaBridges} from '../central_neon/cloudflare-r2-media-v1.mjs';
const id='([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})';
const correction=new RegExp('^/api/v1/companies/'+id+'/findings/'+id+'/correction-evidence(?:/'+id+'/(before|after))?$');
const external=new RegExp('^/api/v1/companies/'+id+'/findings/'+id+'/external-photos(?:/'+id+')?$');
const portal=new RegExp('^/api/v1/companies/'+id+'/published-inspections/'+id+'/media(?:/(photo|pdf)/'+id+')?$');
export const clientMediaIsPath=path=>!!(correction.test(path)||external.test(path)||portal.test(path));
export const clientMediaIsBinary=path=>!!(correction.exec(path)?.[3]||external.exec(path)?.[3]||portal.exec(path)?.[4]);
export const clientMediaRouteMethod=(path,method)=>clientMediaIsPath(path)?(correction.exec(path)&&!correction.exec(path)[3]&&method==='POST'?'POST':'GET'):null;
const headers={'Cache-Control':'private, no-store','X-Content-Type-Options':'nosniff'};
const fail=(status,error)=>Response.json({ok:false,error},{status,headers});
const pending=()=>fail(503,'media_replication_pending');
const sha=b=>createHash('sha256').update(b).digest('hex');
const ext={'image/jpeg':'jpg','image/png':'png','image/webp':'webp','application/pdf':'pdf'};
export function createClientPanelMedia({env,binding,verify,transaction,makeBridges=createProductionCloudflareMediaBridges}){
 if(env?.SST_CLIENT_MEDIA_STAGE!=='true')throw Error('client_media_disabled');
 const input={verify,transaction};
 const originalCorrection=createCorrectionEvidenceRouter(input),originalExternal=createExternalPhotosRouter(input),originalPortal=createPortalMediaRouter(input);
 const bridge=makeBridges({env,binding,transaction});
 return async(req,subject)=>{
  const u=new URL(req.url),c=correction.exec(u.pathname),e=external.exec(u.pathname),p=portal.exec(u.pathname);
  if(!c&&!e&&!p)return null;
  if(u.search||req.method!==clientMediaRouteMethod(u.pathname,req.method))return fail(405,'method_not_allowed');
  if(c&&!c[3]&&req.method==='POST'){
   // original route validates total body size, JPEG, privacy, idempotency.
   let savedRequest;
   try{savedRequest=req.clone();}catch{return fail(400,'invalid_evidence');}
   const response=await originalCorrection(req);
   if(!response?.ok){void savedRequest.body?.cancel().catch(()=>{});return response??pending();}
   try{
    const saved=await response.clone().json(),input=await savedRequest.json();
    const [,company,findingId]=c,correctionId=saved?.correctionId;
    if(saved.ok!==true||saved.companyId!==company||saved.findingId!==findingId||!new RegExp('^'+id+'$').test(correctionId??'')||saved.submissionStatus!=='submitted')return pending();
    for(const kind of ['after','before']){
     if(kind==='before'&&input.before===undefined)continue;
     const bytes=Buffer.from(input[kind],'base64');
     const copy=await bridge.internalMedia({subject,company,findingId,correctionId,kind,confirmedNewDataSource:true});
     if(copy?.shadowVerified!==true||copy.companyId!==company||copy.findingId!==findingId||copy.correctionId!==correctionId||copy.kind!==kind||copy.sha256!==sha(bytes)||copy.size!==bytes.length)return pending();
    }
    return response;
   }catch{return pending();}
  }
  // List only through the original authorization and publication rules.
  if(c&&!c[3])return originalCorrection(req);
  if(e&&!e[3])return originalExternal(req);
  if(p&&!p[4])return originalPortal(req);
  if(req.body!==null)return fail(400,'unexpected_body');
  try{
   const company=(c??e??p)[1];
   const r=c?await bridge.recoverCorrection({subject,company,findingId:c[2],correctionId:c[3],kind:c[4]}):
     e?await bridge.recoverExternalPhoto({subject,company,findingId:e[2],assetId:e[3]}):
     await bridge.recoverPortal({subject,company,inspectionId:p[2],kind:p[3],assetId:p[4]});
   const {meta,bytes}=r,expected=c?{companyId:company,findingId:c[2],correctionId:c[3],kind:c[4]}:e?{companyId:company,findingId:e[2],assetId:e[3]}:{companyId:company,inspectionId:p[2],kind:p[3],assetId:p[4]};
   if(!Object.entries(expected).every(([k,v])=>meta?.[k]===v)||!Buffer.isBuffer(bytes)||!ext[meta.mime]||bytes.length!==meta.size||sha(bytes)!==meta.sha256||bytes.length<1||bytes.length>(p?3145728:524288)||(!p&&meta.mime!=='image/jpeg'))return pending();
   return new Response(bytes,{status:200,headers:{...headers,'Content-Type':p?meta.mime:'application/octet-stream','Content-Length':String(bytes.length),'X-Content-SHA256':meta.sha256,'Content-Disposition':'attachment; filename="'+(p?'auditar-evidencia.'+ext[meta.mime]:c?'evidencia-adequacao.jpg':'evidencia-relatorio.jpg')+'"'}});
  }catch(e){return e?.code==='42501'?fail(403,'forbidden'):e?.code==='P0002'?fail(404,'not_found'):pending();}
 };
}
