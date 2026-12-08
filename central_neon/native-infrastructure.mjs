// Server infrastructure for the native SST router. No secrets embedded.
// Requires a dedicated least-privilege Postgres pool and trusted client IP.
import {createHmac} from 'node:crypto';
import {isIP} from 'node:net';
export function createSstDatabase(pool){
 if(typeof pool?.connect!=='function')throw new TypeError('database pool required');
 async function transaction(subject,callback){
  if(typeof subject!=='string'||subject.length>512||subject.includes('\0')||typeof callback!=='function')throw new TypeError('invalid transaction');
  const client=await pool.connect();
  let broken=false;
  try{
   await client.query('BEGIN');
   await client.query('SET LOCAL ROLE auditar_sst_api');
   await client.query("SELECT set_config('auditar.subject',$1,true)",[subject]);
   await client.query("SET LOCAL statement_timeout = '15s'");
   const result=await callback((sql,args=[])=>client.query(sql,args));
   await client.query('COMMIT');
   return result;
  }catch(e){
   try{await client.query('ROLLBACK');}catch{broken=true;}
   throw e;
  }finally{client.release(broken);}
 }
 return {transaction};
}
export function createLoginLimiter({transaction,secret,trustedClientIp}){
 if(typeof transaction!=='function'||typeof trustedClientIp!=='function'||typeof secret!=='string'||Buffer.byteLength(secret)<32)
  throw new TypeError('login limiter configuration required');
 const hash=(kind,value)=>createHmac('sha256',secret).update(kind+'\0'+value).digest('hex');
 return async ({request,email})=>{
  const ip=await trustedClientIp(request);
  // No raw forwarding headers trusted by this module.
  if(typeof ip!=='string'||!isIP(ip)||typeof email!=='string')return false;
  const keys=[hash('ip',ip),hash('account',email.trim().toLowerCase().slice(0,254))];
  return (await transaction('',async q=>(await q('SELECT auditar_sst.native_login_allow_v1($1,$2) AS allowed',keys)).rows[0]?.allowed))===true;
 };
}
