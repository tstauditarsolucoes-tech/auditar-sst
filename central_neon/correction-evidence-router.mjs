import {createHash} from 'node:crypto';
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const route=/^\/api\/v1\/companies\/([^/]+)\/findings\/([^/]+)\/correction-evidence(?:\/([^/]+)\/(before|after|review))?$/;
const headers={'Cache-Control':'private, no-store','X-Content-Type-Options':'nosniff'};
const json=(status,data)=>Response.json(data,{status,headers});
const fail=(status,error)=>json(status,{ok:false,error});
async function read(req){
 const max=1410000,len=req.headers.get('content-length');
 if((len!==null&&(!/^\d+$/.test(len)||Number(len)>max))||req.headers.get('content-type')?.split(';')[0].trim()!=='application/json'||!req.body||(req.headers.has('content-encoding')&&req.headers.get('content-encoding')!=='identity'))return null;
 const reader=req.body.getReader(),chunks=[];let n=0;
 try{while(true){const {done,value}=await reader.read();if(done)break;n+=value.byteLength;if(n>max){await reader.cancel();return null;}chunks.push(Buffer.from(value));}
 if(!n||(len!==null&&Number(len)!==n))return null;
 const p=JSON.parse(new TextDecoder('utf-8',{fatal:true}).decode(Buffer.concat(chunks,n)));
 return p&&typeof p==='object'&&!Array.isArray(p)?p:null;
 }catch{return null;}finally{reader.releaseLock();}
}
function jpeg(s){
 if(typeof s!=='string'||s.length<24||s.length>699052||!/^[A-Za-z0-9+/]+={0,2}$/.test(s))return null;
 const b=Buffer.from(s,'base64');
 return b.length>=16&&b.length<=524288&&b.toString('base64')===s&&b[0]===255&&b[1]===216&&b[2]===255&&b.at(-2)===255&&b.at(-1)===217?b:null;
}
export function createCorrectionEvidenceRouter({verify,transaction}){
 return async req=>{
  const u=new URL(req.url),m=route.exec(u.pathname);if(!m)return null;
  const [,c,f,cid,kind]=m;
  if(!uuid.test(c)||!uuid.test(f)||(cid&&!uuid.test(cid))||u.search)return fail(400,'invalid_scope');
  if(!(kind==='review'?['POST']:cid?['GET']:['GET','POST']).includes(req.method))return fail(405,'method_not_allowed');
  const token=/^Bearer ([A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+)$/.exec(req.headers.get('authorization')??'')?.[1];
  if(!token||token.length>8192)return fail(401,'authentication_required');
  let subject;try{subject=await verify(token);}catch{return fail(401,'authentication_required');}
  if(typeof subject!=='string'||!subject.trim()||subject.length>512)return fail(401,'authentication_required');
  const mode=kind==='review'?'review':cid?'photo':req.method==='POST'?'submit':'list';
  let p=cid?{correctionId:cid,kind}:null;
  if(mode==='review'){
   p=await read(req);
   if(!p||Object.keys(p).some(k=>!['operationId','decision','reason','confirmed'].includes(k))||!uuid.test(p.operationId??'')||!['approved','rejected'].includes(p.decision)||typeof p.reason!=='string'||p.reason.length>4000||(p.decision==='rejected'&&!p.reason.trim())||p.confirmed!==true)return fail(400,'invalid_review');
  }else if(mode==='submit'){
   p=await read(req);
   if(!p||Object.keys(p).some(k=>!['operationId','description','after','before','confirmed','reviewedForPrivacy'].includes(k))||!uuid.test(p.operationId??'')||typeof p.description!=='string'||!p.description.trim()||p.description.length>4000||p.confirmed!==true||p.reviewedForPrivacy!==true||!jpeg(p.after)||(Object.hasOwn(p,'before')&&(!jpeg(p.before)||p.before===p.after)))return fail(400,'invalid_evidence');
  }else if(req.body!==null)return fail(400,'unexpected_body');
  try{
   if(mode==='review'){
    return await transaction(subject,async q=>{
     const profile=(await q('SELECT auditar_sst.panel_session_v1() AS result',[])).rows[0]?.result;
     if(profile?.ok!==true||!['admin','tecnico'].includes(profile.role))return fail(403,'forbidden');
     const scope=(await q('SELECT auditar_sst.finding_correction_evidence_v1($1::uuid,$2::uuid,$3,$4::jsonb) AS result',[c,f,'list',null])).rows[0]?.result;
     if(scope?.ok!==true||scope.companyId!==c||scope.findingId!==f||!Array.isArray(scope.items)||!scope.items.some(x=>x?.id===cid))return fail(404,'not_found');
     const hash=createHash('sha256').update(JSON.stringify(['correction_review_v1',c,f,cid,p.decision,p.reason])).digest('hex');
     const r=(await q('SELECT auditar_sst.review_correction($1::uuid,$2::uuid,$3,$4,$5::uuid,$6) AS result',[c,cid,p.decision,p.reason,p.operationId,hash])).rows[0]?.result;
     const expected=p.decision==='approved'?'resolved':'open';
     if(r?.correction_id!==cid||r.finding_status!==expected)throw Error('invalid review result');
     return json(200,{ok:true,companyId:c,findingId:f,correctionId:cid,decision:p.decision,findingStatus:expected});
    });
   }
   const r=await transaction(subject,async q=>(await q('SELECT auditar_sst.finding_correction_evidence_v1($1::uuid,$2::uuid,$3,$4::jsonb) AS result',[c,f,mode,p===null?null:JSON.stringify(p)])).rows[0]?.result);
   if(r?.ok!==true||r.companyId!==c||r.findingId!==f)return fail(503,'evidence_unavailable');
   if(mode==='submit')return uuid.test(r.correctionId??'')&&r.submissionStatus==='submitted'?json(200,{ok:true,companyId:c,findingId:f,correctionId:r.correctionId,submissionStatus:'submitted'}):fail(503,'evidence_unavailable');
   if(mode==='list')return Array.isArray(r.items)&&r.items.length<=30&&r.items.every(x=>uuid.test(x?.id??'')&&Array.isArray(x.photos)&&x.photos.length<=2)?json(200,r):fail(503,'evidence_unavailable');
   const bytes=jpeg(r.base64);
   if(r.correctionId!==cid||r.kind!==kind||!bytes||createHash('sha256').update(bytes).digest('hex')!==r.sha256)return fail(503,'invalid_stored_photo');
   return new Response(bytes,{status:200,headers:{...headers,'Content-Type':'application/octet-stream','Content-Disposition':'attachment; filename="evidencia-adequacao.jpg"','Content-Length':String(bytes.length),'X-Content-SHA256':r.sha256}});
  }catch(e){const s=e?.code==='42501'?403:e?.code==='P0002'?404:['23505','23514','54000'].includes(e?.code)?409:['22023','22P02'].includes(e?.code)?400:503;return fail(s,s===403?'forbidden':s===404?'not_found':s===409?'evidence_conflict_or_limit':s===400?'invalid_evidence':'evidence_unavailable');}
 };
}
