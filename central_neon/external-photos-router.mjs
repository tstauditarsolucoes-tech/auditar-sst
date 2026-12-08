import {createHash} from 'node:crypto';
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const photos=/^\/api\/v1\/companies\/([^/]+)\/findings\/([^/]+)\/external-photos(?:\/([^/]+)(?:\/(share))?)?$/;
const findings=/^\/api\/v1\/companies\/([^/]+)\/external-reports\/([^/]+)\/findings$/;
const headers={'Cache-Control':'private, no-store','X-Content-Type-Options':'nosniff'};
const json=(status,data)=>Response.json(data,{status,headers});
const fail=(status,error)=>json(status,{ok:false,error});
async function body(req,max){
 if(req.headers.get('content-type')?.split(';')[0].trim()!=='application/json'||!req.body||(req.headers.has('content-encoding')&&req.headers.get('content-encoding')!=='identity'))return null;
 const reader=req.body.getReader(),chunks=[];let size=0;
 try{while(true){const {done,value}=await reader.read();if(done)break;size+=value.byteLength;if(size>max){await reader.cancel();return null;}chunks.push(Buffer.from(value));}
 const p=JSON.parse(new TextDecoder('utf-8',{fatal:true}).decode(Buffer.concat(chunks,size)));return p&&typeof p==='object'&&!Array.isArray(p)?p:null;
 }catch{return null;}finally{reader.releaseLock();}
}
export function createExternalPhotosRouter({verify,transaction}){
 return async req=>{
  const path=new URL(req.url).pathname,m=photos.exec(path),f=findings.exec(path);
  if(!m&&!f)return null;
  const [,c,id,asset,share]=m??f;
  if(!uuid.test(c)||!uuid.test(id)||(asset&&!uuid.test(asset)))return fail(400,'invalid_scope');
  if(!(f||!asset?['GET']:share?['POST','DELETE']:['GET','PUT']).includes(req.method))return fail(405,'method_not_allowed');
  const token=/^Bearer ([A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+)$/.exec(req.headers.get('authorization')??'')?.[1];
  if(!token||token.length>8192)return fail(401,'authentication_required');
  let subject;try{subject=await verify(token);}catch{return fail(401,'authentication_required');}
  if(typeof subject!=='string'||!subject.trim()||subject.length>512)return fail(401,'authentication_required');
  try{
   if(f){
    const r=await transaction(subject,async q=>(await q('SELECT auditar_sst.external_report_findings_v1($1::uuid,$2::uuid) AS result',[c,id])).rows[0]?.result);
    return r?.ok===true&&r.reportId===id?json(200,r):fail(503,'unavailable');
   }
   const mode=!asset?'list':share?(req.method==='POST'?'share':'unshare'):req.method==='PUT'?'upload':'get';
   const p=['upload','share'].includes(mode)?await body(req,mode==='upload'?700000:1024):null;
   if(['upload','share'].includes(mode)&&!p)return fail(400,'invalid_photo');
   if(!['upload','share'].includes(mode)&&req.body!==null)return fail(400,'unexpected_body');
   const r=await transaction(subject,async q=>(await q('SELECT auditar_sst.external_finding_photo_v1($1::uuid,$2::uuid,$3::uuid,$4,$5::jsonb) AS result',[c,id,asset??null,mode,p===null?null:JSON.stringify(p)])).rows[0]?.result);
   if(r?.ok!==true||r.findingId!==id||(asset&&r.assetId!==asset))return fail(503,'unavailable');
   if(mode!=='get')return json(200,r);
   if(typeof r.base64!=='string'||r.base64.length>699052)return fail(503,'invalid_stored_photo');
   const bytes=Buffer.from(r.base64,'base64');
   if(bytes.length<16||bytes.length>524288||bytes.toString('base64')!==r.base64||createHash('sha256').update(bytes).digest('hex')!==r.sha256||bytes[0]!==255||bytes[1]!==216||bytes[2]!==255||bytes.at(-2)!==255||bytes.at(-1)!==217)return fail(503,'invalid_stored_photo');
   return new Response(bytes,{status:200,headers:{...headers,'Content-Type':'application/octet-stream','Content-Disposition':'attachment; filename="evidencia-relatorio.jpg"','Content-Length':String(bytes.length),'X-Content-SHA256':r.sha256}});
  }catch(e){const s=e?.code==='42501'?403:e?.code==='P0002'?404:['23505','23514','54000'].includes(e?.code)?409:['22023','22P02'].includes(e?.code)?400:503;return fail(s,s===403?'forbidden':s===404?'not_found':s===409?'photo_conflict_or_limit':s===400?'invalid_photo':'unavailable');}
 };
}
