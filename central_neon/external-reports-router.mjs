import {createHash} from 'node:crypto';
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const headers={'Cache-Control':'private, no-store','X-Content-Type-Options':'nosniff'};
const json=(status,data)=>Response.json(data,{status,headers});
const fail=(status,error)=>json(status,{ok:false,error});
const external=/^\/api\/v1\/companies\/([^/]+)\/external-reports(?:\/([^/]+)(?:\/(file|publish|suggest))?)?$/;
const filtered=/^\/api\/v1\/panels\/client\/companies\/([^/]+)\/findings$/;
async function readBody(req,max){
 if(req.headers.get('content-type')?.split(';')[0].trim()!=='application/json'||!req.body||(req.headers.has('content-encoding')&&req.headers.get('content-encoding')!=='identity'))return null;
 const reader=req.body.getReader(),chunks=[];let n=0;
 try{while(true){const {done,value}=await reader.read();if(done)break;n+=value.byteLength;if(n>max){await reader.cancel();return null;}chunks.push(Buffer.from(value));}
  return JSON.parse(new TextDecoder('utf-8',{fatal:true}).decode(Buffer.concat(chunks,n)));
 }catch{return null;}finally{reader.releaseLock();}
}
export function createExternalReportsRouter({verify,transaction,extractPdf=null}){
 return async req=>{
  const url=new URL(req.url),m=external.exec(url.pathname),f=filtered.exec(url.pathname);
  if(!m&&!f)return null;
  const company=(m??f)[1];
  if(!uuid.test(company)||(m?.[2]&&!uuid.test(m[2])))return fail(400,'invalid_scope');
  if(f?req.method!=='GET':['publish','suggest'].includes(m[3])?req.method!=='POST':m[3]==='file'||!m[2]?req.method!=='GET':!['GET','PUT'].includes(req.method))return fail(405,'method_not_allowed');
  const token=/^Bearer ([A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+)$/.exec(req.headers.get('authorization')??'')?.[1];
  if(!token||token.length>8192)return fail(401,'authentication_required');
  let subject;try{subject=await verify(token);}catch{return fail(401,'authentication_required');}
  if(typeof subject!=='string'||!subject.trim()||subject.length>512)return fail(401,'authentication_required');
  try{
   if(f){
    const keys=['classification','status','limit','offset'];
    for(const k of url.searchParams.keys())if(!keys.includes(k)||url.searchParams.getAll(k).length!==1)return fail(400,'invalid_filter');
    const classification=url.searchParams.get('classification'),status=url.searchParams.get('status');
    const l=url.searchParams.get('limit')??'100',o=url.searchParams.get('offset')??'0';
    if(!/^[0-9]{1,3}$/.test(l)||Number(l)<1||Number(l)>200||!/^[0-9]{1,6}$/.test(o)||Number(o)>100000||classification?.length>80||status?.length>40)return fail(400,'invalid_filter');
    const result=await transaction(subject,async q=>(await q('SELECT auditar_sst.client_findings_filter_v1($1::uuid,$2,$3,$4::int,$5::int) AS result',[company,classification,status,Number(l),Number(o)])).rows[0]?.result);
    return result?.ok===true&&result.companyId===company?json(200,result):fail(503,'central_unavailable');
   }
   if(m[3]==='suggest'){
    const p=await readBody(req,1024);
    if(!p||Object.keys(p).length!==1||p.confirmed!==true)return fail(400,'confirm_extraction');
    const run=mode=>transaction(subject,async q=>(await q('SELECT auditar_sst.external_report_v1($1::uuid,$2::uuid,$3,$4::jsonb) AS result',[company,m[2],mode,null])).rows[0]?.result);
    const report=await run('read');
    if(report?.ok!==true||report.id!==m[2]||report.status!=='draft')return fail(409,'draft_required');
    if(!extractPdf)return fail(503,'pdf_extraction_disabled');
    const file=await run('file');
    if(file?.id!==m[2]||typeof file.base64!=='string'||file.base64.length>2796204||file.sha256!==report.sha256)return fail(503,'invalid_stored_file');
    const bytes=Buffer.from(file.base64,'base64');
    if(bytes.length<16||bytes.length>2097152||bytes.toString('base64')!==file.base64||createHash('sha256').update(bytes).digest('hex')!==report.sha256)return fail(503,'invalid_stored_file');
    let suggested;try{suggested=await extractPdf(bytes);}catch(e){return fail(e?.code==='EXTRACTION_BUSY'?429:422,e?.code==='EXTRACTION_BUSY'?'extraction_busy':'pdf_read_failed_or_limit');}
    const check=await run('read');
    if(check?.ok!==true||check.id!==m[2]||check.status!=='draft'||check.sha256!==report.sha256)return fail(409,'draft_changed');
    return json(200,{...suggested,ok:true,id:m[2],sha256:report.sha256,requiresReview:true});
   }
   const mode=m[3]??(!m[2]?'list':req.method==='PUT'?'upload':'read');
   const p=['upload','publish'].includes(mode)?await readBody(req,mode==='upload'?2800000:410000):null;
   if(['upload','publish'].includes(mode)&&(!p||typeof p!=='object'||Array.isArray(p)))return fail(400,'invalid_report');
   const r=await transaction(subject,async q=>(await q('SELECT auditar_sst.external_report_v1($1::uuid,$2::uuid,$3,$4::jsonb) AS result',[company,m[2]??null,mode,p===null?null:JSON.stringify(p)])).rows[0]?.result);
   if(r?.ok!==true||(m[2]&&r.id!==m[2]))return fail(503,'central_unavailable');
   if(mode==='file'){
    if(typeof r.base64!=='string'||r.base64.length>2796204)return fail(503,'invalid_stored_file');
    const data=Buffer.from(r.base64,'base64');
    if(data.length<16||data.length>2097152||data.toString('base64')!==r.base64||createHash('sha256').update(data).digest('hex')!==r.sha256)return fail(503,'invalid_stored_file');
    return new Response(data,{status:200,headers:{...headers,'Content-Type':'application/octet-stream','Content-Disposition':'attachment; filename="relatorio-externo.pdf"','Content-Length':String(data.length),'X-Content-SHA256':r.sha256}});
   }
   return json(200,r);
  }catch(e){
   const status=e?.code==='42501'?403:e?.code==='P0002'?404:['23505','23514','54000'].includes(e?.code)?409:['22023','22007','22008','22P02'].includes(e?.code)?400:503;
   return fail(status,status===403?'forbidden':status===404?'not_found':status===409?'report_conflict_or_limit':status===400?'invalid_report_or_filter':'central_unavailable');
  }
 };
}
