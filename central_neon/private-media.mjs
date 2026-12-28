// Auditar SST: private media contract for the new central, not a deployed route.
// The caller MUST verify the JWT and supply authoritative record-level access
// and a private immutable storage adapter. No signed or public URLs returned.
import { createHash, timingSafeEqual } from 'node:crypto';
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const id=/^[A-Za-z0-9_-]{1,120}$/;
const digest=/^[0-9a-f]{64}$/;
const types=Object.freeze({
 photo:['image/jpeg','image/png','image/webp'],
 signature:['image/png','image/jpeg'],
 pdf:['application/pdf'],
});
export const MAX_MEDIA_BYTES=3*1024*1024;
const sha=bytes=>createHash('sha256').update(bytes).digest('hex');
const err=(status,code)=>({status,data:{ok:false,error:code},headers:{'Cache-Control':'no-store'}});
const headers={'Cache-Control':'private, no-store','X-Content-Type-Options':'nosniff'};
export function validScope(s){
 return s&&typeof s.companyId==='string'&&uuid.test(s.companyId)&&
  typeof s.recordId==='string'&&id.test(s.recordId)&&
  typeof s.assetId==='string'&&uuid.test(s.assetId)&&
  typeof s.kind==='string'&&Object.hasOwn(types,s.kind);
}
function signature(bytes,mime){
 if(mime==='image/jpeg')return bytes.length>=4&&bytes[0]===255&&bytes[1]===216&&bytes[2]===255;
 if(mime==='image/png')return bytes.length>=8&&bytes.subarray(0,8).equals(Buffer.from([137,80,78,71,13,10,26,10]));
 if(mime==='image/webp')return bytes.length>=12&&bytes.toString('ascii',0,4)==='RIFF'&&bytes.toString('ascii',8,12)==='WEBP';
 if(mime==='application/pdf')return bytes.length>=5&&bytes.toString('ascii',0,5)==='%PDF-';
 return false;
}
export function validContent(kind,mime,bytes,expectedSha){
 return types[kind].includes(mime)&&Buffer.isBuffer(bytes)&&bytes.length>0&&
  bytes.length<=MAX_MEDIA_BYTES&&typeof expectedSha==='string'&&digest.test(expectedSha)&&
  signature(bytes,mime)&&timingSafeEqual(Buffer.from(sha(bytes),'hex'),Buffer.from(expectedSha,'hex'));
}
function keyFor(s){return 'sst-media-v1/'+sha(JSON.stringify([s.companyId,s.recordId,s.kind,s.assetId]));}
function metadata(s,mime,bytes,checksum){
 return {companyId:s.companyId,recordId:s.recordId,kind:s.kind,assetId:s.assetId,
  mime,size:bytes.length,sha256:checksum};
}
function validStored(s,row){
 if(!row||!row.meta)return false;
 const m=row.meta;
 return m.companyId===s.companyId&&m.recordId===s.recordId&&m.assetId===s.assetId&&
  m.kind===s.kind&&m.size===row.bytes?.length&&validContent(s.kind,m.mime,row.bytes,m.sha256);
}
export function privateMediaService({authorize,storage}){
 if(typeof authorize!=='function'||typeof storage?.putIfAbsent!=='function'||typeof storage?.get!=='function')
  throw new TypeError('private media dependencies required');
 // authorize({subject,companyId,recordId,kind,assetId,action}) must independently
 // validate active membership and target record ownership. Literal true only.
 async function allowed(subject,s,action){
  if(typeof subject!=='string'||!subject.trim()||subject.length>512)return false;
  return await authorize({subject,companyId:s.companyId,recordId:s.recordId,
   kind:s.kind,assetId:s.assetId,action})===true;
 }
 return {
  async upload({subject,scope,mime,bytes,checksum}={}){
   if(!validScope(scope))return err(400,'invalid_scope');
   // Freeze values before asynchronous authorization.
   const s={...scope};
   if(!Buffer.isBuffer(bytes)||bytes.length>MAX_MEDIA_BYTES)return err(413,'invalid_size');
   const data=Buffer.from(bytes);
   try{
    if(!await allowed(subject,s,'write'))return err(403,'forbidden');
    if(!validContent(s.kind,mime,data,checksum))return err(400,'invalid_media');
    const meta=metadata(s,mime,data,checksum);
    const key=keyFor(s);
    // Adapter contract: atomic create-if-absent, no overwrite, private storage.
    const result=await storage.putIfAbsent(key,{meta,bytes:data});
    if(result!=='created'&&result!=='exists')return err(503,'storage_unavailable');
    if(result==='exists'){
     const old=await storage.get(key);
     if(!validStored(s,old))return err(503,'storage_integrity_error');
     if(old.meta.sha256!==checksum||old.meta.mime!==mime)return err(409,'asset_conflict');
    }
    return {status:result==='created'?201:200,data:{ok:true,asset:meta},headers};
   }catch{return err(503,'media_unavailable');}
  },
  async download({subject,scope}={}){
   if(!validScope(scope))return err(400,'invalid_scope');
   const s={...scope};
   try{
    if(!await allowed(subject,s,'read'))return err(403,'forbidden');
    const row=await storage.get(keyFor(s));
    if(row==null)return err(404,'asset_not_found');
    if(!validStored(s,row))return err(503,'storage_integrity_error');
    return {status:200,bytes:Buffer.from(row.bytes),headers:{...headers,
     'Content-Type':row.meta.mime,'Content-Length':String(row.meta.size),
     'X-Content-SHA256':row.meta.sha256,
     'Content-Disposition':'attachment; filename="auditar-media.'+({
      'image/jpeg':'jpg','image/png':'png','image/webp':'webp','application/pdf':'pdf'
     })[row.meta.mime]+'"'}};
   }catch{return err(503,'media_unavailable');}
  }
 };
}
