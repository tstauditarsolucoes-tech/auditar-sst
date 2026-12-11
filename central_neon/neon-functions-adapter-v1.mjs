// Neon hosting adapter: default closed, no injected owner credentials.
import {createOriginalReportEmailHistoryRouter} from './original-report-email-history-v1.mjs';
import {createOriginalReportEmailHost} from './original-report-email-host-v1.mjs';
import {createOriginalReportEmailRouter} from './original-report-email-router-v1.mjs';
import {createNativeRuntimeCore} from './native-runtime-core.mjs';
import {createCentralRegistrationHandler} from './registration-central-qa-v1.mjs';
import {createOriginalAiHost} from './original-ai-host-v2.mjs';
import {createNeonAuthAdapter} from './neon-auth-adapter.mjs';
import {postgresOptions} from './native-hosting.mjs';
import {checkNativeDatabase} from './native-preflight.mjs';
import {createSstDatabase} from './native-infrastructure.mjs';
import {createExternalReportObjectBridge} from './external-report-object-bridge-v1.mjs';
import {createExternalPhotoObjectBridge} from './external-photo-object-bridge-v1.mjs';
import {createInternalMediaObjectBridge} from './internal-correction-media-object-bridge-v1.mjs';
import {createLegacyReadRouter} from './legacy-read-router-v1.mjs';
import {createKnowledgeReportsRouter} from './knowledge-reports-router.mjs';
import {createPostgresMediaRoute} from './private-media-postgres.mjs';
const branch='br-noisy-mode-bess53yc';
const origin='https://br-noisy-mode-bess53yc-auditarsst.compute.c-9.us-east-2.aws.neon.tech';
const objectRoute=/^\/api\/v1\/companies\/([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})\/external-reports\/([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})\/storage-check$/;
const photoRoute=/^\/api\/v1\/companies\/([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})\/findings\/([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})\/external-photos\/([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})\/storage-check$/;
const internalRoute=/^\/api\/v1\/companies\/([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})\/inspections\/([A-Za-z0-9_-]{1,120})\/media\/(photo|pdf)\/([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})\/storage-check$/;
const correctionRoute=/^\/api\/v1\/companies\/([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})\/findings\/([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})\/correction-evidence\/([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})\/(before|after)\/storage-check$/;
const storageEndpoint='https://br-noisy-mode-bess53yc.storage.c-9.us-east-2.aws.neon.tech';
const headers={'Cache-Control':'private, no-store','X-Content-Type-Options':'nosniff','X-Robots-Tag':'noindex, nofollow'};
const reply=(status,data)=>Response.json(data,{status,headers});
async function readConfirmation(request){
 if(request.headers.get('content-type')?.split(';')[0].trim()!=='application/json'||!request.body||(request.headers.has('content-encoding')&&request.headers.get('content-encoding')!=='identity'))return false;
 const reader=request.body.getReader();let size=0;const chunks=[];
 try{while(true){const {done,value}=await reader.read();if(done)break;size+=value.byteLength;if(size>256){await reader.cancel();return false;}chunks.push(Buffer.from(value));}
 const p=JSON.parse(new TextDecoder('utf-8',{fatal:true}).decode(Buffer.concat(chunks,size)));
 return p!==null&&typeof p==='object'&&!Array.isArray(p)&&Object.keys(p).length===1&&p.confirmedNewDataSource===true;
 }catch{return false;}finally{reader.releaseLock();}
}
export function createNeonFunctionsHandler({env,Pool,jose,preflight=checkNativeDatabase,makeRuntime=createNativeRuntimeCore,makeAuth=createNeonAuthAdapter,makeObjectStorage=null,makeObjectBridge=createExternalReportObjectBridge,makePhotoBridge=createExternalPhotoObjectBridge,makeInternalBridge=createInternalMediaObjectBridge,makeDatabase=createSstDatabase,makeLegacyRead=createLegacyReadRouter,aiPrivacyPolicy=null,aiPgrResolver=null,makeAiHost=createOriginalAiHost,makeKnowledge=createKnowledgeReportsRouter,reportMailTransport=null,reportMailFetcher=fetch}){
 let auth;
 const registration=createCentralRegistrationHandler({env,Pool,jose,preflight,makeAuth,makeDatabase});
 return async request=>{
  const u=new URL(request.url);
  if(u.origin!==origin)return reply(403,{ok:false,error:'invalid_origin'});
  const registrationResponse=await registration(request);
  if(registrationResponse)return registrationResponse;
  const enabled=env.NEON_BRANCH_ID===branch&&env.SST_ENVIRONMENT==='homologacao'&&env.SST_NATIVE_ENABLED==='true'&&env.SST_NEON_FUNCTIONS_ENABLED==='true';
  if(['/', '/api/health','/api/v1/health'].includes(u.pathname)&&!u.search&&request.method==='GET')return reply(200,{ok:true,service:'auditar-sst',environment:'homologacao',host:'neon-functions',revision:'native-qa-v1',configured:enabled,apiEnabled:false,storageEnabled:false});
  // The only write pilot is an explicitly enabled shadow-copy verification.
  const objectMatch=objectRoute.exec(u.pathname),photoMatch=photoRoute.exec(u.pathname);
  const internalMatch=internalRoute.exec(u.pathname),correctionMatch=correctionRoute.exec(u.pathname);
  const storageMatch=objectMatch??photoMatch??internalMatch??correctionMatch;
  const legacyRead=u.pathname==='/api/legacy';
  const knowledgeRead=u.pathname==='/api/v1/knowledge/models';
  const syncCaps=u.pathname==='/api/v1/sync/capabilities';
  const syncMatch=/^\/api\/v1\/companies\/([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})\/sync\/(pull|push)$/.exec(u.pathname);
  const syncQa=syncCaps||!!syncMatch;
  const rondaPhoto=/^\/api\/v1\/companies\/([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})\/media\/photo\/ronda-[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.exec(u.pathname);
  const scopedQa=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(env.SST_SYNC_QA_COMPANY??'');
  const reportHistoryMatch=/^\/api\/v1\/companies\/([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})\/reports\/email\/history$/.exec(u.pathname);
  const reportEmailMatch=/^\/api\/v1\/companies\/([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})\/reports\/email$/.exec(u.pathname);
  const aiMatch=/^\/api\/v1\/companies\/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\/ai\/assistant$/.test(u.pathname);
  if((u.pathname!=='/api/v1/device/session'&&!storageMatch&&!legacyRead&&!aiMatch&&!reportEmailMatch&&!reportHistoryMatch&&!knowledgeRead&&!syncQa&&!rondaPhoto)||(!knowledgeRead&&!syncMatch&&!rondaPhoto&&u.search))return reply(404,{ok:false,error:'pilot_route_not_available'});
  if(knowledgeRead&&([...u.searchParams.keys()].some(k=>!['cursor','limit'].includes(k))||['cursor','limit'].some(k=>u.searchParams.getAll(k).length>1)))return reply(400,{ok:false,error:'invalid_pagination'});
  if(rondaPhoto&&(env.SST_RONDA_PHOTO_QA!=='true'||!scopedQa||rondaPhoto[1]!==env.SST_SYNC_QA_COMPANY))return reply(503,{ok:false,error:'homologation_disabled'});
  if(rondaPhoto&&([...u.searchParams.keys()].some(k=>k!=='epoch')||u.searchParams.getAll('epoch').length!==1))return reply(400,{ok:false,error:'invalid_sync_parameters'});
  if(syncQa&&(env.SST_SYNC_HOST_QA!=='true'||!scopedQa||(syncMatch&&syncMatch[1]!==env.SST_SYNC_QA_COMPANY)))return reply(503,{ok:false,error:'homologation_disabled'});
  if(syncMatch&&([...u.searchParams.keys()].some(k=>!(syncMatch[2]==='pull'?['epoch','sinceVersion','limit']:['epoch']).includes(k))||[...new Set(u.searchParams.keys())].some(k=>u.searchParams.getAll(k).length!==1)))return reply(400,{ok:false,error:'invalid_sync_parameters'});
  if(!enabled||(knowledgeRead&&env.SST_KNOWLEDGE_READ_QA!=='true')||(objectMatch&&env.SST_EXTERNAL_REPORT_OBJECTS!=='true')||(photoMatch&&env.SST_EXTERNAL_PHOTO_OBJECTS!=='true')||(internalMatch&&env.SST_INTERNAL_MEDIA_OBJECTS!=='true')||(correctionMatch&&env.SST_CORRECTION_MEDIA_OBJECTS!=='true')||(legacyRead&&env.SST_LEGACY_READ_QA!=='true')||(reportHistoryMatch&&env.SST_ORIGINAL_REPORT_EMAIL_HISTORY_QA!=='true')||(reportEmailMatch&&env.SST_ORIGINAL_REPORT_EMAIL_QA!=='true')||(aiMatch&&env.SST_ORIGINAL_AI_QA!=='true'))return reply(503,{ok:false,error:'homologation_disabled'});
  if(rondaPhoto?!['GET','PUT'].includes(request.method):request.method!==((storageMatch||legacyRead||aiMatch||reportEmailMatch||syncMatch?.[2]==='push')?'POST':'GET'))return reply(405,{ok:false,error:'method_not_allowed'});
  if(request.headers.has('origin')&&request.headers.get('origin')!==origin)return reply(403,{ok:false,error:'invalid_origin'});
  if(!/^Bearer [A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/.test(request.headers.get('authorization')??'')||(request.headers.get('authorization')??'').length>8200)return reply(401,{ok:false,error:'authentication_required'});
  let pool,storage,subject;
  try{
   // Reject invalid JWT before touching any database connection.
   if(!auth)auth=makeAuth({baseUrl:env.SST_AUTH_BASE_URL,jwksUrl:env.SST_AUTH_JWKS_URL,issuer:env.SST_AUTH_ISSUER,audience:env.SST_AUTH_AUDIENCE,algorithms:env.SST_AUTH_ALGORITHMS?.split(',').map(x=>x.trim()),origin:env.SST_AUTH_ORIGIN,jose});
   try{subject=await auth.verify(request.headers.get('authorization').slice(7));if(typeof subject!=='string'||!subject.trim()||subject.length>512)throw Error('invalid subject');}catch{return reply(401,{ok:false,error:'authentication_required'});}
   const emailHost=reportEmailMatch?createOriginalReportEmailHost({env,origin,createTransport:reportMailTransport,fetcher:reportMailFetcher}):null;
   if(reportEmailMatch&&(!emailHost||!await emailHost.allowRequest({subject,company:reportEmailMatch[1]})))return reply(503,{ok:false,code:'EMAIL_NOT_CONFIGURED',message:'Envio controlado indisponível.'});
   if(storageMatch&&!await readConfirmation(request))return reply(400,{ok:false,error:'confirmation_required'});
   // Explicit SST_DATABASE_URL only; never DATABASE_URL provided as neondb_owner.
   const options=postgresOptions(env.SST_DATABASE_URL);
   if((await preflight({env,Pool})).ok!==true)return reply(503,{ok:false,error:'database_preflight_failed'});
   pool=new Pool({...options,max:1});
   if(reportHistoryMatch){
    const {transaction}=makeDatabase(pool);
    return await createOriginalReportEmailHistoryRouter({enabled:true,origin,transaction,verify:async token=>{if(token!==request.headers.get('authorization').slice(7))throw Error('token mismatch');return subject;}})(request);
   }
   if(reportEmailMatch){
    const {transaction}=makeDatabase(pool);
    return await createOriginalReportEmailRouter({enabled:true,...emailHost,transaction,verify:async token=>{if(token!==request.headers.get('authorization').slice(7))throw Error('token mismatch');return subject;}})(request);
   }
   if(rondaPhoto){
    const {transaction}=makeDatabase(pool);
    return await createPostgresMediaRoute({verify:async token=>{if(token!==request.headers.get('authorization').slice(7))throw Error('token mismatch');return subject;},transaction,syncEpoch:env.SST_SYNC_EPOCH,allowRondaPhoto:true})(request);
   }
   if(syncQa){
    // Only an independently configured synthetic QA company is reachable.
    // PostgreSQL checks the Web company gate again for Web writes.
    const runtime=makeRuntime({env:{...env,SST_MANAGEMENT_DRAFT:'false',SST_MANAGEMENT_CHECK:'false',SST_PDF_TEXT_EXTRACTION:'false'},pool,jose,extractPdf:null,trustedClientIp:()=>null});
    return await runtime(request)??reply(404,{ok:false,error:'not_found'});
   }
   if(knowledgeRead){
    const {transaction}=makeDatabase(pool);
    // Existing read contract only; the SQL receives changes:[] and is forced read-only.
    const readonly=async(s,fn)=>transaction(s,async q=>{await q('SET TRANSACTION READ ONLY',[]);return fn(q);});
    return await makeKnowledge({verify:async token=>{if(token!==request.headers.get('authorization').slice(7))throw Error('token mismatch');return subject;},transaction:readonly})(request);
   }
   if(legacyRead){
    const {transaction}=makeDatabase(pool);
    return await makeLegacyRead({verify:async token=>{if(token!==request.headers.get('authorization').slice(7))throw Error('token mismatch');return subject;},transaction,enabled:true})(request);
   }
   if(storageMatch){
    if(typeof makeObjectStorage!=='function'||env.AWS_ENDPOINT_URL_S3?.replace(/\/$/,'')!==storageEndpoint||env.AWS_REGION!=='us-east-2'||!env.AWS_ACCESS_KEY_ID||!env.AWS_SECRET_ACCESS_KEY)return reply(503,{ok:false,error:'storage_unavailable'});
    storage=makeObjectStorage({endpoint:storageEndpoint,region:'us-east-2',accessKeyId:env.AWS_ACCESS_KEY_ID,secretAccessKey:env.AWS_SECRET_ACCESS_KEY});
    const {transaction}=makeDatabase(pool);
    if(internalMatch||correctionMatch){
     const bridge=makeInternalBridge({transaction,storage,enabled:true});
     const scope=internalMatch?{company:internalMatch[1],recordId:internalMatch[2],kind:internalMatch[3],assetId:internalMatch[4]}:{company:correctionMatch[1],findingId:correctionMatch[2],correctionId:correctionMatch[3],kind:correctionMatch[4]};
     return reply(200,await bridge({subject,...scope,confirmedNewDataSource:true}));
    }
    if(photoMatch){
     const bridge=makePhotoBridge({transaction,storage,enabled:true});
     return reply(200,await bridge({subject,company:photoMatch[1],findingId:photoMatch[2],assetId:photoMatch[3],confirmedNewDataSource:true}));
    }
    const bridge=makeObjectBridge({transaction,storage,enabled:true});
    return reply(200,await bridge({subject,company:objectMatch[1],reportId:objectMatch[2],confirmedNewDataSource:true}));
   }
   let originalAi=null;
   if(aiMatch){
    const {transaction}=makeDatabase(pool);
    originalAi=makeAiHost({env,transaction,approvePayload:aiPrivacyPolicy,resolvePgr:aiPgrResolver});
    if(!originalAi)return reply(503,{ok:false,code:'AI_NOT_CONFIGURED',message:'IA em homologação.'});
   }
   const runtime=makeRuntime({originalAi,env:{...env,SST_MANAGEMENT_DRAFT:'false',SST_MANAGEMENT_CHECK:'false',SST_PDF_TEXT_EXTRACTION:'false'},pool,jose,extractPdf:null,trustedClientIp:()=>null});
   return await runtime(request)??reply(404,{ok:false,error:'not_found'});
  }catch(e){const status=e?.code==='42501'?403:e?.code==='P0002'?404:['23514','54000','23505'].includes(e?.code)?409:503;return reply(status,{ok:false,error:status===403?'forbidden':status===404?'not_found':status===409?'object_conflict_or_limit':'central_unavailable'});}
  finally{if(storage)try{await storage.close?.();}catch{}if(pool)try{await pool.end();}catch{}}
 };
}
