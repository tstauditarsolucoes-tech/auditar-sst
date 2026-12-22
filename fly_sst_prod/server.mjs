// Definitive server candidate, diagnostic only until end-to-end approval.
// Reuses the original Central permission probe; contains no public operational routes.
import http from 'node:http';
import {pathToFileURL} from 'node:url';
import {productionConfig,productionPostgresOptions} from './config.mjs';
import {checkNativePermissions} from '../central_neon/native-preflight.mjs';
import {createSstDatabase} from '../central_neon/native-infrastructure.mjs';
export async function productionDatabaseState(env,Pool){
 productionConfig(env);
 if(!env.SST_DATABASE_URL)return 'not_configured';
 let pool;
 try{
  pool=new Pool(productionPostgresOptions(env.SST_DATABASE_URL));
  pool.on?.('error',()=>{});
  if((await checkNativePermissions(pool)).ok!==true)return 'blocked';
  // Check the installed application schema and that unauthenticated sessions
  // never receive a usable account. No customer rows or credentials returned.
  const {transaction}=createSstDatabase(pool);
  const result=await transaction('',async q=>(await q(`
   SELECT current_database()='neondb' AS database_ok,
    (SELECT count(*) FROM pg_class WHERE relnamespace=to_regnamespace('auditar_sst') AND relkind IN ('r','p'))=91 AS tables_ok,
    (SELECT count(*) FROM pg_proc WHERE pronamespace=to_regnamespace('auditar_sst'))=149 AS functions_ok
  `)).rows[0]);
  if(!['database_ok','tables_ok','functions_ok'].every(k=>result?.[k]===true))return 'blocked';
  // The real SQL function raises insufficient_privilege for an anonymous
  // session. Test in a separate transaction so that expected rollback does
  // not mask the schema probe or leave an aborted connection.
  try{
   const profile=await transaction('',async q=>(await q('SELECT auditar_sst.device_session() AS result')).rows[0]?.result);
   return profile?.ok===false?'ready':'blocked';
  }catch(e){return e?.code==='42501'?'ready':'blocked';}
 }catch{return 'blocked';}
 finally{if(pool)try{await pool.end();}catch{}}
}
export function makeProductionServer({probe}){
 if(typeof probe!=='function')throw Error('production_probe_required');
 let pending, cached, expires=0;
 const state=async()=>{
  if(Date.now()<expires)return cached;
  if(!pending)pending=Promise.resolve().then(probe).then(s=>['ready','blocked','not_configured'].includes(s)?s:'blocked',()=> 'blocked')
   .then(s=>{cached=s;expires=Date.now()+30000;pending=null;return s;});
  return pending;
 };
 const server=http.createServer({maxHeaderSize:8192,requestTimeout:10000,headersTimeout:5000},async(req,res)=>{
  res.setHeader('Content-Type','application/json; charset=utf-8');
  res.setHeader('Cache-Control','no-store');
  res.setHeader('X-Content-Type-Options','nosniff');
  res.setHeader('Referrer-Policy','no-referrer');
  const end=(status,body)=>{res.statusCode=status;res.end(JSON.stringify(body));};
  if(req.method!=='GET')return end(405,{ok:false,error:'method_not_allowed'});
  const base={service:'auditar-sst-prod',environment:'producao',apiEnabled:false};
  if(req.url==='/api/live')return end(200,{ok:true,...base});
  if(req.url!=='/api/health')return end(404,{ok:false,error:'not_found'});
  const database=await state();
  // Ready here means ONLY the restricted database connection, not operational acceptance.
  return end(database==='ready'?200:503,{ok:database==='ready',...base,database,operational:false});
 });
 server.maxConnections=32;
 return server;
}
async function main(){
 const env=process.env;
 const {port}=productionConfig(env);
 const pg=await import('pg');
 const server=makeProductionServer({probe:()=>productionDatabaseState(env,pg.default.Pool)});
 server.listen(port,'0.0.0.0',()=>console.log('Auditar SST: servidor definitivo em preparação; API operacional bloqueada.'));
 for(const signal of ['SIGTERM','SIGINT'])process.once(signal,()=>server.close(()=>process.exit(0)));
}
if(process.argv[1]&&import.meta.url===pathToFileURL(process.argv[1]).href)
 main().catch(()=>{console.error('Auditar SST: ambiente de produção inválido.');process.exitCode=1;});
