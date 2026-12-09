// Dedicated transactional email worker; no browser route, no credentials in source.
const origin='https://br-noisy-mode-bess53yc-auditarsst.compute.c-9.us-east-2.aws.neon.tech/';
const email=s=>typeof s==='string'&&s.length<=254&&/^[^\s@,;<>]+@[^\s@,;<>]+\.[^\s@,;<>]+$/.test(s)&&!s.endsWith('.local');
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
export function createPanelUpdateMailer({apiKey,from,fetcher=fetch}){
 if(typeof apiKey!=='string'||!/^re_[A-Za-z0-9_-]{12,}$/.test(apiKey)||!email(from)||typeof fetcher!=='function')throw Error('mail_configuration_required');
 return async job=>{
  if(!uuid.test(job?.id||'')||!email(job.to))throw Error('invalid_claim');
  const res=await fetcher('https://api.resend.com/emails',{method:'POST',redirect:'error',signal:AbortSignal.timeout(15000),headers:{Authorization:'Bearer '+apiKey,'Content-Type':'application/json','Idempotency-Key':'auditar-panel/'+job.id},body:JSON.stringify({from:'Auditar Soluções <'+from+'>',to:[job.to],subject:'Auditar SST — Seu painel foi atualizado',text:'Olá!\n\nO painel de acompanhamento de Segurança e Saúde do Trabalho da sua empresa recebeu novas atualizações.\n\nAcesse o sistema para consultar as informações, relatórios e acompanhar as adequações:\n'+origin+'\n\nAtenciosamente,\nAuditar Soluções\nSegurança e Saúde do Trabalho'})});
  if(!res.ok)throw Error('provider_not_confirmed');
  const result=await res.json();
  if(typeof result?.id!=='string'||!/^[A-Za-z0-9_-]{1,128}$/.test(result.id))throw Error('provider_not_confirmed');
  return result.id;
 };
}
// Gmail SMTP transport is injected; the dedicated runner supplies Nodemailer.
export function createGmailPanelUpdateMailer({from,appPassword,createTransport}){
 if(!email(from)||!/@gmail\.com$/i.test(from)||typeof appPassword!=='string'||!/^[a-zA-Z0-9]{16}$/.test(appPassword.replace(/\s/g,''))||typeof createTransport!=='function')throw Error('gmail_configuration_required');
 const transport=createTransport({host:'smtp.gmail.com',port:465,secure:true,auth:{user:from,pass:appPassword.replace(/\s/g,'')},tls:{minVersion:'TLSv1.2',rejectUnauthorized:true},connectionTimeout:10000,greetingTimeout:10000,socketTimeout:15000,logger:false,debug:false});
 return async job=>{
  if(!uuid.test(job?.id||'')||!email(job.to))throw Error('invalid_claim');
  const messageId='auditar-panel-'+job.id;
  const result=await transport.sendMail({from:{name:'Auditar Soluções',address:from},to:[job.to],subject:'Auditar SST — Seu painel foi atualizado',messageId:'<'+messageId+'@gmail.com>',text:'Olá!\n\nO painel de acompanhamento de Segurança e Saúde do Trabalho da sua empresa recebeu novas atualizações.\n\nAcesse o sistema para consultar as informações, relatórios e acompanhar as adequações:\n'+origin+'\n\nAtenciosamente,\nAuditar Soluções\nSegurança e Saúde do Trabalho',disableFileAccess:true,disableUrlAccess:true});
  if(!Array.isArray(result?.accepted)||!result.accepted.some(x=>typeof x==='string'&&x.toLowerCase()===job.to.toLowerCase())||result.rejected?.length)throw Error('provider_not_confirmed');
  return messageId;
 };
}
export async function processPanelUpdates({enabled=false,claim,finish,send,limit=10}={}){
 if(!enabled)return {enabled:false,claimed:0,accepted:0,failed:0,skipped:0,historyPending:0};
 if([claim,finish,send].some(fn=>typeof fn!=='function')||!Number.isInteger(limit)||limit<1||limit>25)throw Error('worker_configuration_required');
 const totals={enabled:true,claimed:0,accepted:0,failed:0,skipped:0,historyPending:0};
 for(let i=0;i<limit;i++){
  const item=await claim();if(item?.state==='empty')break;
  if(item?.state==='skipped'){totals.skipped++;continue;}
  if(item?.state!=='claimed'||!uuid.test(item.id)||!email(item.to))throw Error('invalid_claim');
  totals.claimed++;let providerId=null;
  try{providerId=await send(item);}catch{}
  if(typeof providerId!=='string'||!/^[A-Za-z0-9_-]{1,128}$/.test(providerId))providerId=null;
  if(providerId)totals.accepted++;else totals.failed++;
  // Never auto-retry after ambiguous acceptance; a stale reservation is finalized by SQL.
  try{if(await finish(item.id,providerId!==null,providerId)!==true)throw Error('finish_failed');}catch{totals.historyPending++;}
 }
 return totals;
}
