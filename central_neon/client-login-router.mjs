// Customer-only sign-in. Provider identity must match the verified JWT.
const headers={'Cache-Control':'private, no-store','X-Content-Type-Options':'nosniff'};
const json=(status,data)=>Response.json(data,{status,headers});
const fail=(status,error)=>json(status,{ok:false,error});
async function readBody(req){
 if(req.headers.get('content-type')?.split(';')[0].trim()!=='application/json'||!req.body||
  (req.headers.has('content-encoding')&&req.headers.get('content-encoding')!=='identity'))return null;
 const reader=req.body.getReader(),chunks=[];let size=0;
 try{while(true){const {done,value}=await reader.read();if(done)break;size+=value.byteLength;
  if(size>8192){await reader.cancel();return null;}chunks.push(Buffer.from(value));}
  return JSON.parse(new TextDecoder('utf-8',{fatal:true}).decode(Buffer.concat(chunks,size)));
 }catch{return null;}finally{reader.releaseLock();}
}
export function createClientLoginRouter({verify,login,transaction,limitLogin}){
 return async req=>{
  const url=new URL(req.url);
  if(url.pathname!=='/api/v1/panels/client/login')return null;
  if(req.method!=='POST')return fail(405,'method_not_allowed');
  // Browser requests must originate from this same site. No CORS or cookies.
  const origin=req.headers.get('origin');
  if(origin&&origin!==url.origin)return fail(403,'forbidden');
  try{
   const p=await readBody(req);
   if(!p||typeof p!=='object'||Array.isArray(p)||Object.keys(p).some(k=>!['email','password'].includes(k))||
    typeof p.email!=='string'||p.email.length>254||!/^\S+@\S+\.\S+$/.test(p.email.trim())||
    typeof p.password!=='string'||p.password.length<1||p.password.length>1024)return fail(400,'invalid_credentials');
   const email=p.email.trim().toLowerCase();
   if(await limitLogin({request:req,email})!==true)return fail(429,'too_many_attempts');
   const s=await login(email,p.password);
   if(!s||typeof s.token!=='string'||s.token.length>8192)return fail(401,'invalid_credentials');
   let subject;try{subject=await verify(s.token);}catch{return fail(401,'invalid_credentials');}
   if(typeof subject!=='string'||!subject.trim()||subject.length>512||subject!==s.subject)return fail(401,'invalid_credentials');
   const catalog=await transaction(subject,async q=>(await q('SELECT auditar_sst.client_panel_catalog_v1(NULL::uuid) AS result',[])).rows[0]?.result);
   if(catalog?.ok!==true||catalog.protocol!=='client-panel-v1'||catalog.profile?.role!=='cliente'||!Array.isArray(catalog.companies)||catalog.companies.length>200)return fail(403,'forbidden');
   return json(200,{...catalog,token:s.token});
  }catch(e){return fail(e?.code==='42501'?403:503,e?.code==='42501'?'forbidden':'central_unavailable');}
 };
}
