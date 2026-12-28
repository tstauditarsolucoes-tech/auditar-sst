// Explicitly gated QA candidate. Only new inspection media; never Ronda.
// The database receives metadata only, then the private object is verified
// before it is acknowledged. Reservation is durable and retries are immutable.
import {validScope,validContent,MAX_MEDIA_BYTES} from './private-media.mjs';
const COMPANY='edc46cd9-3b25-4b80-9a01-21218d7def89';
const BUCKET='auditar-sst-qa-media';
const SQL='SELECT auditar_sst.r2_primary_internal_v1($1::uuid,$2,$3,$4::uuid,$5,$6,$7::integer,$8) AS result';
const headers={'Cache-Control':'private, no-store','X-Content-Type-Options':'nosniff'};
const fail=(status,error)=>({status,data:{ok:false,error},headers});
export function createR2PrimaryInternalUpload({env,transaction,storage}){
 if(env?.SST_R2_PRIMARY_INTERNAL_QA!=='true'||env.FLY_APP_NAME!=='auditar-sst-qa'||
    env.SST_ENVIRONMENT!=='homologacao'||env.NEON_BRANCH_ID!=='br-snowy-lab-besdjf1f'||
    env.SST_SYNC_EPOCH!=='sst-homologacao-fly-20261223'||typeof transaction!=='function'||
    typeof storage?.put!=='function'||typeof storage?.get!=='function')
  throw Error('R2 primary internal candidate disabled');
 return async ({subject,scope,mime,bytes,checksum}={},legacyUpload)=>{
  if(!validScope(scope)||scope.recordId.startsWith('ronda-'))return fail(400,'invalid_scope');
  if(scope.companyId!==COMPANY||typeof subject!=='string'||!subject.trim()||subject.length>512)return fail(403,'forbidden');
  const s={...scope};
  if(!Buffer.isBuffer(bytes)||bytes.length>MAX_MEDIA_BYTES)return fail(413,'invalid_size');
  const data=Buffer.from(bytes);
  if(!validContent(s.kind,mime,data,checksum))return fail(400,'invalid_media');
  const asset={companyId:s.companyId,recordId:s.recordId,kind:s.kind,assetId:s.assetId,mime,size:data.length,sha256:checksum};
  const key='companies/'+s.companyId+'/inspections/'+s.recordId+'/'+s.kind+'/'+s.assetId+'/'+checksum;
  const run=mode=>transaction(subject,async q=>(await q(SQL,[s.companyId,s.recordId,s.kind,s.assetId,mime,checksum,data.length,mode])).rows?.[0]?.result);
  const check=m=>{
   if(m?.ok!==true||!Object.keys(asset).every(k=>m[k]===asset[k])||m.objectKey!==key||
      (m.legacy!==true&&(m.legacy!==false||m.provider!=='cloudflare-r2'||m.reserved!==true||typeof m.verified!=='boolean')))
    throw Error('invalid primary receipt');
   return m;
  };
  let phase='reserve';
  try{
   const reservation=check(await run('reserve'));
   if(reservation.legacy===true){
    // Explicit fallback only for already existing, identical legacy bytes.
    // No fallback after a metadata-only reservation.
    if(typeof legacyUpload!=='function')return fail(503,'media_unavailable');
    return await legacyUpload({subject,scope:s,mime,bytes:data,checksum});
   }
   if(typeof reservation.created!=='boolean')throw Error('invalid primary reservation');
   phase='object';
   try{await storage.put({bucket:BUCKET,key,body:data,contentType:mime,ifNoneMatch:'*'});}
   catch(e){if(e?.$metadata?.httpStatusCode!==412)throw e;}
   const retrieved=await storage.get({bucket:BUCKET,key,maxBytes:data.length,expectedContentType:mime});
   if(!Buffer.isBuffer(retrieved)||!data.equals(retrieved)||!validContent(s.kind,mime,retrieved,checksum))
    throw Error('primary object integrity failure');
   phase='verified';
   const done=check(await run('record_verified'));
   if(done.legacy!==false||done.verified!==true)throw Error('primary verification failed');
   return {status:reservation.created?201:200,data:{ok:true,asset},headers};
  }catch(e){
   if(phase!=='object'&&e?.code==='42501')return fail(403,'forbidden');
   if(phase==='reserve'&&e?.code==='23505')return fail(409,'asset_conflict');
   if(phase==='reserve'&&e?.code==='54000')return fail(413,'media_quota_exceeded');
   if(phase==='reserve'&&e?.code==='22023')return fail(400,'invalid_media');
   return fail(503,'media_replication_pending');
  }
 };
}
export const isPrimaryInternalQaCompany=company=>company===COMPANY;
