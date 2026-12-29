// Explicitly gated candidate. Only new inspection media; never Ronda.
// SST_R2_PRIMARY_INTERNAL_QA: homologation only, the synthetic company only.
// SST_R2_PRIMARY_COMPANIES: the app's own target and bucket; the database list
// (r2_primary_companies_v1) decides which companies, so this code has no company.
// The database receives metadata only, then the private object is verified
// before it is acknowledged. Reservation is durable and retries are immutable.
import {validScope,validContent,MAX_MEDIA_BYTES} from './private-media.mjs';
const COMPANY='edc46cd9-3b25-4b80-9a01-21218d7def89';
const BUCKET='auditar-sst-qa-media';
const SQL='SELECT auditar_sst.r2_primary_internal_v1($1::uuid,$2,$3,$4::uuid,$5,$6,$7::integer,$8) AS result';
const ENABLED_SQL='SELECT auditar_sst.r2_primary_enabled_v1($1::uuid) AS enabled';
const TARGET_BUCKETS=new Set(['auditar-sst-qa-media','auditar-sst-prod-media']);
export function r2PrimaryMode(env){
 const qa=env?.SST_R2_PRIMARY_INTERNAL_QA==='true',companies=env?.SST_R2_PRIMARY_COMPANIES==='true';
 if(qa&&companies)throw Error('R2 primary internal candidate ambiguous');
 return companies?'companies':qa?'qa':null;
}
// Which uploads take the primary path. Any doubt keeps the original path, which never loses bytes.
export function createR2PrimaryRouting({env,transaction}){
 const mode=r2PrimaryMode(env);
 if(mode==='qa')return async(_subject,company)=>company===COMPANY;
 if(mode!=='companies'||typeof transaction!=='function')return async()=>false;
 return async(subject,company)=>{
  try{return (await transaction(subject,async q=>(await q(ENABLED_SQL,[company])).rows?.[0]?.enabled))===true;}
  catch{return false;}
 };
}
const headers={'Cache-Control':'private, no-store','X-Content-Type-Options':'nosniff'};
const fail=(status,error)=>({status,data:{ok:false,error},headers});
export function createR2PrimaryInternalUpload({env,transaction,storage,target}){
 const mode=r2PrimaryMode(env);
 const qaReady=mode==='qa'&&env.FLY_APP_NAME==='auditar-sst-qa'&&
    env.SST_ENVIRONMENT==='homologacao'&&env.NEON_BRANCH_ID==='br-snowy-lab-besdjf1f'&&
    env.SST_SYNC_EPOCH==='sst-homologacao-fly-20261223';
 const companiesReady=mode==='companies'&&typeof target?.app==='string'&&env.FLY_APP_NAME===target.app&&
    env.SST_ENVIRONMENT===target.environment&&env.NEON_BRANCH_ID===target.branch&&
    env.SST_SYNC_EPOCH===target.epoch&&TARGET_BUCKETS.has(target.r2?.bucket);
 if(!(qaReady||companiesReady)||typeof transaction!=='function'||
    typeof storage?.put!=='function'||typeof storage?.get!=='function')
  throw Error('R2 primary internal candidate disabled');
 const bucket=companiesReady?target.r2.bucket:BUCKET;
 return async ({subject,scope,mime,bytes,checksum}={},legacyUpload)=>{
  if(!validScope(scope)||scope.recordId.startsWith('ronda-'))return fail(400,'invalid_scope');
  if((qaReady&&scope.companyId!==COMPANY)||typeof subject!=='string'||!subject.trim()||subject.length>512)return fail(403,'forbidden');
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
   try{await storage.put({bucket,key,body:data,contentType:mime,ifNoneMatch:'*'});}
   catch(e){if(e?.$metadata?.httpStatusCode!==412)throw e;}
   const retrieved=await storage.get({bucket,key,maxBytes:data.length,expectedContentType:mime});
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
