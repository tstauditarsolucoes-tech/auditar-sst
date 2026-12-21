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
  return {port, databaseProbe: env.SST_FLY_QA_DB_PREFLIGHT === 'true'};
}

export async function databaseState(env, probe) {
  if (!configuration(env).databaseProbe) return 'not_configured';
  if (!env.SST_DATABASE_URL) return 'blocked';
  try { return (await probe(env))?.ok === true ? 'ready' : 'blocked'; }
  catch { return 'blocked'; }
}

export function makeServer({database = 'not_configured'} = {}) {
  return http.createServer({maxHeaderSize: 8192, requestTimeout: 10000, headersTimeout: 5000}, (req, res) => {
    res.setHeader('Content-Type','application/json; charset=utf-8');
    res.setHeader('Cache-Control','no-store');
    res.setHeader('X-Content-Type-Options','nosniff');
    const respond = (status, body) => { res.statusCode=status; res.end(JSON.stringify(body)); };
    if (req.method !== 'GET') return respond(405,{ok:false,error:'method_not_allowed'});
    if (req.url !== '/api/health') return respond(404,{ok:false,error:'not_found'});
    return respond(database === 'blocked' ? 503 : 200,{ok:database !== 'blocked',service:'auditar-sst-fly-qa',environment:'homologacao',apiEnabled:false,database,r2:'not_configured'});
  });
}

async function main() {
  const env=process.env;
  const config=configuration(env);
  const database=await databaseState(env, async e=>{
    const pg=await import('pg');
    const {checkNativeDatabase}=await import('./central_neon/native-preflight.mjs');
    return checkNativeDatabase({env:e,Pool:pg.default.Pool});
  });
  const server=makeServer({database});
  server.maxConnections=32;
  server.listen(config.port,'0.0.0.0',()=>console.log('SST: diagnóstico de homologação iniciado. API operacional fechada.'));
  for(const signal of ['SIGTERM','SIGINT']) process.once(signal,()=>server.close(()=>process.exit(0)));
}
if (process.argv[1] && import.meta.url===pathToFileURL(process.argv[1]).href) main().catch(()=>{console.error('SST: inicialização bloqueada.');process.exitCode=1;});
