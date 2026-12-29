// Original Central identity, sync and explicitly gated private media.
// Registration, admin panel, AI and mail remain closed.
import {createSstDatabase,createLoginLimiter} from '../central_neon/native-infrastructure.mjs';
import {createNeonAuthAdapter} from '../central_neon/neon-auth-adapter.mjs';
import {createNativeRouter} from '../central_neon/native-router.mjs';
import {createClientLoginRouter} from '../central_neon/client-login-router.mjs';
import {createCipaMemberRouter} from '../central_neon/cipa-member-router.mjs';
import {productionConfig,productionPostgresOptions,APP,AUTH_BASE,ORIGIN,EPOCH} from './config.mjs';
import {createProductionMediaRoute,isOriginalMediaPath} from './production-media-runtime.mjs';
import {createClientPanelStage,clientPanelRouteMethod,clientPanelIsPath,clientPanelBodyLimit,validClientPanelQuery} from './client-panel-runtime.mjs';
import {adminPanelPath,adminEvidencePath,adminNativePath,adminRouteMethod,validAdminQuery,createAdminPanelStage,requireAdminProfile} from './admin-panel-runtime.mjs';
import {firstAccessPath,createFirstAccessStage,firstAccessConfiguration} from './first-access-runtime.mjs';
import {MAX_MEDIA_BYTES} from '../central_neon/private-media.mjs';
import {publicationMediaPath,createPublicationMediaStage} from './publication-media-runtime.mjs';
import {fullPanelEnabled,createFullPanelApi} from './original-panel-runtime.mjs';
import {CIPA_STAFF_PREFIX,cipaStaffConfiguration,createFlyCipaStaff} from './cipa-staff-runtime.mjs';
import {TECHNICAL_DOCUMENTS_PREFIX,technicalDocumentsConfiguration,createFlyTechnicalDocuments} from './technical-documents-runtime.mjs';
import {cipaMemberPath,cipaMemberConfiguration,createFlyCipaMember} from './cipa-member-runtime.mjs';
import {TECHNICIAN_LEGACY_PREFIX,technicianLegacyConfiguration,createFlyTechnicianLegacy} from './technician-legacy-runtime.mjs';
import {originalAiPath,originalAiConfiguration,createFlyOriginalAi} from './original-ai-runtime.mjs';
const authOrigin=new URL(AUTH_BASE).origin;
const methods=new Map([
 ['/api/v1/auth/device-login','POST'],
 ['/api/v1/device/session','GET'],
 ['/api/v1/sync/capabilities','GET'],
 ['/api/v1/panels/client/login','POST'],
 ['/api/v1/cipa/member/login','POST']
]);
const syncPath=/^\/api\/v1\/companies\/([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})\/sync\/(pull|push|publish-inspection|publication-preview|publication-media)$/;
const loginPaths=new Set([...methods].filter(([,m])=>m==='POST').map(([p])=>p));
const fail=(status,error)=>Response.json({ok:false,error},{status,headers:{'Cache-Control':'private, no-store','X-Content-Type-Options':'nosniff'}});
export function identityRoute(path,method){return methods.get(path)===method;}
export function stageRouteMethod(path,allowSync=false,allowMedia=false,requestedMethod='GET',allowClientPanel=false,allowClientMedia=false,allowAdmin=false,allowFirstAccess=false,allowPublication=false,allowPublicationMedia=false){
 if(publicationMediaPath(path))return allowSync&&allowPublication&&allowPublicationMedia?'POST':null;
 if(allowFirstAccess&&firstAccessPath(path))return 'POST';
 if(allowAdmin&&path==='/api/v1/panels/login')return 'POST';
 if(allowAdmin&&(adminPanelPath(path)||adminNativePath(path)))return adminRouteMethod(path,requestedMethod);
 if(allowClientPanel&&clientPanelIsPath(path,allowClientMedia))return clientPanelRouteMethod(path,requestedMethod,allowClientMedia);
 if(allowMedia&&isOriginalMediaPath(path))return requestedMethod==='PUT'?'PUT':'GET';
 const sync=allowSync&&syncPath.exec(path);
 return methods.get(path)??(sync&&(!['publish-inspection','publication-preview'].includes(sync[2])||allowPublication===true)?(sync[2]==='pull'?'GET':'POST'):null);
}
export function stageBodyLimit(path){return publicationMediaPath(path)||syncPath.exec(path)?.[2]==='publication-preview'?4096:syncPath.exec(path)?.[2]==='publish-inspection'?490000:adminEvidencePath(path)?24576:firstAccessPath(path)?4096:path==='/api/v1/panels/login'?8192:(path.endsWith('/permissions')||path.endsWith('/archive'))&&adminPanelPath(path)?4096:adminNativePath(path)?16384:clientPanelIsPath(path,true)?clientPanelBodyLimit(path):isOriginalMediaPath(path)?MAX_MEDIA_BYTES:loginPaths.has(path)?8192:900000;}
function validQuery(url,sync){
 if(!sync)return !url.search;
 const keys=sync[2]==='pull'?['epoch','sinceVersion','limit']:['epoch'];
 return [...url.searchParams.keys()].every(k=>keys.includes(k))&&
  keys.every(k=>url.searchParams.getAll(k).length<=1);
}
// Reuse original routers and enforce a closed path+method policy *before*
// passing requests to them. Same existing protocol and payloads for every app.
export function createIdentityRoutes({auth,transaction,limitLogin,syncEpoch,origin,allowSync=false,media=null,clientPanel=null,allowClientMedia=false,adminPanel=null,firstAccess=null,allowPublication=false,allowWebCompanyEnrollment=false,allowPublicationMedia=false,cipaStaff=null,technicalDocuments=null,cipaMember=null,technicianLegacy=null,originalAi=null}){
 if(allowPublicationMedia&&(!allowSync||!allowPublication||!allowClientMedia||typeof media!=='function'||typeof clientPanel!=='function'))throw Error('publication_media_stage_not_ready');
 const publicationMedia=allowPublicationMedia?createPublicationMediaStage({verify:auth.verify,transaction,media,syncEpoch}):null;
 const input={...auth,transaction,limitLogin};
 const native=createNativeRouter({...input,syncEpoch,allowWebSync:allowSync===true,allowCompanyCreate:typeof adminPanel==='function',allowUserRead:typeof adminPanel==='function',allowRegistrationWrite:typeof adminPanel==='function',allowWebCompanyEnrollment:allowWebCompanyEnrollment===true,allowPublicationPreview:allowPublication===true});
 const client=createClientLoginRouter({...input,unifiedAdminProfile:typeof adminPanel==='function'?requireAdminProfile:null});
 const cipa=createCipaMemberRouter(input);
 return async request=>{
  const u=new URL(request.url);
  // Reject cross-origin requests, query parameters, and unexpected routes.
  if(u.origin!==origin||u.hash)return fail(400,'invalid_request');
  // QA only: CIPA management by the technician has its own closed route table and scope check.
  if(typeof cipaStaff==='function'&&u.pathname.startsWith(CIPA_STAFF_PREFIX))return cipaStaff(request);
  // QA only: the technician's own documents, with their own closed route table.
  if(typeof technicalDocuments==='function'&&u.pathname.startsWith(TECHNICAL_DOCUMENTS_PREFIX))return technicalDocuments(request);
  // QA only: the technician app's old actions, one closed SQL function each.
  if(typeof technicianLegacy==='function'&&u.pathname.startsWith(TECHNICIAN_LEGACY_PREFIX))return technicianLegacy(request);
  // QA only: the app's AI analyses authorized by the owner, with a daily budget.
  if(typeof originalAi==='function'&&originalAiPath(u.pathname))return originalAi(request);
  // QA only: the Minha CIPA member's own area, scoped to the member in each transaction.
  if(typeof cipaMember==='function'&&cipaMemberPath(u.pathname))return cipaMember(request);
  const setupPath=typeof firstAccess==='function'&&firstAccessPath(u.pathname);
  const mediaPath=typeof media==='function'&&isOriginalMediaPath(u.pathname);
  const panelPath=typeof clientPanel==='function'&&clientPanelIsPath(u.pathname,allowClientMedia);
  const adminPath=typeof adminPanel==='function'&&(adminPanelPath(u.pathname)||adminNativePath(u.pathname)||u.pathname==='/api/v1/panels/login');
  const method=stageRouteMethod(u.pathname,allowSync===true,mediaPath,request.method,panelPath,allowClientMedia,adminPath,setupPath,allowPublication===true,publicationMedia!==null);
  if(!method)return fail(503,'operational_api_disabled');
  const sync=allowSync===true&&syncPath.exec(u.pathname);
  if(adminPath?!validAdminQuery(u):panelPath?!validClientPanelQuery(u):mediaPath?[...u.searchParams.keys()].some(k=>k!=='epoch')||u.searchParams.getAll('epoch').length>1:!validQuery(u,sync))return fail(400,'invalid_request');
  if(method!==request.method)return fail(405,'method_not_allowed');
  const requestOrigin=request.headers.get('origin');
  if(requestOrigin!==null&&requestOrigin!==origin)return fail(403,'forbidden');
  if(request.method==='GET'&&request.body!==null)return fail(400,'invalid_request');
  if(request.method==='POST'||request.method==='PUT'){
   const len=request.headers.get('content-length');
   if(len!==null&&(!/^\d+$/.test(len)||Number(len)>stageBodyLimit(u.pathname)))return fail(413,'payload_too_large');
   const encoding=request.headers.get('content-encoding');
   if(encoding!==null&&encoding!=='identity')return fail(415,'encoding_unsupported');
  }
  if(publicationMedia&&publicationMediaPath(u.pathname))return publicationMedia(request);
  if(setupPath)return firstAccess(request);
  if(adminPath&&adminPanelPath(u.pathname))return adminPanel(request);
  if(mediaPath)return media(request);
  if(panelPath)return clientPanel(request);
  return await native(request)??await client(request)??await cipa(request)??fail(404,'not_found');
 };
}
// Private identity candidate or explicitly staged production sync.
export function createProductionIdentityCandidate({env,Pool,jose,trustedClientIp,fetcher,allowSync=false,mediaBinding=null}){
 productionConfig(env);
 if((allowSync===true?env.SST_IDENTITY_SYNC_STAGE!=='true':env.SST_IDENTITY_PRIVATE_CANDIDATE!=='true')||env.SST_AUTH_ISSUER!==authOrigin||
  env.SST_AUTH_AUDIENCE!==authOrigin||env.SST_AUTH_ALGORITHMS!=='EdDSA'||
  typeof env.SST_LOGIN_LIMIT_SECRET!=='string'||Buffer.byteLength(env.SST_LOGIN_LIMIT_SECRET)<32)
  throw Error('identity_candidate_not_ready');
 const pool=new Pool(productionPostgresOptions(env.SST_DATABASE_URL));
 pool.on?.('error',()=>{});
 try{
  const {transaction}=createSstDatabase(pool);
  const auth=createNeonAuthAdapter({baseUrl:AUTH_BASE,jwksUrl:AUTH_BASE+'/.well-known/jwks.json',
   issuer:authOrigin,audience:authOrigin,algorithms:['EdDSA'],origin:ORIGIN,jose,fetcher});
  const limitLogin=createLoginLimiter({transaction,secret:env.SST_LOGIN_LIMIT_SECRET,trustedClientIp});
  const media=env.SST_MEDIA_STAGE==='true'?createProductionMediaRoute({env,verify:auth.verify,transaction,binding:mediaBinding}):null;
  const allowPublication=env.SST_TECH_PUBLICATION_STAGE==='true';
  const allowPublicationMedia=env.SST_TECH_PUBLICATION_MEDIA_STAGE==='true';
  const allowWebCompanyEnrollment=env.SST_TECH_WEB_ENROLL_STAGE==='true';
  if(allowWebCompanyEnrollment&&(!allowSync||env.SST_ADMIN_PANEL_STAGE!=='true'||env.SST_TECH_WEB_PREVIEW!=='true'))throw Error('web_enrollment_stage_not_ready');
  if(allowPublication&&(!allowSync||env.SST_CLIENT_PANEL_STAGE!=='true'))throw Error('publication_stage_not_ready');
  const allowClientMedia=env.SST_CLIENT_MEDIA_STAGE==='true';
  if(allowPublicationMedia&&(!allowPublication||!allowClientMedia||!media))throw Error('publication_media_stage_not_ready');
  if(allowClientMedia&&env.SST_CLIENT_PANEL_STAGE!=='true')throw Error('client_media_requires_panel');
  const clientPanel=env.SST_CLIENT_PANEL_STAGE==='true'?createClientPanelStage({verify:auth.verify,transaction,mediaOptions:allowClientMedia?{env,binding:mediaBinding}:null}):null;
  const adminPanel=env.SST_ADMIN_PANEL_STAGE==='true'?createAdminPanelStage({verify:auth.verify,transaction,mediaOptions:allowClientMedia?{env,binding:mediaBinding}:null}):null;
  const firstAccessConfig=firstAccessConfiguration(env,APP);
  const firstAccess=firstAccessConfig?createFirstAccessStage({baseUrl:AUTH_BASE,origin:ORIGIN,...firstAccessConfig,transaction,limitLogin,fetcher}):null;
  // QA only: the complete original panel uses the same pool, Neon Auth adapter and login limiter.
  const fullPanelApi=fullPanelEnabled(env,APP)?createFullPanelApi({origin:ORIGIN,transaction,auth,jose,limitLogin,
   createMedia:allowClientMedia?options=>createClientPanelStage({...options,mediaOptions:{env,binding:mediaBinding}}):null,
   groupManualBinding:allowClientMedia&&env.SST_MEDIA_STAGE==='true'?mediaBinding:null,directorEnabled:firstAccessConfig?.directorInvites===true}):null;
  const cipaStaffConfig=cipaStaffConfiguration(env,APP);
  const cipaStaff=cipaStaffConfig?createFlyCipaStaff({verify:auth.verify,transaction,origin:ORIGIN,...cipaStaffConfig}):null;
  const technicalDocumentsConfig=technicalDocumentsConfiguration(env,APP);
  if(technicalDocumentsConfig&&!mediaBinding)throw Error('technical_documents_not_configured');
  const technicalDocuments=technicalDocumentsConfig?createFlyTechnicalDocuments({verify:auth.verify,transaction,origin:ORIGIN,binding:mediaBinding}):null;
  const cipaMemberConfig=cipaMemberConfiguration(env,APP);
  if(cipaMemberConfig&&!cipaStaffConfig)throw Error('cipa_member_not_configured');
  const cipaMember=cipaMemberConfig?createFlyCipaMember({verify:auth.verify,transaction,origin:ORIGIN,...cipaMemberConfig}):null;
  const technicianLegacy=technicianLegacyConfiguration(env,APP)?createFlyTechnicianLegacy({verify:auth.verify,transaction,origin:ORIGIN}):null;
  const originalAiConfig=originalAiConfiguration(env,APP);
  const originalAi=originalAiConfig?createFlyOriginalAi({config:originalAiConfig,verify:auth.verify,transaction,origin:ORIGIN}):null;
  return {handle:createIdentityRoutes({auth,transaction,limitLogin,syncEpoch:EPOCH,origin:ORIGIN,allowSync,media,clientPanel,allowClientMedia,adminPanel,firstAccess,allowPublication,allowWebCompanyEnrollment,allowPublicationMedia,cipaStaff,technicalDocuments,cipaMember,technicianLegacy,originalAi}),close:()=>pool.end(),fullPanelApi};
 }catch(e){void pool.end();throw e;}
}

