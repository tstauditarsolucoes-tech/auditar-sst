// Candidate: explicit, staff-authorized sharing of existing verified media.
// Do not expose private URLs, raw signatures or legacy data. The client panel
// retains its separate read-only authorization and verified download path.
import {createHash} from 'node:crypto';
const UUID='[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}';
const uuid=new RegExp('^'+UUID+'$');
const path=new RegExp('^/api/v1/companies/('+UUID+')/sync/publication-media$');
const rec=/^[A-Za-z0-9_-]{1,120}$/;
const headers={'Cache-Control':'private, no-store','X-Content-Type-Options':'nosniff'};
const fail=(status,error)=>Response.json({ok:false,error},{status,headers});
const mimes={pdf:['application/pdf'],photo:['image/jpeg','image/png','image/webp']};
export const publicationMediaPath=p=>path.test(p);
export function createPublicationMediaStage({verify,transaction,media,syncEpoch}){
 if(typeof verify!=='function'||typeof transaction!=='function'||typeof media!=='function'||typeof syncEpoch!=='string')throw Error('publication_media_configuration_required');
 return async req=>{
  const u=new URL(req.url),match=path.exec(u.pathname);
  if(!match)return null;
  if(req.method!=='POST')return fail(405,'method_not_allowed');
  if([...u.searchParams.keys()].some(k=>k!=='epoch')||u.searchParams.getAll('epoch').length!==1)return fail(400,'invalid_request');
  if(u.searchParams.get('epoch')!==syncEpoch)return fail(409,'sync_epoch_mismatch');
  const token=/^Bearer ([A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+)$/.exec(req.headers.get('authorization')??'')?.[1];
  if(!token||token.length>8192)return fail(401,'authentication_required');
  let subject;try{subject=await verify(token);}catch{return fail(401,'authentication_required');}
  if(typeof subject!=='string'||!subject.trim()||subject.length>512)return fail(401,'authentication_required');
  if(req.headers.get('content-type')?.split(';')[0].trim()!=='application/json'||!req.body)return fail(400,'invalid_request');
  let body;const reader=req.body.getReader(),chunks=[];let count=0;
  try{while(true){const {done,value}=await reader.read();if(done)break;count+=value.length;if(count>4096){await reader.cancel();return fail(413,'payload_too_large');}chunks.push(Buffer.from(value));}
   body=JSON.parse(new TextDecoder('utf-8',{fatal:true}).decode(Buffer.concat(chunks,count)));
  }catch{return fail(400,'invalid_request');}finally{reader.releaseLock();}
  if(!body||typeof body!=='object'||Array.isArray(body)||typeof body.recordId!=='string'||!rec.test(body.recordId))return fail(400,'invalid_request');
  const listing=body.action==='list', replacing=body.action==='replace';
  if(listing?Object.keys(body).length!==2:
     Object.keys(body).length!==(replacing?6:5)||!['action','inspectionId','recordId','kind','assetId'].every(k=>typeof body[k]==='string')||
     !['share','unshare','replace'].includes(body.action)||!uuid.test(body.inspectionId)||!uuid.test(body.assetId)||!Object.hasOwn(mimes,body.kind)||(replacing&&(body.kind!=='pdf'||typeof body.previousAssetId!=='string'||!uuid.test(body.previousAssetId)||body.previousAssetId===body.assetId)))return fail(400,'invalid_request');
  const company=match[1];let hash=null;
  try{
   // Reuse the private media route: actual bytes, JWT/epoch and current scope
   // must be valid before creating any client-visible link. No read for revoke.
   if(body.action==='share'||replacing){
    const p='/api/v1/companies/'+company+'/media/'+body.kind+'/'+body.recordId+'/'+body.assetId;
    const target=new URL(p,u.origin);target.searchParams.set('epoch',syncEpoch);
    const result=await media(new Request(target,{headers:{authorization:'Bearer '+token}}));
    if(result?.status===401||result?.status===403)return fail(result.status,'forbidden');
    if(result?.status!==200)return fail(503,'media_replication_pending');
    const mime=result.headers.get('content-type'),length=result.headers.get('content-length');
    hash=result.headers.get('x-content-sha256');
    if(!mimes[body.kind].includes(mime)||!/^[0-9a-f]{64}$/.test(hash??'')||!/^\d+$/.test(length??'')||Number(length)<1||Number(length)>3145728)return fail(503,'media_integrity_error');
    const bytes=Buffer.from(await result.arrayBuffer());
    const magic= mime==='application/pdf'?bytes.subarray(0,5).toString()==='%PDF-':mime==='image/jpeg'?bytes.length>=4&&bytes[0]===255&&bytes[1]===216&&bytes[2]===255:mime==='image/png'?bytes.subarray(0,8).equals(Buffer.from([137,80,78,71,13,10,26,10])):bytes.length>=12&&bytes.toString('ascii',0,4)==='RIFF'&&bytes.toString('ascii',8,12)==='WEBP';
    if(!magic||bytes.length!==Number(length)||createHash('sha256').update(bytes).digest('hex')!==hash)return fail(503,'media_integrity_error');
   }
   // A single transaction rechecks staff authorization, exact published
   // inspection source, proof of replication and sharing permissions.
   const args=[company,listing?null:body.inspectionId,body.recordId,listing?null:body.kind,listing?null:body.assetId,replacing?'replace_pdf:'+body.previousAssetId:body.action,hash];
   const r=await transaction(subject,async q=>(await q('SELECT auditar_sst.original_publication_media_v1($1::uuid,$2::uuid,$3,$4,$5::uuid,$6,$7) AS result',args)).rows[0]?.result);
   if(listing){
    if(r?.ok!==true||r.companyId!==company||r.recordId!==body.recordId||(r.inspectionId!==null&&(typeof r.inspectionId!=='string'||!uuid.test(r.inspectionId)))||
      !Array.isArray(r.items)||r.items.length>100||(r.inspectionId===null&&r.items.length))return fail(503,'media_unavailable');
    const seen=new Set(),items=[];
    for(const x of r.items){
     if(!x||typeof x.kind!=='string'||!Object.hasOwn(mimes,x.kind)||typeof x.assetId!=='string'||!uuid.test(x.assetId)||!mimes[x.kind].includes(x.mime)||
        !Number.isSafeInteger(x.size)||x.size<1||x.size>3145728||typeof x.sharedAt!=='string'||!/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{3}Z$/.test(x.sharedAt)||!Number.isFinite(Date.parse(x.sharedAt))||seen.has(x.kind+':'+x.assetId))return fail(503,'media_unavailable');
     seen.add(x.kind+':'+x.assetId);items.push({kind:x.kind,assetId:x.assetId,mime:x.mime,size:x.size,sharedAt:x.sharedAt});
    }
    return Response.json({ok:true,companyId:company,recordId:body.recordId,inspectionId:r.inspectionId,items},{headers});
   }
   if(r?.ok!==true||r.shared!==(body.action!=='unshare')||typeof r.changed!=='boolean')return fail(503,'media_unavailable');
   return Response.json({ok:true,shared:r.shared,changed:r.changed},{headers});
  }catch(e){if(e?.code==='23514'&&e?.message==='limit exceeded')return fail(409,'media_share_limit');return fail(e?.code==='42501'?403:e?.code==='P0002'?404:e?.code==='22023'?400:e?.code==='23514'?409:503,e?.code==='42501'?'forbidden':e?.code==='P0002'?'not_found':e?.code==='22023'?'invalid_request':e?.code==='23514'?'media_not_ready':'media_unavailable');}
 };
}
