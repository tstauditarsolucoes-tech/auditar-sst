import http from 'node:http';
import process from 'node:process';
import {pathToFileURL} from 'node:url';

// Diagnostic-only Fly host. No customer API or media routes are mounted.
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
const R2_MARKER_URL = 'https://api.cloudflare.com/client/v4/accounts/ea1bb9956bb1415b95f33aee8927c8dc/r2/buckets/auditar-sst-qa-media/objects/qa-diagnostic-20261221.txt';
const R2_MARKER = 'Auditar SST - homologacao: teste de armazenamento sem dados de clientes.';
export async function r2State(env, request=fetch) {
  if (!configuration(env).r2Probe) return 'not_configured';
  const token = env.SST_R2_QA_READ_TOKEN;
  if (!token || /\s/.test(token)) return 'blocked';
  try {
    const response=await request(R2_MARKER_URL,{method:'GET',headers:{Authorization:`Bearer ${token}`,Accept:'application/octet-stream'},redirect:'error',signal:AbortSignal.timeout(5000)});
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

export function makeServer({database = 'not_configured',r2='not_configured'} = {}) {
  return http.createServer({maxHeaderSize: 8192, requestTimeout: 10000, headersTimeout: 5000}, (req, res) => {
    res.setHeader('Content-Type','application/json; charset=utf-8');
    res.setHeader('Cache-Control','no-store');
    res.setHeader('X-Content-Type-Options','nosniff');
    const respond = (status, body) => { res.statusCode=status; res.end(JSON.stringify(body)); };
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
  const server=makeServer({database,r2});
  server.maxConnections=32;
  server.listen(config.port,'0.0.0.0',()=>console.log('SST: diagnóstico de homologação iniciado. API operacional fechada.'));
  for(const signal of ['SIGTERM','SIGINT']) process.once(signal,()=>server.close(()=>process.exit(0)));
}
if (process.argv[1] && import.meta.url===pathToFileURL(process.argv[1]).href) main().catch(()=>{console.error('SST: inicialização bloqueada.');process.exitCode=1;});
