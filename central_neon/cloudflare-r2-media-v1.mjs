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
 [new RegExp('^companies/'+u+'/inspections/[A-Za-z0-9_-]{1,120}/photo/'+u+'/'+h+'$'),['image/jpeg','image/png','image/webp']]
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
// No HTTP routes are opened here. Reuse verified-subject SQL transactions.
export function createCloudflareMediaBridges({env,transaction}){
 if(env?.SST_ENVIRONMENT!=='homologacao'||env.SST_R2_SHADOW_ENABLED!=='true'||typeof transaction!=='function')throw Error('R2 shadow disabled');
 const storage=createR2BridgeStorage(env.SST_MEDIA);
 return Object.freeze({
  externalPhoto:createExternalPhotoObjectBridge({transaction,storage,enabled:true}),
  externalReport:createExternalReportObjectBridge({transaction,storage,enabled:true}),
  internalMedia:createInternalMediaObjectBridge({transaction,storage,enabled:true})
 });
}
