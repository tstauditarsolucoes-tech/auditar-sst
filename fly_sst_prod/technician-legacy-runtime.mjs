// Ações antigas do app do técnico na Central nova (homologação do Fly).
// O app manda a mesma carga que mandava ao transporte antigo, sem o campo
// "action" e sem token; o nome da ação vem no caminho e só as ações desta
// tabela existem. Cada uma vira uma função SQL fechada, rodada como o técnico
// verificado pelo token. A resposta é a mesma JSON {ok, ...} que a tela já lê.
export const TECHNICIAN_LEGACY_PREFIX='/api/v1/technician/legacy/';
const QA_APP='auditar-sst-qa';
const ACTIONS=new Map([
 // Agenda (feature_sources/OperationalAgendaV1.gs): list, create, status, technicians.
 ['agenda_tecnicos_v1',{limit:16384,sql:'SELECT auditar_sst.technician_agenda_v1($1,$2::jsonb) AS result',
  args:({operation,...rest})=>typeof operation==='string'&&operation.length>0&&operation.length<=40?[operation,JSON.stringify(rest)]:null}],
 // Tratativas (feature_sources/ClientPortalTreatments_v1.gs): inbox, topics, list, post,
 // over the central's own treatment_events (the same the client panel uses).
 ['client_treatment_v2',{limit:16384,sql:'SELECT auditar_sst.technician_treatment_v1($1,$2::jsonb) AS result',
  args:({mode,...rest})=>typeof mode==='string'&&mode.length>0&&mode.length<=20?[mode,JSON.stringify(rest)]:null}],
 // The old diary permits up to 84k characters; allow UTF-8 expansion.
 ['worksite_followup_sync_v1',{limit:300000,sql:'SELECT auditar_sst.technician_worksite_followup_v1($1,$2::jsonb) AS result',
  args:({mode='read',...rest})=>typeof mode==='string'&&mode.length<=40?[mode,JSON.stringify(rest)]:null}],
 // One atomic batch of up to 250 companies; no business group/panel writes.
 ['company_groups_sync_v1',{limit:512000,sql:'SELECT auditar_sst.technician_company_groups_v1($1::jsonb) AS result',
  args:body=>[JSON.stringify(body)]}],
]);
// A token or the old action field inside the body is a client bug: never stored.
const FORBIDDEN=new Set(['action','authToken','sessionToken','accessToken','syncKey','apiKey','password','authorization','token']);
const headers={'Cache-Control':'private, no-store','X-Content-Type-Options':'nosniff','X-Robots-Tag':'noindex, nofollow'};
const scopedActions=new Set(['worksite_followup_sync_v1','company_groups_sync_v1']);
const scopedErrors={
 forbidden:['FORBIDDEN','Sem permissão para esta operação.'],
 authentication_required:['AUTH_REQUIRED','Entre novamente com sua conta da Auditar.'],
 invalid_request:['INVALID_INPUT','Solicitação inválida. Confira os campos.'],
 payload_too_large:['PAYLOAD_TOO_LARGE','O conteúdo excede o limite de compartilhamento.'],
 invalid_content_type:['INVALID_INPUT','Formato de solicitação inválido.'],
 method_not_allowed:['BAD_ACTION','Operação não autorizada.'],
 central_unavailable:['CENTRAL_UNAVAILABLE','Central indisponível. Tente novamente.'],
 busy:['CENTRAL_UNAVAILABLE','Central ocupada. Tente novamente.'],
 operational_api_disabled:['CENTRAL_UNAVAILABLE','Central indisponível. Tente novamente.'],
 encoding_unsupported:['INVALID_INPUT','Codificação de solicitação inválida.'],
};
export function technicianLegacyErrorBody(path,error){
 if(!scopedActions.has(technicianLegacyAction(path)))return {ok:false,error};
 const [code,message]=scopedErrors[error]??['INVALID_INPUT','Solicitação inválida.'];
 return {ok:false,code,message};
}
function actionFailure(name,status,error){
 return Response.json(technicianLegacyErrorBody(TECHNICIAN_LEGACY_PREFIX+name,error),{status,headers});
}

export function technicianLegacyAction(path){
 if(typeof path!=='string'||!path.startsWith(TECHNICIAN_LEGACY_PREFIX))return null;
 const name=path.slice(TECHNICIAN_LEGACY_PREFIX.length);
 return ACTIONS.has(name)?name:null;
}
// Method admitted by the public stage for a legacy action path, or null.
export function technicianLegacyRouteMethod(path,_requested){
 return technicianLegacyAction(path)?'POST':null;
}
export function technicianLegacyBodyLimit(path){
 const name=technicianLegacyAction(path);
 return name?ACTIONS.get(name).limit:0;
}
export function technicianLegacyConfiguration(env,app){
 const flag=env.SST_TECH_LEGACY_QA;
 if(flag===undefined)return null;
 if(flag!=='true'||app!==QA_APP||env.FLY_APP_NAME!==QA_APP||env.SST_ENVIRONMENT!=='homologacao'||env.SST_IDENTITY_SYNC_STAGE!=='true')
  throw Error('technician_legacy_not_configured');
 return {};
}
async function readJson(request,limit){
 const reader=request.body?.getReader();
 if(!reader)return {error:400};
 const chunks=[];let n=0;
 try{
  while(true){const {done,value}=await reader.read();if(done)break;n+=value.byteLength;if(n>limit){await reader.cancel();return {error:413};}chunks.push(Buffer.from(value));}
  return {value:JSON.parse(new TextDecoder('utf-8',{fatal:true}).decode(Buffer.concat(chunks,n)))};
 }catch{return {error:400};}finally{reader.releaseLock();}
}
export function createFlyTechnicianLegacy({verify,transaction,origin}){
 if(typeof verify!=='function'||typeof transaction!=='function'||typeof origin!=='string')throw TypeError('technician legacy configuration required');
 return async request=>{
  const u=new URL(request.url);
  if(!u.pathname.startsWith(TECHNICIAN_LEGACY_PREFIX))return null;
  const name=technicianLegacyAction(u.pathname);
  const reject=(status,error)=>actionFailure(name,status,error);
  if(u.origin!==origin||u.search||u.hash||request.headers.has('origin')&&request.headers.get('origin')!==origin)return reject(403,'forbidden');
  if(!name)return reject(404,'not_found');
  if(request.method!=='POST')return reject(405,'method_not_allowed');
  if(request.headers.get('content-type')?.split(';')[0].trim()!=='application/json')return reject(415,'invalid_content_type');
  const token=/^Bearer ([A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+)$/.exec(request.headers.get('authorization')??'')?.[1];
  if(!token||token.length>8192)return reject(401,'authentication_required');
  let subject;
  try{subject=await verify(token);if(typeof subject!=='string'||!subject.trim()||subject.length>512||subject.includes('\0'))throw Error();}catch{return reject(401,'authentication_required');}
  const action=ACTIONS.get(name);
  const read=await readJson(request,action.limit);
  if(read.error)return reject(read.error,read.error===413?'payload_too_large':'invalid_request');
  const body=read.value;
  if(!body||typeof body!=='object'||Array.isArray(body)||Object.keys(body).some(k=>FORBIDDEN.has(k)))return reject(400,'invalid_request');
  const args=action.args(body);
  if(!args)return reject(400,'invalid_request');
  try{
   const result=await transaction(subject,async q=>(await q(action.sql,args)).rows[0]?.result);
   if(!result||typeof result!=='object'||Array.isArray(result)||typeof result.ok!=='boolean')return reject(503,'central_unavailable');
   return Response.json(result,{status:200,headers});
  }catch(e){
   return e?.code==='42501'?reject(403,'forbidden'):['22P02','22P05','22023'].includes(e?.code)?reject(400,'invalid_request'):reject(503,'central_unavailable');
  }
 };
}
