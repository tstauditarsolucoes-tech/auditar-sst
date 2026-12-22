import http from 'node:http';
import process from 'node:process';
import {createHash,createHmac} from 'node:crypto';
import {pathToFileURL} from 'node:url';

// QA diagnostics and a scoped admin access check only.
// Reuse the SST native read-only preflight; do not change auth or sync.
export function configuration(env) {
  if (env.SST_ENVIRONMENT !== 'homologacao' || env.SST_NATIVE_ENABLED !== 'false') {
    throw Error('homologation_only');
  }
  const port = Number(env.PORT || 8080);
  if (!Number.isInteger(port) || port < 1024 || port > 65535) throw Error('invalid_port');
  return {port, databaseProbe: env.SST_FLY_QA_DB_PREFLIGHT === 'true', r2Probe: env.SST_FLY_QA_R2_PREFLIGHT === 'true'};
}

export async function databaseState(env, probe) {
  if (!configuration(env).databaseProbe) return 'not_configured';
  if (!env.SST_DATABASE_URL) return 'blocked';
  try { return (await probe(env))?.ok === true ? 'ready' : 'blocked'; }
  catch { return 'blocked'; }
}

// Only the synthetic marker in the dedicated QA bucket may be read. No listing,
// uploads, customer data, credential output, custom origins or redirects.
const R2_HOST = 'ea1bb9956bb1415b95f33aee8927c8dc.r2.cloudflarestorage.com';
const R2_PATH = '/auditar-sst-qa-media/qa-diagnostic-20261221.txt';
const R2_MARKER = 'Auditar SST - homologacao: teste de armazenamento sem dados de clientes.';
const hash = value => createHash('sha256').update(value).digest('hex');
const hmac = (key,value) => createHmac('sha256',key).update(value).digest();

// R2 bucket-object tokens require S3 Signature V4 (not the Cloudflare REST API).
// Only sign one fixed GET request; its region, service, path and host are constant.
export function r2SignedHeaders(accessKeyId,token,date=new Date()) {
  if (!/^[a-f0-9]{32}$/.test(accessKeyId) || !token || /\s/.test(token)) throw Error('invalid_r2_credential');
  const amzDate=date.toISOString().replace(/[:-]|\.\d{3}/g,'');
  const day=amzDate.slice(0,8);
  const payload=hash('');
  const signed='host;x-amz-content-sha256;x-amz-date';
  const canonical=['GET',R2_PATH,'',`host:${R2_HOST}\nx-amz-content-sha256:${payload}\nx-amz-date:${amzDate}\n`,signed,payload].join('\n');
  const scope=day+'/auto/s3/aws4_request';
  const signing=hmac(hmac(hmac(hmac('AWS4'+hash(token),day),'auto'),'s3'),'aws4_request');
  const signature=hmac(signing,`AWS4-HMAC-SHA256\n${amzDate}\n${scope}\n${hash(canonical)}`).toString('hex');
  return {'x-amz-content-sha256':payload,'x-amz-date':amzDate,Authorization:`AWS4-HMAC-SHA256 Credential=${accessKeyId}/${scope}, SignedHeaders=${signed}, Signature=${signature}`};
}

export async function r2State(env, request=fetch) {
  if (!configuration(env).r2Probe) return 'not_configured';
  const token = env.SST_R2_QA_READ_TOKEN;
  const id = env.SST_R2_QA_ACCESS_KEY_ID;
  try {
    const headers=r2SignedHeaders(id,token);
    const response=await request(`https://${R2_HOST}${R2_PATH}`,{method:'GET',headers,redirect:'error',signal:AbortSignal.timeout(5000)});
    if (!response.ok || !response.body) return 'blocked';
    const reader=response.body.getReader();
    const expected=Buffer.from(R2_MARKER);
    let size=0; const chunks=[];
    try {
      while(true){const {done,value}=await reader.read(); if(done)break; size+=value.byteLength; if(size>expected.length){await reader.cancel();return 'blocked';}chunks.push(Buffer.from(value));}
      return Buffer.concat(chunks).equals(expected)?'ready':'blocked';
    } finally {reader.releaseLock();}
  } catch { return 'blocked'; }
}

export function makeServer({database = 'not_configured',r2='not_configured',access=null} = {}) {
  return http.createServer({maxHeaderSize: 8192, requestTimeout: 10000, headersTimeout: 5000}, (req, res) => {
    res.setHeader('Content-Type','application/json; charset=utf-8');
    res.setHeader('Cache-Control','no-store');
    res.setHeader('X-Content-Type-Options','nosniff');
    const respond = (status, body) => { res.statusCode=status; res.end(JSON.stringify(body)); };
    if(req.url==='/acesso' && access)return access(req,res);
    if (req.method !== 'GET') return respond(405,{ok:false,error:'method_not_allowed'});
    if (req.url === '/api/live') return respond(200,{ok:true,service:'auditar-sst-fly-qa',environment:'homologacao',apiEnabled:false});
    if (req.url !== '/api/health') return respond(404,{ok:false,error:'not_found'});
    const ready=database !== 'blocked' && r2 !== 'blocked';
    return respond(ready ? 200 : 503,{ok:ready,service:'auditar-sst-fly-qa',environment:'homologacao',apiEnabled:false,database,r2});
  });
}

async function main() {
  const env=process.env;
  const config=configuration(env);
  const [database,r2]=await Promise.all([databaseState(env, async e=>{
    const pg=await import('pg');
    const {checkNativeDatabase}=await import('./central_neon/native-preflight.mjs');
    return checkNativeDatabase({env:e,Pool:pg.default.Pool});
  }),r2State(env)]);
  let access=null;
  if(database==="ready" && env.SST_LOGIN_LIMIT_SECRET){
    const {createAccess}=await import("./access.mjs");
    access=createAccess(env,(await import("pg")).default.Pool,await import("jose"));
  }
  const server=makeServer({database,r2,access});
  server.maxConnections=32;
  server.listen(config.port,'0.0.0.0',()=>console.log('SST: diagnóstico de homologação iniciado. API operacional fechada.'));
  for(const signal of ['SIGTERM','SIGINT']) process.once(signal,()=>server.close(()=>process.exit(0)));
}
if (process.argv[1] && import.meta.url===pathToFileURL(process.argv[1]).href) main().catch(()=>{console.error('SST: inicialização bloqueada.');process.exitCode=1;});
