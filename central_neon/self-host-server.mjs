// Trusted operator entrypoint, restricted to homologation. No auto-deploy.
import {createServer} from 'node:https';
import {readFile} from 'node:fs/promises';
import {isIP} from 'node:net';
import {createSelfHostHttp,selfHostOrigin} from './self-host-http.mjs';
import {postgresOptions} from './native-hosting.mjs';
import {checkNativeDatabase} from './native-preflight.mjs';
import {createNativeRuntime} from './native-runtime.mjs';
export function selfHostConfig(env){
 if(env.SST_SELF_HOST_ENABLED!=='true'||env.SST_NATIVE_ENABLED!=='true'||
    env.SST_ENVIRONMENT!=='homologacao'||env.VERCEL||env.VERCEL_ENV)throw Error('homologation_required');
 const origin=selfHostOrigin(env.SST_AUTH_ORIGIN);
 const host=env.SST_SELF_HOST_BIND??'127.0.0.1';
 // No implicit public binding: private staging requires explicit bind + firewall.
 if(!isIP(host)||host==='0.0.0.0'||host==='::')throw Error('invalid_bind');
 const port=Number(env.SST_SELF_HOST_PORT??8443);
 if(!Number.isInteger(port)||port<1024||port>65535)throw Error('invalid_port');
 if(!env.SST_SELF_HOST_CERT_FILE||!env.SST_SELF_HOST_KEY_FILE)throw Error('tls_required');
 return {origin,host,port,certFile:env.SST_SELF_HOST_CERT_FILE,keyFile:env.SST_SELF_HOST_KEY_FILE,db:postgresOptions(env.SST_DATABASE_URL)};
}
export async function startSelfHost({env,Pool,jose}){
 const config=selfHostConfig(env);
 const [cert,key]=await Promise.all([readFile(config.certFile),readFile(config.keyFile)]);
 const ready=await checkNativeDatabase({env,Pool});
 if(!ready.ok)throw Error('database_preflight_failed');
 const pool=new Pool(config.db),peers=new WeakMap();
 let server;
 try{
  const runtime=createNativeRuntime({env,pool,jose,trustedClientIp:req=>peers.get(req)??null});
  const handler=async req=>{
   const path=new URL(req.url).pathname;
   if(path==='/api/health'||path==='/api/v1/health')return Response.json({ok:true,service:'auditar-sst-native',environment:'homologacao',nativeEnabled:true});
   return runtime(req);
  };
  server=createServer({cert,key,minVersion:'TLSv1.2',maxHeaderSize:16384,requestTimeout:30000,headersTimeout:10000,keepAliveTimeout:5000},createSelfHostHttp({origin:config.origin.href,handler,peerAddresses:peers}));
  server.maxConnections=32;
  await new Promise((resolve,reject)=>{server.once('error',reject);server.listen(config.port,config.host,()=>{server.removeListener('error',reject);resolve();});});
  return {server,close:async()=>{await new Promise(resolve=>{server.close(resolve);server.closeAllConnections();});await pool.end();}};
 }catch(e){server?.close();await pool.end();throw e;}
}
