// Dedicated Neon Functions entry for cadastro QA, not the shared API or client UI.
import pg from 'pg';
import * as jose from 'jose';
import {createRegistrationQaHandler,registrationQaOptions,registrationQaPreflight} from './registration-host-qa-v1.mjs';
const env=process.env;
const origin='https://br-nameless-hat-beir83ow-cadastroqa.compute.c-9.us-east-2.aws.neon.tech';
const headers={'Cache-Control':'private, no-store','X-Content-Type-Options':'nosniff','X-Robots-Tag':'noindex, nofollow'};
const reply=(status,data)=>Response.json(data,{status,headers});
// No trusted peer IP is provided by this adapter. For an explicitly enabled
// small QA login pilot use a shared server-side bucket (30 attempts/10 min
// total, plus account cap), never spoofable forwarding headers.
const handler=createRegistrationQaHandler({env,Pool:pg.Pool,jose,trustedClientIp:()=> '127.0.0.1'});
// Cache metadata-only readiness for a minute in this QA instance.
let readiness=null,checkedAt=0;
async function dbReadiness(){
 if(env.SST_REGISTRATION_DB_CHECK_QA!=='true')return {connected:false,grantsReady:false};
 if(!readiness||Date.now()-checkedAt>=60000){checkedAt=Date.now();readiness=registrationQaPreflight(env,pg.Pool);}
 return readiness;
}
export default {async fetch(request){
 const u=new URL(request.url);
 if(u.origin!==origin||(request.headers.has('origin')&&request.headers.get('origin')!==origin))return reply(403,{ok:false,error:'invalid_origin'});
 const configured=env.SST_REGISTRATION_QA_ORIGIN===origin&&env.NEON_BRANCH_ID==='br-nameless-hat-beir83ow'&&env.SST_ENVIRONMENT==='homologacao'&&env.VERCEL_ENV!=='production';
 if(u.pathname==='/api/health'&&request.method==='GET'&&!u.search){
  const db=configured?await dbReadiness():{connected:false,grantsReady:false};
  const writeEnabled=configured&&env.SST_REGISTRATION_HOST_QA==='true'&&db.connected&&db.grantsReady;
  return reply(200,{ok:true,service:'auditar-sst-cadastro-qa',environment:'homologacao',configured,dbConnected:db.connected,grantsReady:db.grantsReady,writeEnabled,loginEnabled:writeEnabled&&env.SST_REGISTRATION_LOGIN_QA==='true'});
 }
 if(!configured||env.SST_REGISTRATION_HOST_QA!=='true')return reply(503,{ok:false,error:'homologation_disabled'});
 if(u.pathname==='/api/v1/auth/device-login'&&env.SST_REGISTRATION_LOGIN_QA!=='true')return reply(503,{ok:false,error:'login_pilot_disabled'});
 // Only activate routes after the exact restricted database host is checked.
 try{registrationQaOptions(env);}catch{return reply(503,{ok:false,error:'registration_qa_unavailable'});}
 const db=await dbReadiness();
 if(!db.connected||!db.grantsReady)return reply(503,{ok:false,error:'registration_qa_unavailable'});
 return handler(request);
}};
