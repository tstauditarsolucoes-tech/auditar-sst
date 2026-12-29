// Separate global-ADM read path. No extension of the client-only R2 bridge.
import {createHash} from 'node:crypto';
const ID='[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}';
const uuid=new RegExp('^'+ID+'$'),sha=/^[0-9a-f]{64}$/;
const max=3145728;
const types={pdf:['application/pdf'],photo:['image/jpeg','image/png','image/webp']};
const qrow=async(q,s,p=[]) => (await q(s,p)).rows[0]?.result;
const extension=m=>({'application/pdf':'pdf','image/jpeg':'jpg','image/png':'png','image/webp':'webp'})[m];
const magic=(b,m)=>m==='application/pdf'?b.subarray(0,5).toString()==='%PDF-':m==='image/jpeg'?b[0]===255&&b[1]===216&&b[2]===255:m==='image/png'?b.subarray(0,8).equals(Buffer.from([137,80,78,71,13,10,26,10])):m==='image/webp'&&b.toString('ascii',0,4)==='RIFF'&&b.toString('ascii',8,12)==='WEBP';

export function createAdminPublishedMedia({binding,fail,scopedQuery=null}){
 const blocked=()=>fail(503,'Arquivo publicado indisponível.');
 const missing=()=>fail(404,'Arquivo não publicado ou indisponível.');
 const validate=(f,company,kind)=>{
  if(!f||!uuid.test(f.inspectionId??'')||!uuid.test(f.fileId??'')||f.kind!==kind||!types[kind]?.includes(f.mime)||!Number.isSafeInteger(f.size)||f.size<16||f.size>max||!sha.test(f.sha256??''))throw blocked();
  const key=new RegExp('^companies/'+company+'/inspections/[A-Za-z0-9_-]{1,120}/'+kind+'/'+f.fileId+'/'+f.sha256+'$');
  if(typeof f.objectKey!=='string'||!key.test(f.objectKey))throw blocked();
  return f;
 };
 const available=async q=>typeof binding?.get==='function'&&await qrow(q,"SELECT to_regprocedure('auditar_sst.original_admin_published_media_v1(uuid,uuid,text,text,uuid)') IS NOT NULL AS result")===true;
 const query=async(q,company,kind,i=null,u=null)=>{
  if(!types[kind]||!uuid.test(company??''))throw blocked();
  if(typeof binding?.get!=='function')return null;
  if(!scopedQuery&&!await available(q))return null;
  const r=scopedQuery?await scopedQuery(q,company,kind,i,u):await qrow(q,'SELECT auditar_sst.original_admin_published_media_v1($1::uuid,$2::uuid,$3,$4,$5::uuid) AS result',[company,i,i?'file':'list',kind,u]);
  const limit=i?2:kind==='photo'?121:1001;
  if(r?.ok!==true||r.companyId!==company||!Array.isArray(r.items)||r.items.length>limit||typeof r.limited!=='boolean')throw blocked();
  return {...r,items:r.items.map(f=>validate(f,company,kind))};
 };
 const list=async(q,company,kind)=>{
  const r=await query(q,company,kind),limit=kind==='photo'?120:1000;
  if(!r)return {ok:true,items:[],appAvailable:false,limited:true};
  const seen=new Set();
  const items=r.items.slice(0,limit).map(f=>{
   const id=f.inspectionId+':'+f.fileId;
   if(seen.has(id))throw blocked();seen.add(id);
   return kind==='pdf'?{inspectionId:f.inspectionId,fileId:f.fileId,filename:'relatorio-'+f.fileId+'.pdf',source:'app',size:f.size}:
     {id,recordId:f.inspectionId,category:'Inspeção',title:typeof f.title==='string'?f.title:'Vistoria publicada',sector:'',date:typeof f.date==='string'?f.date:''};
  });
  return {ok:true,items,appAvailable:true,limited:r.limited||r.items.length>limit};
 };
 const manifest=async(q,company,kind,i,u)=>{
  const r=await query(q,company,kind,i,u);
  if(!r)return null;
  if(r.items.length>1||r.items.some(f=>f.inspectionId!==i||f.fileId!==u))throw blocked();
  return r.items[0]??null;
 };
 const download=async(first,recheck)=>{
  if(!first)throw missing();
  let bytes;
  try{
   const o=await binding.get(first.objectKey);
   if(!o||o.key!==first.objectKey||o.size!==first.size||o.httpMetadata?.contentType!==first.mime)throw Error('object mismatch');
   bytes=Buffer.from(await o.arrayBuffer());
   if(bytes.length!==first.size||!magic(bytes,first.mime)||createHash('sha256').update(bytes).digest('hex')!==first.sha256)throw Error('object mismatch');
  }catch{throw blocked();}
  // Scope and share are checked again in a fresh transaction after I/O.
  const latest=await recheck();
  if(!latest||['inspectionId','fileId','kind','mime','size','sha256','objectKey'].some(k=>latest[k]!==first[k]))throw missing();
  const filename=(first.kind==='pdf'?'relatorio-':'foto-')+first.fileId+'.'+extension(first.mime);
  return {ok:true,inspectionId:first.inspectionId,fileId:first.fileId,filename,fileName:filename,mime:first.mime,mimeType:first.mime,base64:bytes.toString('base64')};
 };
 return {list,manifest,download};
}
