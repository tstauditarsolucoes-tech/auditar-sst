// QA-only storage adapter for existing authorized Neon media bridges.
import {createHash} from 'node:crypto';
import {Buffer} from 'node:buffer';
import {createExternalPhotoObjectBridge} from './external-photo-object-bridge-v1.mjs';
import {createExternalReportObjectBridge} from './external-report-object-bridge-v1.mjs';
import {createInternalMediaObjectBridge} from './internal-correction-media-object-bridge-v1.mjs';
const bucketName='auditar-sst-homologacao',MAX=3*1024*1024;
const u='[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}',h='([0-9a-f]{64})';
const patterns=[
 [new RegExp('^companies/'+u+'/external-reports/'+u+'/'+h+'\\.pdf$'),['application/pdf']],
 [new RegExp('^companies/'+u+'/findings/'+u+'/external-photos/'+u+'/'+h+'\\.jpg$'),['image/jpeg']],
 [new RegExp('^companies/'+u+'/findings/'+u+'/corrections/'+u+'/(?:before|after)/'+h+'\\.jpg$'),['image/jpeg']],
 [new RegExp('^companies/'+u+'/inspections/[A-Za-z0-9_-]{1,120}/pdf/'+u+'/'+h+'$'),['application/pdf']],
 [new RegExp('^companies/'+u+'/inspections/[A-Za-z0-9_-]{1,120}/photo/'+u+'/'+h+'
];
const digest=b=>createHash('sha256').update(b).digest('hex');
function scope(bucket,key){
 if(bucket!==bucketName||typeof key!=='string')throw Error('invalid R2 scope');
 for(const [p,types] of patterns){const m=p.exec(key);if(m)return {hash:m[1],types};}
 throw Error('invalid R2 scope');
}
function size(n){if(!Number.isSafeInteger(n)||n<1||n>MAX)throw Error('invalid R2 size');}
export function createR2BridgeStorage(binding){
 if(typeof binding?.put!=='function'||typeof binding?.get!=='function')throw Error('R2 binding unavailable');
 return Object.freeze({
  async put({bucket,key,body,contentType,ifNoneMatch}){
   const s=scope(bucket,key);
   if(!Buffer.isBuffer(body)||!s.types.includes(contentType)||ifNoneMatch!=='*')throw Error('invalid R2 write');
   size(body.length);
   if(digest(body)!==s.hash)throw Error('R2 hash mismatch');
   const result=await binding.put(key,body,{onlyIf:new Headers({'If-None-Match':'*'}),httpMetadata:{contentType,cacheControl:'private, no-store'}});
   if(result===null){const e=Error('object already exists');e.$metadata={httpStatusCode:412};throw e;}
   if(result?.key!==key||result.size!==body.length)throw Error('invalid R2 acknowledgement');
  },
  async get({bucket,key,maxBytes,expectedContentType}){
   const s=scope(bucket,key);size(maxBytes);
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
function createInternalRecovery({transaction,storage}){
 const uuid=new RegExp('^'+u+'
export function createCloudflareMediaBridges({env,transaction}){
 if(env?.SST_ENVIRONMENT!=='homologacao'||env.SST_R2_SHADOW_ENABLED!=='true'||env.SST_R2_PROVIDER_RECEIPTS_QA!=='true'||typeof transaction!=='function')throw Error('R2 shadow disabled');
 const storage=createR2BridgeStorage(env.SST_MEDIA);
 const recoverInternal=createInternalRecovery({transaction,storage});
 transaction=r2ReceiptTransaction(transaction);
 return Object.freeze({
  externalPhoto:createExternalPhotoObjectBridge({transaction,storage,enabled:true}),
  externalReport:createExternalReportObjectBridge({transaction,storage,enabled:true}),
  internalMedia:createInternalMediaObjectBridge({transaction,storage,enabled:true}),
  recoverInternal
 });
}
),['image/jpeg','image/png','image/webp']],
 [new RegExp('^companies/'+u+'/inspections/[A-Za-z0-9_-]{1,120}/signature/'+u+'/'+h+'
];
const digest=b=>createHash('sha256').update(b).digest('hex');
function scope(bucket,key){
 if(bucket!==bucketName||typeof key!=='string')throw Error('invalid R2 scope');
 for(const [p,types] of patterns){const m=p.exec(key);if(m)return {hash:m[1],types};}
 throw Error('invalid R2 scope');
}
function size(n){if(!Number.isSafeInteger(n)||n<1||n>MAX)throw Error('invalid R2 size');}
export function createR2BridgeStorage(binding){
 if(typeof binding?.put!=='function'||typeof binding?.get!=='function')throw Error('R2 binding unavailable');
 return Object.freeze({
  async put({bucket,key,body,contentType,ifNoneMatch}){
   const s=scope(bucket,key);
   if(!Buffer.isBuffer(body)||!s.types.includes(contentType)||ifNoneMatch!=='*')throw Error('invalid R2 write');
   size(body.length);
   if(digest(body)!==s.hash)throw Error('R2 hash mismatch');
   const result=await binding.put(key,body,{onlyIf:new Headers({'If-None-Match':'*'}),httpMetadata:{contentType,cacheControl:'private, no-store'}});
   if(result===null){const e=Error('object already exists');e.$metadata={httpStatusCode:412};throw e;}
   if(result?.key!==key||result.size!==body.length)throw Error('invalid R2 acknowledgement');
  },
  async get({bucket,key,maxBytes}){
   const s=scope(bucket,key);size(maxBytes);
   const obj=await binding.get(key);
   if(!obj||obj.key!==key||obj.size!==maxBytes||!s.types.includes(obj.httpMetadata?.contentType)||typeof obj.arrayBuffer!=='function'){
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
// No HTTP routes are opened here. Reuse verified-subject SQL transactions.
export function createCloudflareMediaBridges({env,transaction}){
 if(env?.SST_ENVIRONMENT!=='homologacao'||env.SST_R2_SHADOW_ENABLED!=='true'||env.SST_R2_PROVIDER_RECEIPTS_QA!=='true'||typeof transaction!=='function')throw Error('R2 shadow disabled');
 const storage=createR2BridgeStorage(env.SST_MEDIA);
 transaction=r2ReceiptTransaction(transaction);
 return Object.freeze({
  externalPhoto:createExternalPhotoObjectBridge({transaction,storage,enabled:true}),
  externalReport:createExternalReportObjectBridge({transaction,storage,enabled:true}),
  internalMedia:createInternalMediaObjectBridge({transaction,storage,enabled:true})
 });
}
),['image/jpeg','image/png']]
];
const digest=b=>createHash('sha256').update(b).digest('hex');
function scope(bucket,key){
 if(bucket!==bucketName||typeof key!=='string')throw Error('invalid R2 scope');
 for(const [p,types] of patterns){const m=p.exec(key);if(m)return {hash:m[1],types};}
 throw Error('invalid R2 scope');
}
function size(n){if(!Number.isSafeInteger(n)||n<1||n>MAX)throw Error('invalid R2 size');}
export function createR2BridgeStorage(binding){
 if(typeof binding?.put!=='function'||typeof binding?.get!=='function')throw Error('R2 binding unavailable');
 return Object.freeze({
  async put({bucket,key,body,contentType,ifNoneMatch}){
   const s=scope(bucket,key);
   if(!Buffer.isBuffer(body)||!s.types.includes(contentType)||ifNoneMatch!=='*')throw Error('invalid R2 write');
   size(body.length);
   if(digest(body)!==s.hash)throw Error('R2 hash mismatch');
   const result=await binding.put(key,body,{onlyIf:new Headers({'If-None-Match':'*'}),httpMetadata:{contentType,cacheControl:'private, no-store'}});
   if(result===null){const e=Error('object already exists');e.$metadata={httpStatusCode:412};throw e;}
   if(result?.key!==key||result.size!==body.length)throw Error('invalid R2 acknowledgement');
  },
  async get({bucket,key,maxBytes}){
   const s=scope(bucket,key);size(maxBytes);
   const obj=await binding.get(key);
   if(!obj||obj.key!==key||obj.size!==maxBytes||!s.types.includes(obj.httpMetadata?.contentType)||typeof obj.arrayBuffer!=='function'){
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
// No HTTP routes are opened here. Reuse verified-subject SQL transactions.
export function createCloudflareMediaBridges({env,transaction}){
 if(env?.SST_ENVIRONMENT!=='homologacao'||env.SST_R2_SHADOW_ENABLED!=='true'||env.SST_R2_PROVIDER_RECEIPTS_QA!=='true'||typeof transaction!=='function')throw Error('R2 shadow disabled');
 const storage=createR2BridgeStorage(env.SST_MEDIA);
 transaction=r2ReceiptTransaction(transaction);
 return Object.freeze({
  externalPhoto:createExternalPhotoObjectBridge({transaction,storage,enabled:true}),
  externalReport:createExternalReportObjectBridge({transaction,storage,enabled:true}),
  internalMedia:createInternalMediaObjectBridge({transaction,storage,enabled:true})
 });
}
);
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
   if(m.objectKey!==key||!scope(bucketName,key).types.includes(m.mime))throw Error('invalid recovery metadata');
   return key;
  };
  const first=await manifest(),key=check(first);
  const bytes=await storage.get({bucket:bucketName,key,maxBytes:first.size,expectedContentType:first.mime});
  const last=await manifest();
  if(check(last)!==key||last.size!==first.size||last.mime!==first.mime)throw Error('recovery authorization or metadata changed');
  return {bytes,meta:{companyId:company,recordId,kind,assetId,mime:first.mime,size:first.size,sha256:first.sha256}};
 };
}
// No HTTP routes are opened here. Reuse verified-subject SQL transactions.
export function createCloudflareMediaBridges({env,transaction}){
 if(env?.SST_ENVIRONMENT!=='homologacao'||env.SST_R2_SHADOW_ENABLED!=='true'||env.SST_R2_PROVIDER_RECEIPTS_QA!=='true'||typeof transaction!=='function')throw Error('R2 shadow disabled');
 const storage=createR2BridgeStorage(env.SST_MEDIA);
 transaction=r2ReceiptTransaction(transaction);
 return Object.freeze({
  externalPhoto:createExternalPhotoObjectBridge({transaction,storage,enabled:true}),
  externalReport:createExternalReportObjectBridge({transaction,storage,enabled:true}),
  internalMedia:createInternalMediaObjectBridge({transaction,storage,enabled:true})
 });
}
),['image/jpeg','image/png','image/webp']],
 [new RegExp('^companies/'+u+'/inspections/[A-Za-z0-9_-]{1,120}/signature/'+u+'/'+h+'
];
const digest=b=>createHash('sha256').update(b).digest('hex');
function scope(bucket,key){
 if(bucket!==bucketName||typeof key!=='string')throw Error('invalid R2 scope');
 for(const [p,types] of patterns){const m=p.exec(key);if(m)return {hash:m[1],types};}
 throw Error('invalid R2 scope');
}
function size(n){if(!Number.isSafeInteger(n)||n<1||n>MAX)throw Error('invalid R2 size');}
export function createR2BridgeStorage(binding){
 if(typeof binding?.put!=='function'||typeof binding?.get!=='function')throw Error('R2 binding unavailable');
 return Object.freeze({
  async put({bucket,key,body,contentType,ifNoneMatch}){
   const s=scope(bucket,key);
   if(!Buffer.isBuffer(body)||!s.types.includes(contentType)||ifNoneMatch!=='*')throw Error('invalid R2 write');
   size(body.length);
   if(digest(body)!==s.hash)throw Error('R2 hash mismatch');
   const result=await binding.put(key,body,{onlyIf:new Headers({'If-None-Match':'*'}),httpMetadata:{contentType,cacheControl:'private, no-store'}});
   if(result===null){const e=Error('object already exists');e.$metadata={httpStatusCode:412};throw e;}
   if(result?.key!==key||result.size!==body.length)throw Error('invalid R2 acknowledgement');
  },
  async get({bucket,key,maxBytes}){
   const s=scope(bucket,key);size(maxBytes);
   const obj=await binding.get(key);
   if(!obj||obj.key!==key||obj.size!==maxBytes||!s.types.includes(obj.httpMetadata?.contentType)||typeof obj.arrayBuffer!=='function'){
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
// No HTTP routes are opened here. Reuse verified-subject SQL transactions.
export function createCloudflareMediaBridges({env,transaction}){
 if(env?.SST_ENVIRONMENT!=='homologacao'||env.SST_R2_SHADOW_ENABLED!=='true'||env.SST_R2_PROVIDER_RECEIPTS_QA!=='true'||typeof transaction!=='function')throw Error('R2 shadow disabled');
 const storage=createR2BridgeStorage(env.SST_MEDIA);
 transaction=r2ReceiptTransaction(transaction);
 return Object.freeze({
  externalPhoto:createExternalPhotoObjectBridge({transaction,storage,enabled:true}),
  externalReport:createExternalReportObjectBridge({transaction,storage,enabled:true}),
  internalMedia:createInternalMediaObjectBridge({transaction,storage,enabled:true})
 });
}
),['image/jpeg','image/png']]
];
const digest=b=>createHash('sha256').update(b).digest('hex');
function scope(bucket,key){
 if(bucket!==bucketName||typeof key!=='string')throw Error('invalid R2 scope');
 for(const [p,types] of patterns){const m=p.exec(key);if(m)return {hash:m[1],types};}
 throw Error('invalid R2 scope');
}
function size(n){if(!Number.isSafeInteger(n)||n<1||n>MAX)throw Error('invalid R2 size');}
export function createR2BridgeStorage(binding){
 if(typeof binding?.put!=='function'||typeof binding?.get!=='function')throw Error('R2 binding unavailable');
 return Object.freeze({
  async put({bucket,key,body,contentType,ifNoneMatch}){
   const s=scope(bucket,key);
   if(!Buffer.isBuffer(body)||!s.types.includes(contentType)||ifNoneMatch!=='*')throw Error('invalid R2 write');
   size(body.length);
   if(digest(body)!==s.hash)throw Error('R2 hash mismatch');
   const result=await binding.put(key,body,{onlyIf:new Headers({'If-None-Match':'*'}),httpMetadata:{contentType,cacheControl:'private, no-store'}});
   if(result===null){const e=Error('object already exists');e.$metadata={httpStatusCode:412};throw e;}
   if(result?.key!==key||result.size!==body.length)throw Error('invalid R2 acknowledgement');
  },
  async get({bucket,key,maxBytes}){
   const s=scope(bucket,key);size(maxBytes);
   const obj=await binding.get(key);
   if(!obj||obj.key!==key||obj.size!==maxBytes||!s.types.includes(obj.httpMetadata?.contentType)||typeof obj.arrayBuffer!=='function'){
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
// No HTTP routes are opened here. Reuse verified-subject SQL transactions.
export function createCloudflareMediaBridges({env,transaction}){
 if(env?.SST_ENVIRONMENT!=='homologacao'||env.SST_R2_SHADOW_ENABLED!=='true'||env.SST_R2_PROVIDER_RECEIPTS_QA!=='true'||typeof transaction!=='function')throw Error('R2 shadow disabled');
 const storage=createR2BridgeStorage(env.SST_MEDIA);
 transaction=r2ReceiptTransaction(transaction);
 return Object.freeze({
  externalPhoto:createExternalPhotoObjectBridge({transaction,storage,enabled:true}),
  externalReport:createExternalReportObjectBridge({transaction,storage,enabled:true}),
  internalMedia:createInternalMediaObjectBridge({transaction,storage,enabled:true})
 });
}
