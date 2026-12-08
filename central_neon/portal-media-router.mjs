// Explicit publication of reviewed photo/PDF assets. No raw signatures, public URLs or automatic sharing.
import {createHash} from 'node:crypto';
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const route=/^\/api\/v1\/companies\/([^/]+)\/published-inspections\/([^/]+)\/media(?:\/(photo|pdf)\/([^/]+))?$/;
const headers={'Cache-Control':'private, no-store','X-Content-Type-Options':'nosniff'};
const json=(status,data)=>Response.json(data,{status,headers});
const fail=(status,error)=>json(status,{ok:false,error});
const mimeByKind={photo:['image/jpeg','image/png','image/webp'],pdf:['application/pdf']};
function magic(bytes,mime){
 if(mime==='application/pdf')return bytes.subarray(0,5).toString()==='%PDF-';
 if(mime==='image/jpeg')return bytes.length>=4&&bytes[0]===255&&bytes[1]===216&&bytes[2]===255;
 if(mime==='image/png')return bytes.subarray(0,8).equals(Buffer.from([137,80,78,71,13,10,26,10]));
 return bytes.length>=12&&bytes.toString('ascii',0,4)==='RIFF'&&bytes.toString('ascii',8,12)==='WEBP';
}
export function createPortalMediaRouter({verify,transaction}){
 return async req=>{
  const m=route.exec(new URL(req.url).pathname);if(!m)return null;
  const [,company,inspection,kind,asset]=m;
  if(!uuid.test(company)||!uuid.test(inspection)||(asset&&!uuid.test(asset)))return fail(400,'invalid_scope');
  if(!(asset?['GET','PUT','DELETE']:['GET']).includes(req.method))return fail(405,'method_not_allowed');
  if(req.body!==null)return fail(400,'unexpected_body');
  const token=/^Bearer ([A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+)$/.exec(req.headers.get('authorization')??'')?.[1];
  if(!token||token.length>8192)return fail(401,'authentication_required');
  let subject;try{subject=await verify(token);}catch{return fail(401,'authentication_required');}
  if(typeof subject!=='string'||!subject.trim()||subject.length>512)return fail(401,'authentication_required');
  const mode=!asset?'list':req.method==='PUT'?'share':req.method==='DELETE'?'unshare':'get';
  try{
   const result=await transaction(subject,async q=>(await q('SELECT auditar_sst.portal_media_v1($1::uuid,$2::uuid,$3,$4,$5::uuid) AS result',[company,inspection,mode,kind??null,asset??null])).rows[0]?.result);
   if(result?.ok!==true)return fail(503,'media_unavailable');
   if(mode!=='get')return json(200,result);
   if(result.kind!==kind||result.assetId!==asset||!mimeByKind[kind].includes(result.mime)||typeof result.base64!=='string'||result.base64.length>4400000||!Number.isSafeInteger(result.size)||result.size<1||result.size>3145728)return fail(503,'media_integrity_error');
   const bytes=Buffer.from(result.base64,'base64');
   if(bytes.length!==result.size||createHash('sha256').update(bytes).digest('hex')!==result.sha256||!magic(bytes,result.mime))return fail(503,'media_integrity_error');
   const ext={'image/jpeg':'jpg','image/png':'png','image/webp':'webp','application/pdf':'pdf'}[result.mime];
   return new Response(bytes,{status:200,headers:{...headers,'Content-Type':result.mime,'Content-Length':String(bytes.length),'Content-Disposition':'attachment; filename="auditar-evidencia.'+ext+'"'}});
  }catch(e){return fail(e?.code==='42501'?403:e?.code==='P0002'?404:e?.code==='22023'?400:e?.code==='23514'?409:503,e?.code==='42501'?'forbidden':e?.code==='P0002'?'not_found':e?.code==='22023'?'invalid_request':e?.code==='23514'?'share_limit':'media_unavailable');}
 };
}
