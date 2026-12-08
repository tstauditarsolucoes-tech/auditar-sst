// Auditar SST: framework-independent Fetch API route, not deployed.
// Mount explicitly in the complete API, with verified JWT and private storage.
import {MAX_MEDIA_BYTES} from './private-media.mjs';
const route=/^\/api\/v1\/companies\/([0-9a-f-]{36})\/media\/(photo|signature|pdf)\/([A-Za-z0-9_-]{1,120})\/([0-9a-f-]{36})$/;
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const epoch=/^[A-Za-z0-9_-]{16,100}$/;
const digest=/^[0-9a-f]{64}$/;
const common={'Cache-Control':'private, no-store','X-Content-Type-Options':'nosniff'};
const fail=(status,error)=>Response.json({ok:false,error},{status,headers:common});
async function readBounded(request){
 const length=request.headers.get('content-length');
 if(length!==null&&(!/^\d+$/.test(length)||Number(length)>MAX_MEDIA_BYTES))return null;
 if(!request.body)return null;
 const reader=request.body.getReader();
 const chunks=[];let size=0;
 try{
  while(true){
   const {done,value}=await reader.read();if(done)break;
   size+=value.byteLength;
   if(size>MAX_MEDIA_BYTES){await reader.cancel();return null;}
   chunks.push(Buffer.from(value));
  }
  if(size===0||(length!==null&&Number(length)!==size))return null;
  return Buffer.concat(chunks,size);
 }finally{reader.releaseLock();}
}
export function createPrivateMediaRoute({verify,service,serviceFor,syncEpoch}){
 if(typeof verify!=='function'||(typeof serviceFor!=='function'&&(typeof service?.upload!=='function'||typeof service?.download!=='function'))||!epoch.test(syncEpoch??''))throw new TypeError('media route configuration required');
 return async function handle(request){
  const url=new URL(request.url),m=route.exec(url.pathname);
  if(!m||!uuid.test(m[1])||!uuid.test(m[4]))return fail(404,'not_found');
  if(request.method!=='PUT'&&request.method!=='GET')return fail(405,'method_not_allowed');
  if(url.searchParams.getAll('epoch').length!==1||url.searchParams.get('epoch')!==syncEpoch)return fail(409,'epoch_mismatch');
  const token=/^Bearer ([A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+)$/.exec(request.headers.get('authorization')??'')?.[1];
  if(!token||token.length>8192)return fail(401,'authentication_required');
  let subject;
  try{subject=await verify(token);}catch{return fail(401,'authentication_required');}
  if(typeof subject!=='string'||!subject.trim()||subject.length>512)return fail(401,'authentication_required');
  const scope={companyId:m[1],kind:m[2],recordId:m[3],assetId:m[4]};
  try{
   const active=serviceFor?await serviceFor({subject,scope}):service;
   if(typeof active?.upload!=='function'||typeof active?.download!=='function')return fail(503,'media_unavailable');
   let result;
   if(request.method==='PUT'){
    const checksum=request.headers.get('x-content-sha256'),mime=request.headers.get('content-type');
    if(!digest.test(checksum??'')||!mime)return fail(400,'invalid_media');
    if(request.headers.has('content-encoding')&&request.headers.get('content-encoding')!=='identity')return fail(415,'unsupported_encoding');
    const bytes=await readBounded(request);
    if(!bytes)return fail(413,'invalid_size');
    result=await active.upload({subject,scope,mime,checksum,bytes});
   }else result=await active.download({subject,scope});
   const headers={...result.headers,...common};
   if(result.bytes&&result.status===200)return new Response(result.bytes,{status:200,headers});
   return Response.json(result.data,{status:result.status,headers});
  }catch{return fail(503,'media_unavailable');}
 };
}
