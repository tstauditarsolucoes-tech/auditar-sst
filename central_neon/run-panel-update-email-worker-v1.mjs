// Start only after a dedicated database login, verified sender and approved scheduler exist.
import pg from 'pg';
import {createPanelUpdateMailer,createGmailPanelUpdateMailer,processPanelUpdates} from './panel-update-email-worker-v1.mjs';
if(process.env.SST_PANEL_MAIL_ENABLED!=='true'){
 console.log(JSON.stringify({enabled:false}));process.exit(0);
}
let pool;
try{
 const connectionString=process.env.SST_PANEL_MAIL_DATABASE_URL;
 if(!connectionString||!/^postgres(?:ql)?:\/\//.test(connectionString))throw Error('worker_database_required');
 const provider=process.env.SST_PANEL_MAIL_PROVIDER||'resend';
 if(!['gmail','resend'].includes(provider))throw Error('unknown_provider');
 const send=provider==='gmail'?createGmailPanelUpdateMailer({from:process.env.SST_PANEL_MAIL_FROM,appPassword:process.env.SST_GMAIL_APP_PASSWORD,createTransport:(await import('nodemailer')).default.createTransport}):createPanelUpdateMailer({apiKey:process.env.RESEND_API_KEY,from:process.env.SST_PANEL_MAIL_FROM});
 pool=new pg.Pool({connectionString,max:1,connectionTimeoutMillis:10000,statement_timeout:10000});
 const query=async(sql,params=[])=>{
  const c=await pool.connect();
  try{await c.query('BEGIN');await c.query('SET LOCAL ROLE auditar_panel_mail_worker');const result=await c.query(sql,params);await c.query('COMMIT');return result.rows[0]?.result;}
  catch(e){try{await c.query('ROLLBACK');}catch{}throw e;}finally{c.release();}
 };
 const totals=await processPanelUpdates({enabled:true,claim:()=>query('SELECT auditar_sst.panel_update_email_claim_v1() AS result'),finish:(id,ok,p)=>query('SELECT auditar_sst.panel_update_email_finish_v1($1::uuid,$2::boolean,$3::text) AS result',[id,ok,p]),send,limit:10});
 console.log(JSON.stringify(totals));if(totals.historyPending||totals.failed)process.exitCode=1;
}catch{console.error('Panel update email worker unavailable; no automatic replay.');process.exitCode=1;}finally{if(pool)await pool.end();}
