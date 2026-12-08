// Dedicated member login and dashboard. No technical device session.
const headers={'Cache-Control':'private, no-store','X-Content-Type-Options':'nosniff'};
const json=(status,data)=>Response.json(data,{status,headers});
const fail=(status,error)=>json(status,{ok:false,error});
async function readLogin(req){
 if(req.headers.get('content-type')?.split(';')[0].trim()!=='application/json'||!req.body||
 (req.headers.has('content-encoding')&&req.headers.get('content-encoding')!=='identity'))return null;
 const reader=req.body.getReader(),chunks=[];let n=0;
 try{while(true){const {done,value}=await reader.read();if(done)break;n+=value.byteLength;if(n>8192){await reader.cancel();return null;}chunks.push(Buffer.from(value));}
 return JSON.parse(new TextDecoder('utf-8',{fatal:true}).decode(Buffer.concat(chunks,n)));
 }catch{return null;}finally{reader.releaseLock();}
}
export function createCipaMemberRouter({verify,login,transaction,limitLogin}){
 const profile=subject=>transaction(subject,async q=>(await q('SELECT auditar_sst.cipa_member_portal_reminders_v1() AS result',[])).rows[0]?.result);
 const valid=r=>r?.ok===true&&r.protocol==='cipa-member-v2'&&r.memberOnly===true&&typeof r.profile?.memberId==='string';
 return async req=>{
  const p=new URL(req.url).pathname,isLogin=p==='/api/v1/cipa/member/login';
  if(!isLogin&&p!=='/api/v1/cipa/member/dashboard')return null;
  if(req.method!==(isLogin?'POST':'GET'))return fail(405,'method_not_allowed');
  try{
   let token,subject;
   if(isLogin){
    const b=await readLogin(req);
    if(!b||typeof b!=='object'||Array.isArray(b)||Object.keys(b).some(k=>!['email','password'].includes(k))||typeof b.email!=='string'||typeof b.password!=='string'||b.email.length>254||b.password.length<1||b.password.length>1024||!/^\S+@\S+\.\S+$/.test(b.email.trim()))return fail(400,'invalid_credentials');
    const email=b.email.trim().toLowerCase();
    if(await limitLogin({request:req,email})!==true)return fail(429,'too_many_attempts');
    const s=await login(email,b.password);
    if(!s||typeof s.token!=='string'||s.token.length>8192)return fail(401,'invalid_credentials');
    token=s.token;try{subject=await verify(token);}catch{return fail(401,'invalid_token');}
    if(subject!==s.subject)return fail(401,'invalid_token');
   }else{
    token=/^Bearer ([A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+)$/.exec(req.headers.get('authorization')??'')?.[1];
    if(!token||token.length>8192)return fail(401,'authentication_required');
    try{subject=await verify(token);}catch{return fail(401,'authentication_required');}
   }
   if(typeof subject!=='string'||!subject.trim()||subject.length>512)return fail(401,'authentication_required');
   const r=await profile(subject);
   if(!valid(r))return fail(403,'forbidden');
   return json(200,isLogin?{ok:true,protocol:'cipa-member-v2',token,profile:r.profile}:r);
  }catch(e){return fail(e?.code==='42501'?403:e?.code==='23514'?409:503,e?.code==='42501'?'forbidden':e?.code==='23514'?'pilot_limit':'central_unavailable');}
 };
}
