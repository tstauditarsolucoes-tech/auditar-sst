// Production connection candidate. Never accept QA hosts, owner roles,
// arbitrary auth endpoints, or pre-existing sync epochs.
export const APP='auditar-sst-prod';
export const ORIGIN='https://'+APP+'.fly.dev';
export const BRANCH='br-solitary-poetry-be269aeb';
export const AUTH_BASE='https://ep-shy-haze-bemmfxt1.neonauth.c-9.us-east-2.aws.neon.tech/neondb/auth';
export const EPOCH='sst-producao-limpa-20261222';
const hosts=new Set(['ep-shy-haze-bemmfxt1.c-9.us-east-2.aws.neon.tech','ep-shy-haze-bemmfxt1-pooler.c-9.us-east-2.aws.neon.tech']);
export function productionConfig(env){
 if(env.FLY_APP_NAME!==APP||env.SST_ENVIRONMENT!=='producao'||env.NEON_BRANCH_ID!==BRANCH||
  env.SST_NATIVE_ENABLED!=='false'||env.SST_SYNC_EPOCH!==EPOCH||
  env.SST_AUTH_BASE_URL!==AUTH_BASE||env.SST_AUTH_JWKS_URL!==AUTH_BASE+'/.well-known/jwks.json'||
  env.SST_AUTH_ORIGIN!==ORIGIN)throw Error('wrong_production_environment');
 const port=Number(env.PORT||8080);
 if(!Number.isInteger(port)||port<1024||port>65535)throw Error('invalid_port');
 return {port};
}
export function productionPostgresOptions(value){
 const u=new URL(value);
 if(!['postgres:','postgresql:'].includes(u.protocol)||!hosts.has(u.hostname)||
  decodeURIComponent(u.username)!=='auditar_sst_native_login'||u.pathname!=='/neondb'||
  !u.password||(u.port&&u.port!=='5432')||u.hash)throw Error('invalid_production_database');
 // Ignore URL-provided options entirely so TLS cannot be disabled.
 return {host:u.hostname,port:5432,user:'auditar_sst_native_login',password:decodeURIComponent(u.password),
  database:'neondb',ssl:{rejectUnauthorized:true},max:2,connectionTimeoutMillis:8000,
  idleTimeoutMillis:10000,allowExitOnIdle:true};
}
