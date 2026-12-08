// SST isolated Vercel preview: no connection until explicitly released.
import {createNativeRuntime} from './native-runtime.mjs';
import {isIP} from 'node:net';
const headers={'Cache-Control':'private, no-store','X-Content-Type-Options':'nosniff'};
const response=(status,data)=>Response.json(data,{status,headers});
const allowedHosts=new Set(['ep-divine-butterfly-bea0o7k0.c-9.us-east-2.aws.neon.tech','ep-divine-butterfly-bea0o7k0-pooler.c-9.us-east-2.aws.neon.tech']);
export function postgresOptions(value){
 const u=new URL(value);
 if(!['postgres:','postgresql:'].includes(u.protocol)||!allowedHosts.has(u.hostname)||
  decodeURIComponent(u.username)!=='auditar_sst_native_login'||u.pathname!=='/neondb'||
  !u.password||(u.port&&u.port!=='5432')||u.hash)throw Error('invalid homologation database');
 // Do not pass URL options to pg: enforce certificate verification ourselves.
 return {host:u.hostname,port:5432,user:'auditar_sst_native_login',password:decodeURIComponent(u.password),
  database:'neondb',ssl:{rejectUnauthorized:true},max:3,connectionTimeoutMillis:8000,
  idleTimeoutMillis:10000,allowExitOnIdle:true};
}
export function createHostingHandler({env,Pool,jose,releaseEnabled=false}){
 let handle;
 const enabled=()=>releaseEnabled===true&&env.VERCEL==='1'&&env.VERCEL_ENV==='preview'&&
  env.SST_NATIVE_ENABLED==='true'&&env.SST_ENVIRONMENT==='homologacao';
 return async request=>{
  try{
   const u=new URL(request.url);
   if(u.pathname==='/api/health'||u.pathname==='/api/v1/health'){
    return response(200,{ok:true,service:'auditar-sst-native',environment:'homologacao',nativeEnabled:enabled()});
   }
   if(!enabled())return response(503,{ok:false,error:'homologation_disabled'});
   // Vercel may preserve the original pathname or pass the rewritten route.
   if(u.pathname==='/api/native'){
    const paths=u.searchParams.getAll('__sst_path');
    if(paths.length!==1||!/^[-A-Za-z0-9_\/]+$/.test(paths[0]))return response(404,{ok:false,error:'not_found'});
    u.pathname='/api/v1/'+paths[0];u.searchParams.delete('__sst_path');
    request=new Request(u,request);
   }
   if(!u.pathname.startsWith('/api/v1/'))return response(404,{ok:false,error:'not_found'});
   if(!handle){
    const options=postgresOptions(env.SST_DATABASE_URL);
    if(typeof Pool!=='function')throw Error('pool unavailable');
    const pool=new Pool(options);
    try{
     handle=createNativeRuntime({env,pool,jose,trustedClientIp:req=>{
      const ip=req.headers.get('x-vercel-forwarded-for');
      return ip&&isIP(ip)?ip:null;
     }});
    }catch(e){await pool.end();throw e;}
   }
   return await handle(request)??response(404,{ok:false,error:'not_found'});
  }catch{return response(503,{ok:false,error:'central_unavailable'});}
 };
}
