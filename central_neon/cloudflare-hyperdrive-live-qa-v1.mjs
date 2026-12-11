// Fixed read-only database and synthetic R2 proof. Not an application entrypoint.
import pg from 'pg';
import probe from './cloudflare-r2-live-probe-v1.mjs';
import {R2_DATABASE_PREFLIGHT_SQL} from './cloudflare-r2-db-preflight-v1.mjs';
const headers={'Cache-Control':'private, no-store','X-Robots-Tag':'noindex, nofollow','X-Content-Type-Options':'nosniff'};
const out=(s,data)=>Response.json(data,{status:s,headers});
export default {async fetch(request,env){
 const u=new URL(request.url);
 if(request.method!=='GET'||u.pathname!=='/api/qa/hyperdrive-r2'||u.search)return out(404,{ok:false});
 const expiry=Number(env.SST_QA_EXPIRES);
 if(env.SST_QA_ENABLED!=='true'||!Number.isSafeInteger(expiry)||expiry<=Date.now()||expiry>Date.now()+300000)return out(410,{ok:false});
 let pool,client,step='connection';
 try{
  pool=new pg.Pool({connectionString:env.SST_DB.connectionString,max:1,connectionTimeoutMillis:8000});
  client=await pool.connect();
  step='origin';
  const a=(await client.query(R2_DATABASE_PREFLIGHT_SQL,['br-still-shape-bekdrile','plain-lake-39845601','ep-hidden-truth-bewlb7d0'])).rows[0];
  const b=(await client.query("SELECT session_user='auditar_sst_native_login' AS login_ok,current_database()='neondb' AS database_ok,NOT EXISTS(SELECT 1 FROM pg_roles WHERE rolname=session_user AND (rolsuper OR rolbypassrls OR rolcreaterole OR rolcreatedb)) AS restricted")).rows[0];
  if(!['expected_branch','expected_project','expected_endpoint','provider_settings','api_member'].every(k=>a[k]===true)||a.receipt_execute!==false||!b.login_ok||!b.database_ok||!b.restricted)return out(503,{ok:false,stage:step});
  step='role';
  await client.query('BEGIN READ ONLY');
  try{
   await client.query('SET LOCAL ROLE auditar_sst_api');
   const role=(await client.query("SELECT current_user='auditar_sst_api' AS expected_role,current_setting('transaction_read_only')='on' AS read_only")).rows[0];
   if(!role.expected_role||!role.read_only)throw Error('role mismatch');
  }finally{await client.query('ROLLBACK');}
  client.release();client=null;
  step='r2';
  const r=await probe.fetch(new Request('https://qa.invalid/api/qa/r2-binding'),env);
  const j=await r.json();
  if(!r.ok||j.ok!==true||j.fixtures!==8)return out(503,{ok:false,stage:step});
  return out(200,{ok:true,syntheticOnly:true,hyperdrive:true,neonOrigin:true,restrictedLogin:true,apiRole:true,receiptExecute:false,readOnly:true,r2:true,immutable:true,integrity:true,fixtures:8});
 }catch(e){return out(503,{ok:false,stage:step});}
 finally{if(client)try{client.release();}catch{}if(pool)try{await pool.end();}catch{}}
}};
