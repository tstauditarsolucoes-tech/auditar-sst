// SST treatment and correction API. Existing SQL remains the authority.
import {createHash} from 'node:crypto';
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const route=/^\/api\/v1\/companies\/([^/]+)\/(treatments\/topics|treatments\/([^/]+)\/events|findings\/([^/]+)\/corrections|corrections\/([^/]+)\/review)$/;
const headers={'Cache-Control':'private, no-store','X-Content-Type-Options':'nosniff'};
const json=(status,data)=>Response.json(data,{status,headers});
const fail=(status,error)=>json(status,{ok:false,error});
async function body(request){
 const len=request.headers.get('content-length');
 if(len!==null&&(!/^\d+$/.test(len)||Number(len)>32768))return null;
 if(request.headers.get('content-type')?.split(';')[0].trim()!=='application/json'||!request.body)return null;
 if(request.headers.has('content-encoding')&&request.headers.get('content-encoding')!=='identity')return null;
 const reader=request.body.getReader(),chunks=[];let size=0;
 try{
  while(true){const {done,value}=await reader.read();if(done)break;size+=value.byteLength;
   if(size>32768){await reader.cancel();return null;}chunks.push(Buffer.from(value));}
  if(!size||(len!==null&&Number(len)!==size))return null;
  const result=JSON.parse(new TextDecoder('utf-8',{fatal:true}).decode(Buffer.concat(chunks,size)));
  return result&&typeof result==='object'&&!Array.isArray(result)?result:null;
 }catch{return null;}finally{reader.releaseLock();}
}
const clientTypes=['mensagem','esclarecimento','proposta_prazo','pedido_apoio','informar_correcao'];
const staffTypes=['mensagem','resposta_tecnica','solicitar_verificacao','revisao_tecnica','encaminhamento','reuniao','eficacia_confirmada','vinculo_acao'];
function treatmentInput(p){
 const fields={type:80,message:1600,responsible:120,dueDate:10,decision:80,actionId:120,verificationMethod:80,requestId:100};
 if(!p||Object.keys(p).some(k=>!Object.hasOwn(fields,k))||Object.entries(p).some(([k,v])=>typeof v!=='string'||v.length>fields[k]))return null;
 if(!/^[A-Za-z0-9_-]{8,100}$/.test(p.requestId??'')||!p.message?.trim())return null;
 const type=p.type??'mensagem';
 if(![...clientTypes,...staffTypes].includes(type))return null;
 return {...p,type};
}
export function createTreatmentRouter({verify,transaction}){
 if(typeof verify!=='function'||typeof transaction!=='function')throw TypeError('treatment configuration required');
 return async request=>{
  const url=new URL(request.url),m=route.exec(url.pathname);
  if(!m)return null;
  const [,company,path,topic,finding,correction]=m;
  if(!uuid.test(company)||(topic&&topic!=='GERAL'&&!uuid.test(topic))||(finding&&!uuid.test(finding))||(correction&&!uuid.test(correction)))return fail(400,'invalid_scope');
  const list=path==='treatments/topics'||(topic&&request.method==='GET');
  if(list?request.method!=='GET':request.method!=='POST')return fail(405,'method_not_allowed');
  const token=/^Bearer ([A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+)$/.exec(request.headers.get('authorization')??'')?.[1];
  if(!token||token.length>8192)return fail(401,'authentication_required');
  let subject;try{subject=await verify(token);}catch{return fail(401,'authentication_required');}
  if(typeof subject!=='string'||!subject.trim()||subject.length>512)return fail(401,'authentication_required');
  const p=list?null:await body(request);
  if(!list&&!p)return fail(400,'invalid_request');
  try{
   return await transaction(subject,async q=>{
    const profile=(await q('SELECT auditar_sst.panel_session_v1() AS result',[])).rows[0]?.result;
    if(profile?.ok!==true||!['admin','tecnico','cliente'].includes(profile.role))return fail(403,'forbidden');
    let sql,args;
    if(path==='treatments/topics'){
     sql='SELECT auditar_sst.treatment_topics($1::uuid) AS result';args=[company];
    }else if(topic&&list){
     sql='SELECT auditar_sst.treatment_list($1::uuid,$2) AS result';args=[company,topic];
    }else if(topic){
     const event=treatmentInput(p);
     if(!event)return fail(400,'invalid_event');
     if(!(profile.role==='cliente'?clientTypes:staffTypes).includes(event.type))return fail(403,'forbidden');
     sql='SELECT auditar_sst.treatment_post($1::uuid,$2,$3::jsonb) AS result';args=[company,topic,JSON.stringify(event)];
    }else{
     if(typeof p.operationId!=='string'||!uuid.test(p.operationId))return fail(400,'invalid_operation');
     if(correction&&profile.role==='cliente')return fail(403,'forbidden');
     if(finding){
      if(Object.keys(p).some(k=>!['operationId','description'].includes(k))||typeof p.description!=='string'||!p.description.trim()||p.description.length>4000)return fail(400,'invalid_description');
      const hash=createHash('sha256').update(JSON.stringify(['submit_correction',company,finding,p.description])).digest('hex');
      sql='SELECT auditar_sst.submit_correction($1::uuid,$2::uuid,$3,$4::uuid,$5) AS result';args=[company,finding,p.description,p.operationId,hash];
     }else{
      if(Object.keys(p).some(k=>!['operationId','decision','reason'].includes(k))||!['approved','rejected'].includes(p.decision)||typeof (p.reason??'')!=='string'||(p.reason??'').length>4000||(p.decision==='rejected'&&!p.reason?.trim()))return fail(400,'invalid_decision');
      const hash=createHash('sha256').update(JSON.stringify(['review_correction',company,correction,p.decision,p.reason??''])).digest('hex');
      sql='SELECT auditar_sst.review_correction($1::uuid,$2::uuid,$3,$4,$5::uuid,$6) AS result';args=[company,correction,p.decision,p.reason??'',p.operationId,hash];
     }
    }
    const result=(await q(sql,args)).rows[0]?.result;
    if(!result||typeof result!=='object'||Array.isArray(result)||result.ok===false)return fail(503,'treatment_unavailable');
    return json(200,{ok:true,data:result});
   });
  }catch(e){
   const code=e?.code;
   if(code==='42501')return fail(403,'forbidden');
   if(code==='P0002')return fail(404,'not_found');
   if(['23505','23514'].includes(code))return fail(409,'operation_conflict');
   if(['22023','22007','22008'].includes(code))return fail(400,'invalid_request');
   return fail(503,'treatment_unavailable');
  }
 };
}
