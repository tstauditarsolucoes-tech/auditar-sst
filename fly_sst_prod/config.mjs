// Connection targets. Never accept arbitrary hosts, owner roles, auth
// endpoints or sync epochs: each Fly app has one fixed, pinned target.
// Production stays the default outside Fly (tests and local tools); the
// homologation target is used only inside the Fly app `auditar-sst-qa`.
const NEON_REGION='c-9.us-east-2.aws.neon.tech';
const TARGETS=new Map([
 ['auditar-sst-prod',{environment:'producao',branch:'br-solitary-poetry-be269aeb',endpoint:'ep-shy-haze-bemmfxt1',
  epoch:'sst-producao-limpa-20261222',r2:{bucket:'auditar-sst-prod-media',keyVar:'SST_R2_PROD_ACCESS_KEY_ID',tokenVar:'SST_R2_PROD_TOKEN',
   diagnosticKey:'diagnostics/connection-check-20261222.txt',diagnosticMarker:'Auditar SST - production storage connectivity check; no customer data.'}}],
 // Homologation: existing Fly QA app, isolated clean-schema verification
 // branch (its Neon Auth already trusts this origin) and the QA bucket.
 ['auditar-sst-qa',{environment:'homologacao',branch:'br-snowy-lab-besdjf1f',endpoint:'ep-round-credit-bei9u7i6',
  epoch:'sst-homologacao-fly-20261223',r2:{bucket:'auditar-sst-qa-media',keyVar:'SST_R2_QA_MEDIA_ACCESS_KEY_ID',tokenVar:'SST_R2_QA_MEDIA_TOKEN',
   diagnosticKey:'diagnostics/connection-check-homologacao-20261223.txt',diagnosticMarker:'Auditar SST - homologacao storage connectivity check; no customer data.'}}]
]);
export function deploymentTarget(app){
 const t=typeof app==='string'?TARGETS.get(app):undefined;
 if(!t)throw Error('unknown_deployment_target');
 return Object.freeze({app,origin:'https://'+app+'.fly.dev',branch:t.branch,
  authBase:'https://'+t.endpoint+'.neonauth.'+NEON_REGION+'/neondb/auth',epoch:t.epoch,environment:t.environment,
  hosts:Object.freeze([t.endpoint+'.'+NEON_REGION,t.endpoint+'-pooler.'+NEON_REGION]),r2:Object.freeze({...t.r2})});
}
const ACTIVE=deploymentTarget(process.env.FLY_APP_NAME==='auditar-sst-qa'?'auditar-sst-qa':'auditar-sst-prod');
export const APP=ACTIVE.app;
export const ORIGIN=ACTIVE.origin;
export const BRANCH=ACTIVE.branch;
export const AUTH_BASE=ACTIVE.authBase;
export const EPOCH=ACTIVE.epoch;
export const ENVIRONMENT=ACTIVE.environment;
export const R2=ACTIVE.r2;
export function targetConfig(target,env){
 if(env.FLY_APP_NAME!==target.app||env.SST_ENVIRONMENT!==target.environment||env.NEON_BRANCH_ID!==target.branch||
  env.SST_NATIVE_ENABLED!=='false'||env.SST_SYNC_EPOCH!==target.epoch||
  env.SST_AUTH_BASE_URL!==target.authBase||env.SST_AUTH_JWKS_URL!==target.authBase+'/.well-known/jwks.json'||
  env.SST_AUTH_ORIGIN!==target.origin)throw Error('wrong_production_environment');
 const port=Number(env.PORT||8080);
 if(!Number.isInteger(port)||port<1024||port>65535)throw Error('invalid_port');
 return {port};
}
export function targetPostgresOptions(target,value){
 const u=new URL(value);
 if(!['postgres:','postgresql:'].includes(u.protocol)||!target.hosts.includes(u.hostname)||
  decodeURIComponent(u.username)!=='auditar_sst_native_login'||u.pathname!=='/neondb'||
  !u.password||(u.port&&u.port!=='5432')||u.hash)throw Error('invalid_production_database');
 // Ignore URL-provided options entirely so TLS cannot be disabled.
 return {host:u.hostname,port:5432,user:'auditar_sst_native_login',password:decodeURIComponent(u.password),
  database:'neondb',ssl:{rejectUnauthorized:true},max:2,connectionTimeoutMillis:8000,
  idleTimeoutMillis:10000,allowExitOnIdle:true};
}
// Names kept for the existing callers: they validate the active target.
export function productionConfig(env){return targetConfig(ACTIVE,env);}
export function productionPostgresOptions(value){return targetPostgresOptions(ACTIVE,value);}
