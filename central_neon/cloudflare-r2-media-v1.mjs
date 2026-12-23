// Private storage adapter for existing authorized Neon media bridges.
// Preserve the QA default and require an explicit production constructor.
import {createHash} from 'node:crypto';
import {Buffer} from 'node:buffer';
import {createExternalPhotoObjectBridge} from './external-photo-object-bridge-v1.mjs';
import {createExternalReportObjectBridge} from './external-report-object-bridge-v1.mjs';
import {createInternalMediaObjectBridge} from './internal-correction-media-object-bridge-v1.mjs';
const QA_BUCKET='auditar-sst-homologacao',PROD_BUCKET='auditar-sst-prod-media',FLY_QA_BUCKET='auditar-sst-qa-media',MAX=3*1024*1024;
const u='[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}',h='([0-9a-f]{64})';
const patterns=[
 [new RegExp('^companies/'+u+'/ronda/ronda-'+u+'/photo/'+u+'/'+h+'$'),['image/jpeg','image/png']],
 [new RegExp('^companies/'+u+'/external-reports/'+u+'/'+h+'\\.pdf$'),['application/pdf']],
 [new RegExp('^companies/'+u+'/findings/'+u+'/external-photos/'+u+'/'+h+'\\.jpg$'),['image/jpeg']],
 [new RegExp('^companies/'+u+'/findings/'+u+'/corrections/'+u+'/(?:before|after)/'+h+'\\.jpg$'),['image/jpeg']],
 [new RegExp('^companies/'+u+'/inspections/[A-Za-z0-9_-]{1,120}/pdf/'+u+'/'+h+'$'),['application/pdf']],
 [new RegExp('^companies/'+u+'/inspections/[A-Za-z0-9_-]{1,120}/photo/'+u+'/'+h+'$'),['image/jpeg','image/png','image/webp']],
 [new RegExp('^companies/'+u+'/inspections/[A-Za-z0-9_-]{1,120}/signature/'+u+'/'+h+'$'),['image/jpeg','image/png']]
];
const digest=b=>createHash('sha256').update(b).digest('hex');
function scope(bucket,key,bucketName){
 if(bucket!==bucketName||typeof key!=='string')throw Error('invalid R2 scope');
 for(const [p,types] of patterns){const m=p.exec(key);if(m)return {hash:m[1],types};}
 throw Error('invalid R2 scope');
}
function size(n){if(!Number.isSafeInteger(n)||n<1||n>MAX)throw Error('invalid R2 size');}
export function createR2BridgeStorage(binding,bucketName=QA_BUCKET){
 if(![QA_BUCKET,PROD_BUCKET,FLY_QA_BUCKET].includes(bucketName))throw Error('invalid R2 bucket');
 if(typeof binding?.put!=='function'||typeof binding?.get!=='function')throw Error('R2 binding unavailable');
 return Object.freeze({
  async put({bucket,key,body,contentType,ifNoneMatch}){
   const s=scope(bucket,key,bucketName);
   if(!Buffer.isBuffer(body)||!s.types.includes(contentType)||ifNoneMatch!=='*')throw Error('invalid R2 write');
   size(body.length);
   if(digest(body)!==s.hash)throw Error('R2 hash mismatch');
   const result=await binding.put(key,body,{onlyIf:new Headers({'If-None-Match':'*'}),httpMetadata:{contentType,cacheControl:'private, no-store'}});
   if(result===null){const e=Error('object already exists');e.$metadata={httpStatusCode:412};throw e;}
   if(result?.key!==key||result.size!==body.length)throw Error('invalid R2 acknowledgement');
  },
  async get({bucket,key,maxBytes,expectedContentType}){
   const s=scope(bucket,key,bucketName);size(maxBytes);
   if(expectedContentType!==undefined&&!s.types.includes(expectedContentType))throw Error('invalid expected R2 content type');
   const obj=await binding.get(key);
   if(!obj||obj.key!==key||obj.size!==maxBytes||!s.types.includes(obj.httpMetadata?.contentType)||(expectedContentType!==undefined&&obj.httpMetadata?.contentType!==expectedContentType)||typeof obj.arrayBuffer!=='function'){
    if(obj?.body)try{await obj.body.cancel();}catch{}
    throw Error('invalid R2 object metadata');
   }
   const bytes=Buffer.from(await obj.arrayBuffer());
   if(bytes.length!==maxBytes||digest(bytes)!==s.hash)throw Error('R2 integrity failure');
   return bytes;
  }
 });
}
// Restrict all manifest/reservation writes to the separate R2 registry.
// The original source queries still execute unchanged under the verified subject.
const receiptSql='SELECT auditar_sst.r2_shadow_receipt_v1($1::uuid,$2,$3,$4::uuid,$5::uuid,$6,$7,$8,$9::integer) AS result';
function r2ReceiptTransaction(transaction){
 return (subject,run)=>transaction(subject,async q=>run(async(sql,args)=>{
  let mapped;
  switch(sql){
   case 'SELECT auditar_sst.external_report_object_v1($1::uuid,$2::uuid,$3,$4,$5::integer) AS result':
    mapped=[args[0],'report',null,args[1],null,null,args[2],args[3],args[4]];break;
   case 'SELECT auditar_sst.reserve_external_report_object_v1($1::uuid,$2::uuid,$3,$4::integer) AS result':
    mapped=[args[0],'report',null,args[1],null,null,'reserve',args[2],args[3]];break;
   case 'SELECT auditar_sst.external_photo_object_v1($1::uuid,$2::uuid,$3::uuid,$4,$5,$6::integer) AS result':
    mapped=[args[0],'photo',null,args[2],args[1],null,args[3],args[4],args[5]];break;
   case 'SELECT auditar_sst.internal_media_object_v1($1::uuid,$2,$3,$4::uuid,$5,$6,$7::integer) AS result':
    mapped=[args[0],'internal',args[1],args[3],null,args[2],args[4],args[5],args[6]];break;
   case 'SELECT auditar_sst.correction_media_object_v1($1::uuid,$2::uuid,$3::uuid,$4,$5,$6,$7::integer) AS result':
    mapped=[args[0],'correction',null,args[2],args[1],args[3],args[4],args[5],args[6]];break;
   case 'SELECT auditar_sst.external_report_v1($1::uuid,$2::uuid,$3,$4::jsonb) AS result':
   case 'SELECT auditar_sst.external_finding_photo_v1($1::uuid,$2::uuid,$3::uuid,$4,$5::jsonb) AS result':
   case 'SELECT auditar_sst.finding_correction_evidence_v1($1::uuid,$2::uuid,$3,$4::jsonb) AS result':
   case 'SELECT auditar_sst.private_media_get_v1($1::uuid,$2,$3,$4::uuid) AS result':
    return q(sql,args);
   default:throw Error('unexpected R2 bridge SQL');
  }
  const result=await q(receiptSql,mapped);
  if(result?.rows?.[0]?.result?.provider!=='cloudflare-r2')throw Error('R2 receipt provider mismatch');
  return result;
 }));
}
// Recovery requires a verified receipt, current authorization and exact record scope.
function createInternalRecovery({transaction,storage,bucketName}){
 const uuid=new RegExp('^'+u+'$');
 return async ({subject,company,recordId,kind,assetId})=>{
  if(typeof subject!=='string'||!subject.trim()||subject.length>512||!uuid.test(company??'')||
     !/^[A-Za-z0-9_-]{1,120}$/.test(recordId??'')||!uuid.test(assetId??'')||
     !['photo','pdf','signature'].includes(kind))throw Error('invalid recovery scope');
  const manifest=()=>transaction(subject,async q=>(await q(receiptSql,[company,'internal',recordId,assetId,null,kind,'metadata',null,null])).rows?.[0]?.result);
  const check=m=>{
   if(m?.ok!==true||m.provider!=='cloudflare-r2'||m.verified!==true||m.reserved!==true||
      m.companyId!==company||m.recordId!==recordId||m.kind!==kind||m.assetId!==assetId||
      !/^[0-9a-f]{64}$/.test(m.sha256??''))throw Error('invalid recovery receipt');
   size(m.size);
   const key='companies/'+company+'/inspections/'+recordId+'/'+kind+'/'+assetId+'/'+m.sha256;
   if(m.objectKey!==key||!scope(bucketName,key,bucketName).types.includes(m.mime))throw Error('invalid recovery metadata');
   return key;
  };
  const first=await manifest(),key=check(first);
  const bytes=await storage.get({bucket:bucketName,key,maxBytes:first.size,expectedContentType:first.mime});
  const last=await manifest();
  if(check(last)!==key||last.size!==first.size||last.mime!==first.mime)throw Error('recovery authorization or metadata changed');
  return {bytes,meta:{companyId:company,recordId,kind,assetId,mime:first.mime,size:first.size,sha256:first.sha256}};
 };
}
// Shared recovery for previously verified R2 objects, scoped to authorized records.
function createFamilyRecovery({transaction,storage,family,bucketName}){
 const uuid=new RegExp('^'+u+'$');
 return async ({subject,company,recordId,kind,assetId,findingId,reportId,correctionId,inspectionId})=>{
  if(typeof subject!=='string'||!subject.trim()||subject.length>512||!uuid.test(company??''))throw Error('invalid recovery scope');
  let params,expected,keyFor,allowed;
  if(family==='ronda'){
   if(!new RegExp('^ronda-'+u+'$').test(recordId??'')||kind!=='photo'||!uuid.test(assetId??''))throw Error('invalid Ronda scope');
   params=[company,family,recordId,assetId,null,kind];expected={companyId:company,recordId,kind,assetId};
   keyFor=h=>'companies/'+company+'/ronda/'+recordId+'/photo/'+assetId+'/'+h;allowed=['image/jpeg','image/png'];
  }else if(family==='report'){
   if(!uuid.test(reportId??''))throw Error('invalid report scope');
   params=[company,family,null,reportId,null,null];expected={companyId:company,reportId};
   keyFor=h=>'companies/'+company+'/external-reports/'+reportId+'/'+h+'.pdf';allowed=['application/pdf'];
  }else if(family==='photo'){
   if(!uuid.test(findingId??'')||!uuid.test(assetId??''))throw Error('invalid photo scope');
   params=[company,family,null,assetId,findingId,null];expected={companyId:company,findingId,assetId};
   keyFor=h=>'companies/'+company+'/findings/'+findingId+'/external-photos/'+assetId+'/'+h+'.jpg';allowed=['image/jpeg'];
  }else if(family==='correction'){
   if(!uuid.test(findingId??'')||!uuid.test(correctionId??'')||!['before','after'].includes(kind))throw Error('invalid correction scope');
   params=[company,family,null,correctionId,findingId,kind];expected={companyId:company,findingId,correctionId,kind};
   keyFor=h=>'companies/'+company+'/findings/'+findingId+'/corrections/'+correctionId+'/'+kind+'/'+h+'.jpg';allowed=['image/jpeg'];
  }else if(family==='portal'){
   if(!uuid.test(inspectionId??'')||!uuid.test(assetId??'')||!['photo','pdf'].includes(kind))throw Error('invalid portal scope');
   params=[company,family,inspectionId,assetId,null,kind];expected={companyId:company,inspectionId,assetId,kind};
   keyFor=(h,m)=>{
    if(!/^[A-Za-z0-9_-]{1,120}$/.test(m.recordId??''))throw Error('invalid portal source');
    return 'companies/'+company+'/inspections/'+m.recordId+'/'+kind+'/'+assetId+'/'+h;
   };allowed=kind==='pdf'?['application/pdf']:['image/jpeg','image/png','image/webp'];
  }else throw Error('invalid recovery family');
  const manifest=()=>transaction(subject,async q=>(await q(receiptSql,[...params,'recover',null,null])).rows?.[0]?.result);
  const check=m=>{
   if(m?.ok!==true||m.provider!=='cloudflare-r2'||m.verified!==true||m.reserved!==true||
      !Object.entries(expected).every(([k,v])=>m[k]===v)||!/^[0-9a-f]{64}$/.test(m.sha256??''))throw Error('invalid recovery receipt');
   size(m.size);
   const key=keyFor(m.sha256,m),mime=m.mime??(allowed.length===1?allowed[0]:null);
   if(m.objectKey!==key||!allowed.includes(mime)||!scope(bucketName,key,bucketName).types.includes(mime))throw Error('invalid recovery metadata');
   return {key,mime,size:m.size,sha256:m.sha256};
  };
  const first=check(await manifest());
  const bytes=await storage.get({bucket:bucketName,key:first.key,maxBytes:first.size,expectedContentType:first.mime});
  const last=check(await manifest());
  if(Object.keys(first).some(k=>first[k]!==last[k]))throw Error('recovery authorization or metadata changed');
  return {bytes,meta:{...expected,mime:first.mime,size:first.size,sha256:first.sha256}};
 };
}
function createRondaCopy({transaction,storage,bucketName}){
 const uuid=new RegExp('^'+u+'$');
 return async ({subject,company,recordId,kind,assetId,confirmedNewDataSource})=>{
  if(confirmedNewDataSource!==true||typeof subject!=='string'||!subject.trim()||subject.length>512||
     !uuid.test(company??'')||!new RegExp('^ronda-'+u+'$').test(recordId??'')||kind!=='photo'||!uuid.test(assetId??''))throw Error('invalid Ronda scope');
  const params=[company,'ronda',recordId,assetId,null,kind];
  const run=(sql,args)=>transaction(subject,async q=>(await q(sql,args)).rows?.[0]?.result);
  const manifest=(mode,h=null,n=null)=>run(receiptSql,[...params,mode,h,n]);
  const m=await manifest('metadata'),expected={companyId:company,recordId,kind,assetId};
  const key='companies/'+company+'/ronda/'+recordId+'/photo/'+assetId+'/'+m?.sha256;
  const same=x=>x?.ok===true&&x.provider==='cloudflare-r2'&&Object.entries(expected).every(([k,v])=>x[k]===v)&&x.objectKey===key&&x.sha256===m.sha256&&x.size===m.size&&x.mime===m.mime;
  if(!same(m)||!/^[0-9a-f]{64}$/.test(m.sha256)||!['image/jpeg','image/png'].includes(m.mime))throw Error('invalid Ronda receipt');
  size(m.size);
  const f=await run('SELECT auditar_sst.ronda_photo_get_v1($1::uuid,$2,$3::uuid) AS result',[company,recordId,assetId]);
  if(!f?.meta||!Object.entries(expected).every(([k,v])=>f.meta[k]===v)||f.meta.sha256!==m.sha256||f.meta.mime!==m.mime||f.meta.size!==m.size||
     typeof f.base64!=='string'||f.base64.length>Math.ceil(m.size/3)*4+Math.ceil(m.size/57)+4)throw Error('invalid Ronda source');
  const encoded=f.base64.replace(/\n/g,''),bytes=Buffer.from(encoded,'base64');
  const magic=m.mime==='image/png'?bytes.subarray(0,8).equals(Buffer.from([137,80,78,71,13,10,26,10])):bytes[0]===255&&bytes[1]===216&&bytes[2]===255&&bytes.at(-2)===255&&bytes.at(-1)===217;
  if(!magic||bytes.length!==m.size||bytes.toString('base64')!==encoded||digest(bytes)!==m.sha256)throw Error('Ronda source integrity failure');
  const reservation=await manifest('reserve',m.sha256,m.size);
  if(!same(reservation)||reservation.reserved!==true)throw Error('Ronda reservation failed');
  try{await storage.put({bucket:bucketName,key,body:bytes,contentType:m.mime,ifNoneMatch:'*'});}catch(e){if(e?.$metadata?.httpStatusCode!==412)throw e;}
  await storage.get({bucket:bucketName,key,maxBytes:m.size,expectedContentType:m.mime});
  const final=await manifest('record_verified',m.sha256,m.size);
  if(!same(final)||final.verified!==true)throw Error('Ronda verification failed');
  return {ok:true,...expected,sha256:m.sha256,size:m.size,shadowVerified:true};
 };
}
// No HTTP routes are opened here. Reuse verified-subject SQL transactions.
export function createCloudflareMediaBridges({env,transaction}){
 if(env?.SST_ENVIRONMENT!=='homologacao'||env.SST_R2_SHADOW_ENABLED!=='true'||env.SST_R2_PROVIDER_RECEIPTS_QA!=='true'||typeof transaction!=='function')throw Error('R2 shadow disabled');
 return compose({binding:env.SST_MEDIA,transaction,bucketName:QA_BUCKET});
}
// Production and QA never share a physical bucket or credentials. The
// host must provide a production-only binding; receipt checks remain identical.
export function createProductionCloudflareMediaBridges({env,transaction,binding}){
 if(env?.FLY_APP_NAME!=='auditar-sst-prod'||env.SST_ENVIRONMENT!=='producao'||env.NEON_BRANCH_ID!=='br-solitary-poetry-be269aeb'||env.SST_SYNC_EPOCH!=='sst-producao-limpa-20261222'||typeof transaction!=='function')throw Error('production R2 disabled');
 return compose({binding,transaction,bucketName:PROD_BUCKET});
}
// Fly homologation of the same server: pinned QA app, isolated verification
// branch, homologation epoch and QA bucket. Never production settings.
export function createFlyHomologationCloudflareMediaBridges({env,transaction,binding}){
 if(env?.FLY_APP_NAME!=='auditar-sst-qa'||env.SST_ENVIRONMENT!=='homologacao'||env.NEON_BRANCH_ID!=='br-snowy-lab-besdjf1f'||env.SST_SYNC_EPOCH!=='sst-homologacao-fly-20261223'||typeof transaction!=='function')throw Error('homologation R2 disabled');
 return compose({binding,transaction,bucketName:FLY_QA_BUCKET});
}
function compose({binding,transaction,bucketName}){
 const storage=createR2BridgeStorage(binding,bucketName);
 const recoverInternal=createInternalRecovery({transaction,storage,bucketName});
 const rondaPhoto=createRondaCopy({transaction,storage,bucketName});
 const recoverRonda=createFamilyRecovery({transaction,storage,bucketName,family:'ronda'});
 const recoverExternalReport=createFamilyRecovery({transaction,storage,bucketName,family:'report'});
 const recoverExternalPhoto=createFamilyRecovery({transaction,storage,bucketName,family:'photo'});
 const recoverCorrection=createFamilyRecovery({transaction,storage,bucketName,family:'correction'});
 const recoverPortal=createFamilyRecovery({transaction,storage,bucketName,family:'portal'});
 transaction=r2ReceiptTransaction(transaction);
 return Object.freeze({
  externalPhoto:createExternalPhotoObjectBridge({transaction,storage,bucket:bucketName,enabled:true}),
  externalReport:createExternalReportObjectBridge({transaction,storage,bucket:bucketName,enabled:true}),
  internalMedia:createInternalMediaObjectBridge({transaction,storage,bucket:bucketName,enabled:true,allowSignature:true}),
  recoverInternal,rondaPhoto,recoverRonda,recoverExternalReport,recoverExternalPhoto,recoverCorrection,recoverPortal
 });
}
