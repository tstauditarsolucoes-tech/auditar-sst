// Documentos técnicos do técnico na homologação do Fly: APR, PT, AR, PET NR-33,
// relatórios de campo, assinaturas desenhadas e plano de atividade, entre os
// aparelhos da mesma conta. Rotas fechadas; a função SQL decide escopo, formato,
// conflitos e cotas para o técnico verificado. Fotos e assinaturas vão ao R2
// privado com a chave do próprio técnico; só JSON atravessa a etapa pública.
import {createHash} from 'node:crypto';
export const TECHNICAL_DOCUMENTS_PREFIX='/api/v1/technical-documents/companies/';
const QA_APP='auditar-sst-qa';
const ROUTE=/^\/api\/v1\/technical-documents\/companies\/([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})\/(entries|media)(?:\/([0-9a-f]{64}))?$/;
const ENTRIES_MAX_BODY=1048576;
// The app reads at most 2 MB per response on Web and native: base64 of the
// largest image (1.4 MB) plus its JSON envelope stays below that.
const MEDIA_MAX_BODY=1900000;
const MEDIA_MAX_BYTES=1400000;
const SQL='SELECT auditar_sst.technical_document_v1($1,$2::uuid,$3::jsonb) AS result';
const headers={'Cache-Control':'private, no-store','X-Content-Type-Options':'nosniff','X-Robots-Tag':'noindex, nofollow'};
const fail=(status,error)=>Response.json({ok:false,error},{status,headers});
const ok=body=>Response.json(body,{status:200,headers});
const sha256=b=>createHash('sha256').update(b).digest('hex');

function route(path){
 const m=typeof path==='string'?ROUTE.exec(path):null;
 if(!m||m[2]==='entries'&&m[3]!==undefined)return null;
 return {company:m[1],kind:m[2]==='entries'?'entries':m[3]?'media-item':'media',sha:m[3]??null};
}
// Method admitted by the public stage for a technical documents path, or null.
export function technicalDocumentsRouteMethod(path,requestedMethod){
 const r=route(path);
 if(!r)return null;
 if(r.kind==='entries')return ['GET','POST'].includes(requestedMethod)?requestedMethod:'GET';
 return r.kind==='media'?'POST':'GET';
}
export function technicalDocumentsBodyLimit(path){
 const r=route(path);
 return r?.kind==='entries'?ENTRIES_MAX_BODY:r?.kind==='media'?MEDIA_MAX_BODY:0;
}
export function technicalDocumentsMediaPath(path){
 const r=route(path);
 return r!==null&&r.kind!=='entries';
}
export function technicalDocumentsConfiguration(env,app){
 const flag=env.SST_TECH_DOCUMENTS_QA;
 if(flag===undefined)return null;
 if(flag!=='true'||app!==QA_APP||env.FLY_APP_NAME!==QA_APP||env.SST_ENVIRONMENT!=='homologacao'||env.SST_MEDIA_STAGE!=='true')
  throw Error('technical_documents_not_configured');
 return {};
}
function image(bytes,mime){
 if(mime==='image/png')return bytes.length>=8&&[137,80,78,71,13,10,26,10].every((x,i)=>bytes[i]===x);
 return mime==='image/jpeg'&&bytes.length>=4&&bytes[0]===255&&bytes[1]===216&&bytes[2]===255;
}
function decodeMedia(body){
 if(!body||typeof body!=='object'||Array.isArray(body)||Object.keys(body).sort().join()!=='base64,mime,sha256')return null;
 const {sha256:hash,mime,base64}=body;
 if(typeof hash!=='string'||!/^[0-9a-f]{64}$/.test(hash)||!['image/jpeg','image/png'].includes(mime)||
    typeof base64!=='string'||base64.length%4!==0||!/^[A-Za-z0-9+/]+={0,2}$/.test(base64))return null;
 const bytes=Buffer.from(base64,'base64');
 if(bytes.toString('base64')!==base64||bytes.length<100||bytes.length>MEDIA_MAX_BYTES||!image(bytes,mime)||sha256(bytes)!==hash)return null;
 return {hash,mime,bytes};
}
function validQuery(u,r,method){
 if(r.kind!=='entries'||method!=='GET')return u.search===''?{}:null;
 const keys=[...u.searchParams.keys()];
 if(keys.some(k=>!['since','limit'].includes(k))||keys.length!==new Set(keys).size||!keys.includes('since'))return null;
 const since=u.searchParams.get('since'),limit=u.searchParams.get('limit');
 if(!/^(0|[1-9][0-9]{0,15})$/.test(since)||Number(since)>9007199254740991||
    limit!==null&&(!/^[1-9][0-9]{0,2}$/.test(limit)||Number(limit)>200))return null;
 return {since:Number(since),...(limit!==null?{limit:Number(limit)}:{})};
}
const isEntryList=x=>!!x&&typeof x==='object'&&!Array.isArray(x)&&Object.keys(x).length===1&&
 Array.isArray(x.entries)&&x.entries.length>=1&&x.entries.length<=20;
export function createFlyTechnicalDocuments({verify,transaction,origin,binding}){
 if(typeof verify!=='function'||typeof transaction!=='function'||typeof origin!=='string'||
    typeof binding?.put!=='function'||typeof binding?.get!=='function')throw TypeError('technical documents configuration required');
 return async request=>{
  const u=new URL(request.url);
  if(!u.pathname.startsWith(TECHNICAL_DOCUMENTS_PREFIX))return null;
  if(u.origin!==origin||u.hash||request.headers.has('origin')&&request.headers.get('origin')!==origin)return fail(403,'forbidden');
  const r=route(u.pathname);
  if(!r)return fail(404,'not_found');
  if(request.method!==technicalDocumentsRouteMethod(u.pathname,request.method))return fail(405,'method_not_allowed');
  const query=validQuery(u,r,request.method);
  if(!query)return fail(400,'invalid_request');
  if(request.method==='GET'&&request.body!==null)return fail(400,'invalid_request');
  const limit=technicalDocumentsBodyLimit(u.pathname);
  if(request.method==='POST'){
   const len=request.headers.get('content-length'),enc=request.headers.get('content-encoding');
   if(len!==null&&(!/^\d+$/.test(len)||Number(len)>limit))return fail(413,'payload_too_large');
   if(enc!==null&&enc!=='identity')return fail(415,'encoding_unsupported');
   if(request.headers.get('content-type')?.split(';')[0].trim()!=='application/json')return fail(415,'invalid_content_type');
  }
  const token=/^Bearer ([A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+)$/.exec(request.headers.get('authorization')??'')?.[1];
  if(!token||token.length>8192)return fail(401,'authentication_required');
  let subject;
  try{subject=await verify(token);if(typeof subject!=='string'||!subject.trim()||subject.length>512||subject.includes('\0'))throw Error();}
  catch{return fail(401,'authentication_required');}
  let body=null;
  if(request.method==='POST'){
   const raw=await request.text();
   if(Buffer.byteLength(raw)>limit)return fail(413,'payload_too_large');
   try{body=JSON.parse(raw);}catch{return fail(400,'invalid_request');}
  }
  const call=(mode,payload)=>transaction(subject,async q=>(await q(SQL,[mode,r.company,JSON.stringify(payload)])).rows[0]?.result);
  try{
   if(r.kind==='entries'&&request.method==='GET'){
    const result=await call('pull',query);
    if(result?.ok!==true||!Number.isSafeInteger(result.cursor)||typeof result.hasMore!=='boolean'||typeof result.reset!=='boolean'||!Array.isArray(result.entries))
     return fail(503,'central_unavailable');
    return ok({ok:true,cursor:result.cursor,reset:result.reset,hasMore:result.hasMore,entries:result.entries});
   }
   if(r.kind==='entries'){
    if(!isEntryList(body))return fail(400,'invalid_request');
    const result=await call('push',{entries:body.entries});
    if(result?.ok!==true||!Array.isArray(result.accepted)||!Array.isArray(result.conflicts))return fail(503,'central_unavailable');
    return ok({ok:true,accepted:result.accepted,conflicts:result.conflicts});
   }
   if(r.kind==='media'){
    const media=decodeMedia(body);
    if(!media)return fail(400,'invalid_media');
    const state=await call('media_read',{sha256:media.hash});
    if(state?.ok!==true||typeof state.exists!=='boolean')return fail(503,'central_unavailable');
    if(state.exists)return ok({ok:true,sha256:media.hash,mime:media.mime,size:media.bytes.length,stored:false});
    const prefix=`companies/${r.company}/technical-documents/`;
    if(typeof state.prefix!=='string'||!new RegExp('^'+prefix+'[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/$').test(state.prefix))
     return fail(503,'central_unavailable');
    const key=state.prefix+media.hash+(media.mime==='image/png'?'.png':'.jpg');
    // Content-addressed and immutable: an object left by an interrupted upload is the same bytes.
    const put=await binding.put(key,media.bytes,{onlyIf:new Headers({'If-None-Match':'*'}),httpMetadata:{contentType:media.mime,cacheControl:'private, no-store'}});
    if(put!==null&&(put?.key!==key||put.size!==media.bytes.length))return fail(503,'media_unavailable');
    const saved=await call('media_register',{sha256:media.hash,mime:media.mime,size:media.bytes.length,objectKey:key});
    if(saved?.ok!==true)return fail(503,'central_unavailable');
    return ok({ok:true,sha256:media.hash,mime:media.mime,size:media.bytes.length,stored:true});
   }
   const state=await call('media_read',{sha256:r.sha});
   if(state?.ok!==true||typeof state.exists!=='boolean')return fail(503,'central_unavailable');
   if(!state.exists)return fail(404,'not_found');
   if(state.sha256!==r.sha||!['image/jpeg','image/png'].includes(state.mime)||!Number.isSafeInteger(state.size)||
      state.size<100||state.size>MEDIA_MAX_BYTES||typeof state.objectKey!=='string')return fail(503,'central_unavailable');
   const object=await binding.get(state.objectKey);
   if(!object||object.size!==state.size||object.httpMetadata?.contentType!==state.mime||typeof object.arrayBuffer!=='function')
    return fail(503,'media_unavailable');
   const bytes=Buffer.from(await object.arrayBuffer());
   if(bytes.length!==state.size||sha256(bytes)!==r.sha||!image(bytes,state.mime))return fail(503,'media_unavailable');
   return ok({ok:true,sha256:r.sha,mime:state.mime,size:bytes.length,base64:bytes.toString('base64')});
  }catch(e){
   return e?.code==='42501'?fail(403,'forbidden'):e?.code==='22023'?fail(400,'invalid_request'):e?.code==='23514'?fail(409,'limit_reached'):fail(503,'central_unavailable');
  }
 };
}
