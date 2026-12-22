// Stage 1 of the original Central cutover: existing individual login/session
// routes only. Never enable sync writes, registration, media, AI, or mail here.
import {createSstDatabase,createLoginLimiter} from '../central_neon/native-infrastructure.mjs';
import {createNeonAuthAdapter} from '../central_neon/neon-auth-adapter.mjs';
import {createNativeRouter} from '../central_neon/native-router.mjs';
import {createClientLoginRouter} from '../central_neon/client-login-router.mjs';
import {createCipaMemberRouter} from '../central_neon/cipa-member-router.mjs';
import {productionConfig,productionPostgresOptions,AUTH_BASE,ORIGIN,EPOCH} from './config.mjs';
const authOrigin=new URL(AUTH_BASE).origin;
const methods=new Map([
 ['/api/v1/auth/device-login','POST'],
 ['/api/v1/device/session','GET'],
 ['/api/v1/sync/capabilities','GET'],
 ['/api/v1/panels/client/login','POST'],
 ['/api/v1/cipa/member/login','POST']
]);
const loginPaths=new Set([...methods].filter(([,m])=>m==='POST').map(([p])=>p));
const fail=(status,error)=>Response.json({ok:false,error},{status,headers:{'Cache-Control':'private, no-store','X-Content-Type-Options':'nosniff'}});
export function identityRoute(path,method){return methods.get(path)===method;}
// Reuse original routers and enforce a closed path+method policy *before*
// passing requests to them. Same existing protocol and payloads for every app.
export function createIdentityRoutes({auth,transaction,limitLogin,syncEpoch,origin}){
 const input={...auth,transaction,limitLogin};
 const native=createNativeRouter({...input,syncEpoch});
 const client=createClientLoginRouter(input);
 const cipa=createCipaMemberRouter(input);
 return async request=>{
  const u=new URL(request.url);
  // Reject cross-origin requests, query parameters, and unexpected routes.
  if(u.origin!==origin||u.search||u.hash)return fail(400,'invalid_request');
  if(!methods.has(u.pathname))return fail(503,'operational_api_disabled');
  if(!identityRoute(u.pathname,request.method))return fail(405,'method_not_allowed');
  const requestOrigin=request.headers.get('origin');
  if(requestOrigin!==null&&requestOrigin!==origin)return fail(403,'forbidden');
  if(request.method==='GET'&&request.body!==null)return fail(400,'invalid_request');
  if(loginPaths.has(u.pathname)){
   const len=request.headers.get('content-length');
   if(len!==null&&(!/^\d+$/.test(len)||Number(len)>8192))return fail(413,'payload_too_large');
   const encoding=request.headers.get('content-encoding');
   if(encoding!==null&&encoding!=='identity')return fail(415,'encoding_unsupported');
  }
  return await native(request)??await client(request)??await cipa(request)??fail(404,'not_found');
 };
}
// Still private/staged: not mounted by server.mjs. The verified production
// issuer/audience must be confirmed against a real provider-signed token first.
export function createProductionIdentityCandidate({env,Pool,jose,trustedClientIp,fetcher}){
 productionConfig(env);
 if(env.SST_IDENTITY_PRIVATE_CANDIDATE!=='true'||env.SST_AUTH_ISSUER!==authOrigin||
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
  return {handle:createIdentityRoutes({auth,transaction,limitLogin,syncEpoch:EPOCH,origin:ORIGIN}),close:()=>pool.end()};
 }catch(e){void pool.end();throw e;}
}
