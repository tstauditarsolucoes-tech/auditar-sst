import {createDirectorRuntime,isDirectorAdminMethod} from './original-director-runtime.mjs';
// QA only: the complete original client panel (same assets and data reads as the
// Neon homologation deployment 52) served by the Fly central. Fixed statements,
// opaque short sessions, no fallback to Apps Script and no production use.
import {createHash,randomBytes} from 'node:crypto';
import {isIP} from 'node:net';
import {loadEmbeddedOriginalUi} from '../central_neon/original-ui-candidate-v1.mjs';
import {readGroupManualCatalog} from './original-group-manual.mjs';
import {createLegacyReadRouter} from '../central_neon/legacy-read-router-v1.mjs';
import {isReportExtension,runReportExtension} from '../central_neon/original-report-extension-v1.mjs';
import {isPanelAction,panelActionMaxBytes,createPanelActions,PanelActionError,patchEvidencePhotoUpload,patchClientAccessHtml,patchClientAccessJs} from './original-panel-actions.mjs';

const QA_APP='auditar-sst-qa';
const QA_ORIGIN='https://auditar-sst-qa.fly.dev';
const jsonHeaders={'Cache-Control':'private, no-store','X-Content-Type-Options':'nosniff','X-Robots-Tag':'noindex, nofollow'};
const reply=(status,data)=>Response.json(data,{status,headers:jsonHeaders});
const fail=(status,message)=>reply(status,{ok:false,message});
const sha256=value=>createHash('sha256').update(value).digest('hex');
const uuidRe=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const catalogMethods=['clientPortalStartData','clientPortalData','clientPortalCompanyData'];

export function fullPanelEnabled(env,app){
 if(env.SST_ORIGINAL_FULL_PANEL_QA===undefined)return false;
 if(env.SST_ORIGINAL_FULL_PANEL_QA!=='true'||app!==QA_APP||env.FLY_APP_NAME!==QA_APP||env.SST_ENVIRONMENT!=='homologacao')throw Error('full_panel_not_allowed');
 return true;
}

// Paths the original index.html loads. The panel page itself lives at /cliente.
const assetPaths=new Map([['/cliente','/'],['/cliente/','/'],['/cliente-original.js','/cliente-original.js'],['/auditar-transport.js','/auditar-transport.js'],['/panel-professional-v15.css','/panel-professional-v15.css']]);
export async function createFullPanelPage({source,firstAccess=false,firstAccessLabel='Primeiro acesso de homologação'}){
 const serve=loadEmbeddedOriginalUi({source,compatibilityReady:true,environment:'homologacao',navigationFix:true,priorityCenter:true,professional:true});
 const files=new Map();
 for(const path of new Set(assetPaths.values())){
  const r=serve(new Request(QA_ORIGIN+path));
  if(!r)throw Error('original_ui_missing');
  let data=Buffer.from(await r.arrayBuffer());
  if(path==='/'&&firstAccess){
   const html=data.toString('utf8'),re=/(<form id="loginForm">[\s\S]*?<\/form>)/;
   if(html.split(re).length!==3)throw Error('login_form_missing');
   if(!['Primeiro acesso de homologação','Primeiro acesso do cliente'].includes(firstAccessLabel))throw Error('first_access_label');
   data=Buffer.from(html.replace(re,'$1<p class="muted"><a href="/primeiro-acesso">'+firstAccessLabel+'</a></p>'));
  }
  // Client form: e-mail login, the client creates the password in Primeiro acesso.
  if(path==='/')data=Buffer.from(patchClientAccessHtml(data.toString('utf8')));
  // Evidence photos: JPEG conversion and privacy review before upload.
  if(path==='/cliente-original.js')data=Buffer.from(patchClientAccessJs(patchEvidencePhotoUpload(data.toString('utf8'))));
  const headers=[...r.headers].filter(([k])=>k!=='content-length');
  files.set(path,{headers,data});
 }
 return async(req,res,path)=>{
  const target=assetPaths.get(path);if(!target)return false;
  if(!['GET','HEAD'].includes(req.method)){res.statusCode=405;res.setHeader('Allow','GET, HEAD');res.end();return true;}
  const entry=files.get(target);
  for(const [k,v] of entry.headers)res.setHeader(k,v);
  res.setHeader('Content-Length',String(entry.data.length));
  res.statusCode=200;res.end(req.method==='HEAD'?undefined:entry.data);
  return true;
 };
}

async function readPayload(request,maxBytes){
 if(request.headers.get('content-type')?.split(';')[0].trim()!=='application/json'||!request.body||(request.headers.has('content-encoding')&&request.headers.get('content-encoding')!=='identity'))return null;
 const reader=request.body.getReader(),chunks=[];let n=0;
 try{
  while(true){const {done,value}=await reader.read();if(done)break;n+=value.byteLength;if(n>maxBytes){await reader.cancel();return null;}chunks.push(Buffer.from(value));}
  const p=JSON.parse(new TextDecoder('utf-8',{fatal:true}).decode(Buffer.concat(chunks,n)));
  return p&&typeof p==='object'&&!Array.isArray(p)&&Object.keys(p).length===2&&typeof p.method==='string'&&Array.isArray(p.args)&&(n<=4096||(p.method==='agDirectorSave'&&n<=5500)||isReportExtension(p.method)||(isPanelAction(p.method)&&n<=panelActionMaxBytes(p.method)))?p:null;
 }catch{return null;}finally{reader.releaseLock();}
}

const PANEL_SESSION_SECONDS=1800;
export function createFullPanelApi({origin=QA_ORIGIN,transaction,auth,jose,limitLogin,createMedia=null,groupManualBinding=null,directorEnabled=false}){
 if(typeof transaction!=='function'||typeof auth?.login!=='function'||typeof auth?.verify!=='function'||typeof jose?.decodeJwt!=='function'||typeof limitLogin!=='function')throw TypeError('full panel configuration required');
 const actions=createPanelActions({transaction,createMedia,groupManualBinding});
 const directors=directorEnabled===true&&origin===QA_ORIGIN?createDirectorRuntime(transaction,groupManualBinding):null;
 // Saved panel configuration (modules, Home, highlights, order) for companies the caller already sees.
 // Without the configuration migration the catalog is returned unchanged.
 const withPanelConfig=async(response,subject)=>{
  let data;try{data=await response.clone().json();}catch{return response;}
  const list=Array.isArray(data?.companies)?data.companies:data?.company&&typeof data.company==='object'?[data.company]:[];
  const ids=[...new Set(list.map(c=>c?.id).filter(id=>typeof id==='string'&&uuidRe.test(id)))].slice(0,500);
  if(!ids.length)return response;
  // Each extra is optional: without its migration the catalog keeps the rest.
  const extra=async(statement,args,key)=>{try{const r=await transaction(subject,async q=>(await q(statement,args)).rows[0]?.result?.[key]);return r&&typeof r==='object'&&!Array.isArray(r)?r:null;}catch{return null;}};
  const configs=await extra('SELECT auditar_sst.original_panel_config_v1($1,NULL,$2::jsonb,NULL) AS result',['read_many',JSON.stringify(ids)],'configs');
  // Agenda, documents, incidents and requests of the original modules.
  const records=await extra('SELECT auditar_sst.original_management_record_v1($1,$2::uuid,$3::jsonb) AS result',['read_many',null,JSON.stringify(ids)],'records');
  if(!configs&&!records)return response;
  for(const c of list){
   if(!c)continue;
   if(configs&&configs[c.id]&&typeof configs[c.id]==='object'&&!Array.isArray(configs[c.id]))c.panelConfig=configs[c.id];
   if(records&&records[c.id]&&typeof records[c.id]==='object'&&!Array.isArray(records[c.id]))c.managementRecords=records[c.id];
  }
  return reply(200,data);
 };
 const session=(subject,mode,h,ttl=null)=>transaction(subject,async q=>(await q('SELECT auditar_sst.original_panel_session_v1($1,$2,$3::integer) AS result',[mode,h,ttl])).rows[0]?.result);
 // A non-client must not abort the transaction used for the admin check.
 const clientProfile=async(subject,email)=>{try{return await transaction(subject,async q=>(await q('SELECT auditar_sst.original_client_login_profile_v1($1) AS result',[email])).rows[0]?.result);}catch(e){if(e?.code==='42501')return null;throw e;}};
 const deviceProfile=async subject=>{try{return await transaction(subject,async q=>(await q('SELECT auditar_sst.device_session() AS result',[])).rows[0]?.result);}catch(e){if(e?.code==='42501')return null;throw e;}};
 return async request=>{
  const u=new URL(request.url);if(u.pathname!=='/api/legacy')return null;
  if(u.origin!==origin||request.headers.get('origin')!==origin)return fail(403,'Acesso não autorizado.');
  if(request.method!=='POST'||u.search)return fail(405,'Solicitação inválida.');
  const token=/^Bearer ([0-9a-f]{64})$/.exec(request.headers.get('authorization')??'')?.[1];
  const p=await readPayload(request,token?2900000:4096);if(!p)return fail(400,'Solicitação inválida.');
  const login=p.method==='agUnifiedLogin',logout=['agLogout','clientPortalLogout'].includes(p.method);
  if(login){
   if(request.headers.has('authorization')||p.args.length!==2||typeof p.args[0]!=='string'||p.args[0].length>254||!p.args[0].trim()||typeof p.args[1]!=='string'||p.args[1].length<1||p.args[1].length>128)return fail(400,'Credenciais inválidas.');
  }else if(!token)return fail(401,'Sessão inválida ou expirada.');
  if(logout&&p.args.length!==0)return fail(400,'Solicitação inválida.');
  try{
   if(login){
    const email=p.args[0].trim().toLowerCase();
    if(await limitLogin({request,email})!==true)return fail(429,'Muitas tentativas. Aguarde antes de tentar novamente.');
    const s=await auth.login(email,p.args[1]);
    if(!s||typeof s.subject!=='string'||await auth.verify(s.token)!==s.subject)return fail(401,'Credenciais inválidas.');
    // Previous lifetime, tied to the provider token: kept only for a database
    // without the sliding-session migration (20261228).
    const claims=jose.decodeJwt(s.token),legacyTtl=Math.min(600,Math.floor(claims.exp-Date.now()/1000)-5);
    if(!Number.isInteger(legacyTtl)||legacyTtl<1)return fail(401,'Sessão inválida.');
    let profile=await clientProfile(s.subject,email);
    if(profile?.ok!==true||profile.role!=='cliente'){
     const d=await deviceProfile(s.subject);
     // Only Auditar global administrators besides individual clients, as in deployment 52.
     profile=d?.ok===true&&d.role==='admin'&&d.globalLegacyAccess===true?d:null;
    }
    if(!profile&&directors)profile=await directors.profile(s.subject,email);
    if(!profile||profile.account!==s.subject||typeof profile.name!=='string')return fail(403,'Acesso não autorizado.');
    const bearer=randomBytes(32).toString('hex');
    // 30 minutes without use; the database slides it on use, up to 12 hours after login.
    let issued;
    if(profile.role==='grupo')issued=await directors.issue(s.subject,sha256(bearer));
    else try{issued=await session(s.subject,'issue',sha256(bearer),PANEL_SESSION_SECONDS);}
    catch(e){if(e?.code!=='22023')throw e;issued=await session(s.subject,'issue',sha256(bearer),legacyTtl);}
    if(issued?.ok!==true)return fail(503,'Central indisponível.');
    return reply(200,{ok:true,token:bearer,portalMode:profile.role==='grupo'?'group':'individual',user:{name:profile.name,role:profile.role}});
   }
   if(logout){if(directors)await directors.revoke(sha256(token));if((await session('','revoke',sha256(token)))?.ok!==true)return fail(503,'Central indisponível.');return reply(200,{ok:true});}
   // Director bearer resolves only in its private session store. An explicit
   // allowlist prevents any fall-through to the existing client/ADM routes.
   if(directors){
    const d=await directors.resolve(sha256(token));
    if(d?.ok===true&&typeof d.subject==='string'&&d.subject){
     try{return reply(200,await directors.read(d.subject,p.method,p.args,sha256(token)));}
     catch(e){return fail(e.status??(e.code==='P0002'?404:e.code==='42501'?403:e.code==='22023'?400:503),e.status?e.message:'Consulta indisponível para este perfil.');}
    }
   }
   const verify=async t=>{if(t!==token)throw Error('invalid token');const s=await session('','resolve',sha256(t));if(s?.ok!==true||typeof s.subject!=='string'||!s.subject)throw Error('invalid session');return s.subject;};
   if(isDirectorAdminMethod(p.method)){
    if(!directors)return fail(404,'Função indisponível.');
    let subject;try{subject=await verify(token);}catch{return fail(401,'Sessão inválida.');}
    try{return reply(200,await directors.admin(subject,p.method,p.args));}catch(e){return fail(e.status??(e.code==='42501'?403:e.code==='23505'?409:e.code==='P0002'?404:e.code==='22023'?400:503),e.status?e.message:'Não foi possível atualizar o acesso da diretoria. Confira os dados e o perfil.');}
   }
   if(isPanelAction(p.method)){
    let subject;try{subject=await verify(token);}catch{return fail(401,'Sessão inválida.');}
    try{const response=reply(200,await actions({method:p.method,args:p.args,subject}));return p.method==='agUnitPortalData'?await withPanelConfig(response,subject):response;}catch(e){if(e instanceof PanelActionError)return fail(e.status,e.message);throw e;}
   }
   if(isReportExtension(p.method)){let subject;try{subject=await verify(token);}catch{return fail(401,'Sessão inválida.');}return await runReportExtension({payload:p,subject,transaction});}
   const catalog=catalogMethods.includes(p.method),groupCatalog=p.method==='agBootstrap';let subject=null;
   if(catalog||groupCatalog){try{subject=await verify(token);}catch{return fail(401,'Sessão inválida.');}}
   const router=createLegacyReadRouter({verify,transaction,enabled:true,tokenFormat:'opaque'});
   const response=await router(new Request(u.href,{method:'POST',headers:{Origin:origin,Authorization:'Bearer '+token,'Content-Type':'application/json'},body:JSON.stringify(p)}));
   if(groupCatalog&&response.status===200){
    const data=await response.json();
    if(data?.ok!==true)return reply(200,data);
    const manual=await readGroupManualCatalog({transaction,subject,binding:groupManualBinding});
    const combined={...data,...manual,directorAvailable:!!directors};
    if(Buffer.byteLength(JSON.stringify(combined))>8*1024*1024)return fail(503,'Resposta excede limite de homologação.');
    return reply(200,combined);
   }
   return catalog&&response.status===200?await withPanelConfig(response,subject):response;
  }catch(e){return fail(e?.code==='42501'?403:e?.code==='54000'?429:503,e?.code==='42501'?'Acesso não autorizado.':e?.code==='54000'?'Limite de sessões atingido.':'Central indisponível.');}
 };
}

// Node adapter for POST /api/legacy behind the Fly proxy.
export function createLegacyHttp(handle,{origin=QA_ORIGIN,clientIps,maxBytes=2900000}){
 if(typeof handle!=='function'||typeof clientIps?.set!=='function')throw TypeError('invalid_legacy_http');
 const host=new URL(origin).host;let active=0;
 return async(req,res)=>{
  const done=(status,message)=>{res.statusCode=status;res.setHeader('Content-Type','application/json; charset=utf-8');res.setHeader('Cache-Control','private, no-store');res.setHeader('Connection','close');res.end(JSON.stringify({ok:false,message}));};
  if(req.method!=='POST')return done(405,'Solicitação inválida.');
  if(req.url!=='/api/legacy')return done(405,'Solicitação inválida.');
  const raw=new Map();
  for(let i=0;i<req.rawHeaders.length;i+=2){const k=req.rawHeaders[i].toLowerCase();if(raw.has(k)&&['host','origin','authorization','content-type','content-length','fly-client-ip'].includes(k))return done(400,'Solicitação inválida.');raw.set(k,req.rawHeaders[i+1]);}
  if(raw.get('host')!==host||raw.get('origin')!==origin)return done(403,'Acesso não autorizado.');
  const ip=raw.get('fly-client-ip');if(!ip||!isIP(ip))return done(403,'Acesso não autorizado.');
  if(raw.has('content-encoding')&&raw.get('content-encoding')!=='identity')return done(415,'Formato inválido.');
  if(raw.get('content-type')?.split(';')[0].trim()!=='application/json')return done(415,'Formato inválido.');
  const length=raw.get('content-length');
  if(length!==undefined&&(!/^\d+$/.test(length)||Number(length)>maxBytes))return done(413,'Solicitação muito grande.');
  if(active>=4)return done(503,'Central ocupada. Tente novamente.');
  active++;
  try{
   const chunks=[];let size=0;
   for await(const chunk of req){size+=chunk.length;if(size>maxBytes)return done(413,'Solicitação muito grande.');chunks.push(Buffer.from(chunk));}
   if(!size)return done(400,'Solicitação inválida.');
   const headers=new Headers({Origin:origin,'Content-Type':'application/json'});
   if(raw.has('authorization'))headers.set('Authorization',raw.get('authorization'));
   const request=new Request(origin+'/api/legacy',{method:'POST',headers,body:Buffer.concat(chunks,size)});
   clientIps.set(request,ip);
   const result=await handle(request);
   if(!(result instanceof Response))return done(404,'Função indisponível.');
   const bytes=Buffer.from(await result.arrayBuffer());
   res.statusCode=result.status;
   res.setHeader('Content-Type',result.headers.get('content-type')??'application/json; charset=utf-8');
   res.setHeader('Cache-Control','private, no-store');res.setHeader('X-Robots-Tag','noindex, nofollow');
   res.setHeader('Content-Length',String(bytes.length));res.end(bytes);
  }catch{if(!res.headersSent)done(503,'Central indisponível.');}
  finally{active--;}
 };
}
