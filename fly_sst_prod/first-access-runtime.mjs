// Temporary first access for the one pre-created provider account. This never
// creates an SST identity or grants any role. Activation is a separate owner action.
import {createHash,timingSafeEqual} from 'node:crypto';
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
export function createFirstAccessStage({baseUrl,origin,emailDigest,subject,transaction,limitLogin,fetcher=fetch}){
 const base=new URL(baseUrl);
 if(base.protocol!=='https:'||base.username||base.password||base.search||base.hash||! /^[a-f0-9]{64}$/.test(emailDigest??'')||
 !/^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$/.test(subject??'')||typeof transaction!=='function'||typeof limitLogin!=='function')throw Error('first_access_not_configured');
 const expected=Buffer.from(emailDigest,'hex');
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
  if(!timingSafeEqual(createHash('sha256').update(email).digest(),expected))return fail(403,'first_access_unavailable');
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
