// Temporary first access for pre-created provider accounts. Production retains one pinned account. This never
// creates an SST identity or grants any role. Activation is a separate owner action.
import {createHash,randomBytes,timingSafeEqual} from 'node:crypto';
const prefix='/api/v1/auth/first-access/';
const operations=new Map([
 [prefix+'email-code',{provider:'email-otp/send-verification-otp',fields:['email'],send:true}],
 [prefix+'verify-email',{provider:'email-otp/verify-email',fields:['email','otp']}],
 [prefix+'password-code',{provider:'email-otp/request-password-reset',fields:['email'],send:true}],
 [prefix+'set-password',{provider:'email-otp/reset-password',fields:['email','otp','password']}]
]);
export const firstAccessPath=path=>operations.has(path);
const json=(status,data)=>Response.json(data,{status,headers:{'Cache-Control':'private, no-store','X-Content-Type-Options':'nosniff'}});
const fail=(status,error)=>json(status,{ok:false,error});
const DIGEST=/^[a-f0-9]{64}$/;
const SUBJECT=/^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$/;
const QA_ORIGIN='https://auditar-sst-qa.fly.dev';
const QA_APP='auditar-sst-qa';
function validatedBindings(rows){
 if(!Array.isArray(rows)||rows.length<1||rows.length>5||
    rows.some(row=>!row||typeof row!=='object'||Array.isArray(row)||Object.keys(row).length!==2||
      typeof row.emailDigest!=='string'||typeof row.subject!=='string'||!DIGEST.test(row.emailDigest)||!SUBJECT.test(row.subject))||
    new Set(rows.map(row=>row.emailDigest)).size!==rows.length||
    new Set(rows.map(row=>row.subject)).size!==rows.length)throw Error('first_access_not_configured');
 return rows.map(row=>({emailDigest:row.emailDigest,subject:row.subject}));
}
// QA enrollment is only for an explicit bounded allowlist of synthetic provider
// identities, never a public signup or a permission grant. No values in the repo.
export function firstAccessConfiguration(env,app){
 // QA client invitations (20261228): the allowlist is the pending invitation
 // registered by a global admin in the database, never a request field.
 const invites=env.SST_CLIENT_INVITE_QA,members=env.SST_CIPA_MEMBER_INVITE_QA,directors=env.SST_DIRECTOR_INVITE_QA;
 // Minha CIPA invitations (20261228) only extend the client invitation mode.
 if(directors!==undefined&&(directors!=='true'||invites!=='true'||env.SST_ORIGINAL_FULL_PANEL_QA!=='true'))throw Error('first_access_not_configured');
 if(members!==undefined&&(members!=='true'||invites!=='true'))throw Error('first_access_not_configured');
 if(invites!==undefined){
  if(invites!=='true'||app!==QA_APP||env.FLY_APP_NAME!==QA_APP||env.SST_ENVIRONMENT!=='homologacao'||env.SST_FIRST_ACCESS_STAGE!=='true'||
     env.SST_FIRST_ACCESS_QA_BINDINGS!==undefined||env.SST_FIRST_ACCESS_EMAIL_SHA256!==undefined||env.SST_FIRST_ACCESS_SUBJECT!==undefined)throw Error('first_access_not_configured');
  return {clientInvites:true,...(members==='true'?{cipaMemberInvites:true}:{}),...(directors==='true'?{directorInvites:true}:{})};
 }
 const qa=env.SST_FIRST_ACCESS_QA_BINDINGS;
 if(qa!==undefined){
  if(app!==QA_APP||env.FLY_APP_NAME!==QA_APP||env.SST_ENVIRONMENT!=='homologacao'||
     env.SST_FIRST_ACCESS_STAGE!=='true'||env.SST_FIRST_ACCESS_EMAIL_SHA256!==undefined||
     env.SST_FIRST_ACCESS_SUBJECT!==undefined||typeof qa!=='string'||qa.length>1200)throw Error('first_access_not_configured');
  let rows;try{rows=JSON.parse(qa);}catch{throw Error('first_access_not_configured');}
  return {qaBindings:validatedBindings(rows)};
 }
 return env.SST_FIRST_ACCESS_STAGE==='true'?{emailDigest:env.SST_FIRST_ACCESS_EMAIL_SHA256,subject:env.SST_FIRST_ACCESS_SUBJECT}:null;
}
export function createFirstAccessStage({baseUrl,origin,emailDigest,subject,qaBindings,clientInvites=false,cipaMemberInvites=false,directorInvites=false,transaction,limitLogin,fetcher=fetch}){
 const base=new URL(baseUrl);
 if(base.protocol!=='https:'||base.username||base.password||base.search||base.hash||
    typeof transaction!=='function'||typeof limitLogin!=='function')throw Error('first_access_not_configured');
 if(qaBindings!==undefined&&(origin!==QA_ORIGIN||emailDigest!==undefined||subject!==undefined))throw Error('first_access_not_configured');
 if(clientInvites!==false&&(clientInvites!==true||origin!==QA_ORIGIN||qaBindings!==undefined||emailDigest!==undefined||subject!==undefined))throw Error('first_access_not_configured');
 if(cipaMemberInvites!==false&&(cipaMemberInvites!==true||clientInvites!==true))throw Error('first_access_not_configured');
 if(directorInvites!==false&&(directorInvites!==true||clientInvites!==true))throw Error('first_access_not_configured');
 const expected=clientInvites?[]:validatedBindings(qaBindings??[{emailDigest,subject}]).map(row=>({digest:Buffer.from(row.emailDigest,'hex'),subject:row.subject}));
 // One provider call: fixed path, our origin, bounded response, nothing forwarded.
 const provider=async(path,payload)=>{
  const r=await fetcher(new URL(base.href.replace(/\/$/,'')+'/'+path),{method:'POST',headers:{'Content-Type':'application/json',Origin:origin},body:JSON.stringify(payload),redirect:'error',cache:'no-store',signal:AbortSignal.timeout(12000)});
  if(!r.ok){await r.body?.cancel();return {status:r.status,data:null};}
  const reader=r.body?.getReader();if(!reader)throw Error('provider_unavailable');
  let size=0;const chunks=[];
  try{while(true){const {done,value}=await reader.read();if(done)break;size+=value.byteLength;if(size>65536){await reader.cancel();throw Error('provider_unavailable');}chunks.push(Buffer.from(value));}}finally{reader.releaseLock();}
  return {status:r.status,data:JSON.parse(new TextDecoder('utf-8',{fatal:true}).decode(Buffer.concat(chunks,size)))};
 };
 const accountStatus=subject=>transaction(subject,async q=>(await q('SELECT auditar_sst.account_status() AS result',[])).rows[0]?.result);
 const lookup=(statement,email)=>transaction('',async q=>(await q(statement,[JSON.stringify({email})])).rows[0]?.result);
 // A pending client invitation comes first; a Minha CIPA invitation only
 // when that flag is on. The kind decides which function accepts it.
 const pendingInvite=async email=>{
  const candidates=[];
  const client=await lookup("SELECT auditar_sst.original_client_invite_v1('pending',NULL,$1::jsonb) AS result",email);
  if(client?.ok===true&&client.available===true)candidates.push({...client,kind:'client'});
  if(cipaMemberInvites){
   const member=await lookup("SELECT auditar_sst.cipa_member_invite_v1('pending',NULL,$1::jsonb) AS result",email);
   if(member?.ok===true&&member.available===true)candidates.push({...member,kind:'cipa'});
  }
  if(directorInvites){
   let director;try{director=await lookup("SELECT auditar_sst.original_director_v1('pending',$1::jsonb) AS result",email);}catch(e){if(e?.code!=='42883')throw e;}
   if(director?.ok===true&&director.available===true)candidates.push({...director,kind:'director'});
  }
  return candidates.length===1?candidates[0]:{ok:true,available:false};
 };

 const acceptInvite={
  client:"SELECT auditar_sst.original_client_invite_v1('accept',NULL,NULL) AS result",
  cipa:"SELECT auditar_sst.cipa_member_invite_v1('accept',NULL,NULL) AS result",
  director:"SELECT auditar_sst.original_director_v1('accept','{}'::jsonb) AS result"
 };
 const payloadFor=(op,email,body)=>({email,...(op.provider==='email-otp/send-verification-otp'?{type:'email-verification'}:{}),...(op.fields.includes('otp')?{otp:body.otp}:{}),...(op.fields.includes('password')?{password:body.password}:{})});
 const formatError=(op,body)=>op.fields.includes('otp')&&!/^\d{6,10}$/.test(body.otp)?fail(400,'invalid_code'):
  op.fields.includes('password')&&(body.password.length<12||body.password.length>128||/[\x00-\x1f\x7f]/.test(body.password))?fail(400,'invalid_password'):null;
 // Invited client: the pending invitation is the allowlist; the provider
 // account is created on step 1 with a random password the client replaces.
 const inviteFlow=async(req,op,body,email)=>{
  let found;
  try{if(await limitLogin({request:req,email})!==true)return fail(429,'too_many_attempts');found=await pendingInvite(email);}catch{return fail(503,'provider_unavailable');}
  if(found?.ok!==true||found.available!==true||!Object.hasOwn(acceptInvite,found.kind))return fail(403,'first_access_unavailable');
  const kind=found.kind;
  const bad=formatError(op,body);if(bad)return bad;
  let subject=found.subject??null;
  if(subject===null&&op.provider!=='email-otp/send-verification-otp')return fail(409,'confirm_email_first');
  try{
   if(subject!==null){
    if(!SUBJECT.test(subject))return fail(503,'provider_unavailable');
    if((await accountStatus(subject))?.registered!==false)return fail(403,'first_access_unavailable');
   }
   if(subject===null){
    const created=await provider('sign-up/email',{email,name:typeof found.name==='string'?found.name:email,password:randomBytes(32).toString('base64url')});
    if(!created.data||String(created.data.user?.email??'').toLowerCase()!==email)return fail(503,'provider_unavailable');
    found=await pendingInvite(email);subject=found?.subject??null;
    if(found?.available!==true||found.kind!==kind||!SUBJECT.test(subject??'')||(await accountStatus(subject))?.registered!==false)return fail(503,'provider_unavailable');
   }
   const r=await provider(op.provider,payloadFor(op,email,body));
   if(!r.data)return fail(r.status===429?429:op.send?503:400,r.status===429?'too_many_attempts':op.send?'provider_unavailable':'code_or_password_rejected');
   if(op.provider==='email-otp/verify-email'){
    if(r.data.status!==true||r.data.user?.id!==subject||r.data.user?.emailVerified!==true)return fail(503,'provider_unavailable');
   }else if(r.data.success!==true)return fail(503,'provider_unavailable');
   if(op.provider==='email-otp/reset-password'){
    // Reported, never hidden: a set password without acceptance can retry step 2.
    let accepted=false;
    try{const a=await transaction(subject,async q=>(await q(acceptInvite[kind],[])).rows[0]?.result);accepted=a?.ok===true&&a.accepted===true;}catch{}
    return json(200,kind==='cipa'?{ok:true,accepted,kind}:{ok:true,accepted});
   }
   return json(200,{ok:true});
  }catch{return fail(503,'provider_unavailable');}
 };
 return async req=>{
  const u=new URL(req.url),op=operations.get(u.pathname);
  if(!op)return null;
  if(req.method!=='POST')return fail(405,'method_not_allowed');
  if(u.origin!==origin||u.search||req.headers.get('origin')!==origin||req.headers.has('authorization'))return fail(403,'forbidden');
  if(req.headers.get('content-type')?.split(';')[0].trim()!=='application/json'||!req.body)return fail(400,'invalid_request');
  if(req.headers.has('content-encoding')&&req.headers.get('content-encoding')!=='identity')return fail(415,'invalid_request');
  let body;
  try{
   const reader=req.body.getReader(),parts=[];let size=0;
   try{while(true){const {done,value}=await reader.read();if(done)break;size+=value.byteLength;if(size>4096){await reader.cancel();return fail(413,'payload_too_large');}parts.push(Buffer.from(value));}
    body=JSON.parse(new TextDecoder('utf-8',{fatal:true}).decode(Buffer.concat(parts,size)));
   }finally{reader.releaseLock();}
  }catch{return fail(400,'invalid_request');}
  if(!body||typeof body!=='object'||Array.isArray(body)||Object.keys(body).length!==op.fields.length||
     !op.fields.every(k=>Object.hasOwn(body,k)&&typeof body[k]==='string'))return fail(400,'invalid_request');
  const email=body.email.trim().toLowerCase();
  if(email.length>254||! /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email))return fail(400,'invalid_request');
  if(clientInvites)return inviteFlow(req,op,body,email);
  const candidateDigest=createHash('sha256').update(email).digest();
  let selected=null;
  for(const candidate of expected)if(timingSafeEqual(candidateDigest,candidate.digest))selected=candidate;
  if(!selected)return fail(403,'first_access_unavailable');
  const subject=selected.subject;
  if(op.fields.includes('otp')&&!/^\d{6,10}$/.test(body.otp))return fail(400,'invalid_code');
  if(op.fields.includes('password')&&(body.password.length<12||body.password.length>128||/[\x00-\x1f\x7f]/.test(body.password)))return fail(400,'invalid_password');
  try{
   // Candidate is fixed server-side; never use a client-selected subject.
   // Once the owner creates the application account, this enrollment closes.
   const s=await transaction(subject,async q=>(await q('SELECT auditar_sst.account_status() AS result',[])).rows[0]?.result);
   if(s?.registered!==false)return fail(403,'first_access_unavailable');
   if(await limitLogin({request:req,email})!==true)return fail(429,'too_many_attempts');
   const payload={email,...(op.provider==='email-otp/send-verification-otp'?{type:'email-verification'}:{}),...(op.fields.includes('otp')?{otp:body.otp}:{}),...(op.fields.includes('password')?{password:body.password}:{})};
   const r=await fetcher(new URL(base.href.replace(/\/$/,'')+'/'+op.provider),{method:'POST',headers:{'Content-Type':'application/json',Origin:origin},body:JSON.stringify(payload),redirect:'error',cache:'no-store',signal:AbortSignal.timeout(12000)});
   if(!r.ok){await r.body?.cancel();return fail(r.status===429?429:op.send?503:400,r.status===429?'too_many_attempts':op.send?'provider_unavailable':'code_or_password_rejected');}
   const reader=r.body?.getReader();if(!reader)return fail(503,'provider_unavailable');
   let size=0;const chunks=[];
   try{while(true){const {done,value}=await reader.read();if(done)break;size+=value.byteLength;if(size>65536){await reader.cancel();return fail(503,'provider_unavailable');}chunks.push(Buffer.from(value));}}finally{reader.releaseLock();}
   const d=JSON.parse(new TextDecoder('utf-8',{fatal:true}).decode(Buffer.concat(chunks,size)));
   if(op.provider==='email-otp/verify-email'){
    if(d.status!==true||d.user?.id!==subject||d.user?.emailVerified!==true)return fail(503,'provider_unavailable');
   }else if(d.success!==true)return fail(503,'provider_unavailable');
   // Never forward the provider session, cookies, OTPs, password or user object.
   return json(200,{ok:true});
  }catch{return fail(503,'provider_unavailable');}
 };
}

