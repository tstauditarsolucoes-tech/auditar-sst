// S3-compatible private production storage, no public URLs or bucket-wide access.
// The only endpoints signed are GET/PUT on the exact production bucket.
import {createHash,createHmac} from 'node:crypto';
import {APP,R2,productionConfig} from './config.mjs';
// Bucket, secret names and diagnostic object come from the pinned target.
export const R2_BUCKET=R2.bucket;
const HOST='ea1bb9956bb1415b95f33aee8927c8dc.r2.cloudflarestorage.com';
const MAX=3145728;
const ID='[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}', HASH='[0-9a-f]{64}';
const MEDIA=new RegExp('^companies/'+ID+'/(?:ronda/ronda-'+ID+'/photo/'+ID+'|inspections/[A-Za-z0-9_-]{1,120}/(?:photo|pdf|signature)/'+ID+'|external-reports/'+ID+'|findings/'+ID+'/(?:external-photos/'+ID+'|corrections/'+ID+'/(?:before|after)))/'+HASH+'(?:\\.pdf|\\.jpg)?$');
// The technician's own document images (photos and drawn signatures), QA first.
const TECHNICAL=new RegExp('^companies/'+ID+'/technical-documents/'+ID+'/('+HASH+')\\.(png|jpg)$');
// Manual group objects are deliberately admitted only in the pinned QA app.
const GROUP_MANUAL=new RegExp('^groups/'+ID+'/units/'+ID+'/manual/'+ID+'/(report|evidence)/('+HASH+')\\.(pdf|jpg)$');
const manualKey=key=>APP==='auditar-sst-qa'&&typeof key==='string'?GROUP_MANUAL.exec(key):null;
const validManualKey=key=>{const m=manualKey(key);return !!m&&((m[1]==='report'&&m[3]==='pdf')||(m[1]==='evidence'&&m[3]==='jpg'));};
const mediaKey=key=>typeof key==='string'&&(MEDIA.test(key)||TECHNICAL.test(key)||validManualKey(key));
const DIAGNOSTIC=R2.diagnosticKey;
const MARKER=Buffer.from(R2.diagnosticMarker,'utf8');
const hash=b=>createHash('sha256').update(b).digest('hex');
const hmac=(k,v)=>createHmac('sha256',k).update(v).digest();
const MIME=new Set(['image/jpeg','image/png','image/webp','application/pdf']);
function creds(env){
 productionConfig(env);
 const id=env[R2.keyVar],token=env[R2.tokenVar];
 if(env.FLY_APP_NAME!==APP||!/^[a-f0-9]{32}$/.test(id??'')||
    typeof token!=='string'||token.length<32||/\s/.test(token))throw Error('production_r2_not_configured');
 return {id,secret:hash(token)};
}
function signed({id,secret},method,key,body,extra,date){
 const path='/'+R2_BUCKET+'/'+key, stamp=date.toISOString().replace(/[:-]|\.\d{3}/g,''),day=stamp.slice(0,8);
 const scope=day+'/auto/s3/aws4_request';
 const headers={host:HOST,'x-amz-content-sha256':hash(body??''),'x-amz-date':stamp,...extra};
 const names=Object.keys(headers).sort(),joined=names.join(';');
 const canonical=[method,path,'',names.map(k=>k+':'+headers[k]+'\n').join(''),joined,headers['x-amz-content-sha256']].join('\n');
 const keyHash=hmac(hmac(hmac(hmac('AWS4'+secret,day),'auto'),'s3'),'aws4_request');
 headers.authorization='AWS4-HMAC-SHA256 Credential='+id+'/'+scope+', SignedHeaders='+joined+', Signature='+hmac(keyHash,'AWS4-HMAC-SHA256\n'+stamp+'\n'+scope+'\n'+hash(canonical)).toString('hex');
 return {url:'https://'+HOST+path,headers};
}
async function bounded(res,max){
 const length=res.headers.get('content-length'),encoding=res.headers.get('content-encoding');
 // A provider may use transfer-encoding: chunked or transparently compressed
 // transport. Bound the decoded bytes regardless of content-length; compare
 // the declared length only for an unencoded response.
 if(length!==null&&(!/^\d+$/.test(length)||Number(length)<1||Number(length)>max)||!res.body){await res.body?.cancel();throw Error('invalid_r2_size');}
 const expected=length!==null&&(!encoding||encoding==='identity')?Number(length):null;
 const reader=res.body.getReader(),chunks=[];let n=0;
 try{while(true){const {done,value}=await reader.read();if(done)break;n+=value.byteLength;if(n>max||expected!==null&&n>expected){await reader.cancel();throw Error('invalid_r2_size');}chunks.push(Buffer.from(value));}}
 finally{reader.releaseLock();}
 if(n<1||expected!==null&&n!==expected)throw Error('invalid_r2_size');
 return Buffer.concat(chunks,n);
}
export function createProductionR2({env,fetcher=fetch,clock=()=>new Date()}){
 const c=creds(env);
 async function request(method,key,bytes,type){
  const extra=method==='PUT'?{'content-type':type,'cache-control':'private, no-store','if-none-match':'*'}:{'accept-encoding':'identity'};
  const {url,headers}=signed(c,method,key,bytes,extra,clock());
  return fetcher(url,{method,headers,...(bytes?{body:bytes}:{}),redirect:'error',signal:AbortSignal.timeout(8000)});
 }
 async function put(key,body,type){
  const res=await request('PUT',key,body,type);
  await res.body?.cancel();
  if(res.status===412)return null;
  if(!res.ok)throw Error('r2_write_failed');
  return {key,size:body.length};
 }
 async function get(key,max){
  const res=await request('GET',key);
  if(res.status===404){await res.body?.cancel();return null;}
  if(!res.ok){await res.body?.cancel();throw Error('r2_read_failed');}
  const type=res.headers.get('content-type'),bytes=await bounded(res,max);
  return {key,size:bytes.length,httpMetadata:{contentType:type},arrayBuffer:async()=>Uint8Array.from(bytes).buffer};
 }
 const binding=Object.freeze({
  async put(key,body,options){
   const mime=options?.httpMetadata?.contentType;
   const technical=typeof key==='string'?TECHNICAL.exec(key):null;
   const manual=manualKey(key);
   if(manual&&(!validManualKey(key)||!Buffer.isBuffer(body)||manual[2]!==hash(body)||body.length<16||body.length>(manual[1]==='report'?2097152:500000)||mime!==(manual[1]==='report'?'application/pdf':'image/jpeg')))throw Error('invalid_media_write');
   if(technical&&(technical[1]!==hash(body??'')||mime!==(technical[2]==='png'?'image/png':'image/jpeg')))throw Error('invalid_media_write');
   if(!mediaKey(key)||!Buffer.isBuffer(body)||body.length<1||body.length>MAX||!MIME.has(mime)||
      options?.onlyIf?.get('if-none-match')!=='*'||options?.httpMetadata?.cacheControl!=='private, no-store'||
      !key.endsWith(hash(body))&&!key.endsWith(hash(body)+'.jpg')&&!key.endsWith(hash(body)+'.pdf')&&!(technical&&key.endsWith(hash(body)+'.png')))throw Error('invalid_media_write');
   return put(key,body,mime);
  },
  async get(key){
   if(!mediaKey(key))throw Error('invalid_media_key');
   return get(key,MAX);
  }
 });
 return Object.freeze({binding,
  async probe(){
   try{const r=await get(DIAGNOSTIC,MARKER.length);return r?.httpMetadata.contentType==='text/plain'&&Buffer.from(await r.arrayBuffer()).equals(MARKER)?'ready':'blocked';}catch{return 'blocked';}
  },
  // Explicit deployment verification; never called by the public HTTP server.
  // The fixed synthetic marker is created once and its immutability tested.
  async verifyConnection(){
   await put(DIAGNOSTIC,MARKER,'text/plain');
   const conflict=await put(DIAGNOSTIC,MARKER,'text/plain');
   const r=await get(DIAGNOSTIC,MARKER.length);
   if(conflict!==null||r?.httpMetadata.contentType!=='text/plain'||!Buffer.from(await r.arrayBuffer()).equals(MARKER))throw Error('r2_integrity_failed');
   return {ok:true,write:true,read:true,immutable:true};
  }
 });
}
