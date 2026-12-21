// Fly.io homologation server: validated config, verified packages, database preflight, existing native runtime.
import http from 'node:http';
import {flyConfig} from './fly-config.mjs';
import {loadStaticPackage,createStaticHandler} from './fly-static.mjs';
import {createFlyHttp} from './fly-http.mjs';
import {checkNativeDatabase} from './native-preflight.mjs';
import {createNativeRuntime} from './native-runtime.mjs';
export async function startFlyServer({env,Pool,jose,siteRoot,downloadRoot,listenPort}){
 const config=flyConfig(env);
 const [site,downloads]=await Promise.all([loadStaticPackage(siteRoot),loadStaticPackage(downloadRoot)]);
 const ready=await checkNativeDatabase({env,Pool});
 if(!ready.ok)throw Error('database_preflight_failed');
 const pool=new Pool(config.db),peers=new WeakMap();
 let server;
 try{
  const runtime=createNativeRuntime({env,pool,jose,trustedClientIp:request=>peers.get(request)??null});
  const health=()=>({ok:true,service:'auditar-sst',environment:config.environment,app:config.appName,site:site?.digest??null,downloads:downloads?.digest??null});
  const handler=createFlyHttp({origin:config.origin.origin,health,api:runtime,statics:createStaticHandler({site,downloads}),peers});
  server=http.createServer({requestTimeout:30000,headersTimeout:10000,keepAliveTimeout:5000,maxHeaderSize:16384},handler);
  server.maxConnections=32;
  await new Promise((resolve,reject)=>{server.once('error',reject);server.listen(listenPort??config.port,config.host,()=>{server.removeListener('error',reject);resolve();});});
 }catch(e){server?.close();await pool.end();throw e;}
 let closing=null;
 const close=()=>closing??=(async()=>{
  await new Promise(resolve=>{server.close(()=>resolve());server.closeAllConnections();});
  await pool.end();
 })();
 return {server,close};
}
