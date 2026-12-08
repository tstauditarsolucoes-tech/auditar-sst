// Native Android/Windows authentication. The JWT is verified independently
// of the provider response; the database returns only eligible memberships.
const error=(status,code)=>({status,data:{error:code}});
const epochOk=e=>typeof e==='string'&&/^[A-Za-z0-9_-]{16,100}$/.test(e);
export async function deviceProfile({subject,transaction,syncEpoch}){
 if(!epochOk(syncEpoch))return error(503,'sync_not_configured');
 const profile=await transaction(subject,async q=>(await q('SELECT auditar_sst.device_session() AS result',[])).rows[0].result);
 if(profile?.ok!==true||profile.account!==subject||!['admin','tecnico'].includes(profile.role)||!Array.isArray(profile.companies))return error(403,'forbidden');
 return {status:200,data:{ok:true,protocol:'sst-sync-v1',epoch:syncEpoch,profile}};
}
export async function deviceLogin({body,login,verify,transaction,syncEpoch}){
 if(!login||!epochOk(syncEpoch))return error(503,'sync_not_configured');
 if(!body||typeof body!=='object'||Array.isArray(body)||typeof body.email!=='string'||typeof body.password!=='string'||body.email.length>254||body.password.length<1||body.password.length>1024||!/^\S+@\S+\.\S+$/.test(body.email.trim()))return error(400,'invalid_credentials');
 let session;try{session=await login(body.email.trim().toLowerCase(),body.password);}catch{return error(503,'service_unavailable');}
 if(!session||typeof session.token!=='string'||session.token.length>8192)return error(401,'invalid_credentials');
 let subject;try{subject=await verify(session.token);if(typeof subject!=='string'||!subject||subject.length>512||subject!==session.subject)throw Error();}catch{return error(401,'invalid_token');}
 try{const result=await deviceProfile({subject,transaction,syncEpoch});if(result.status!==200)return result;return {status:200,data:{...result.data,token:session.token}};}
 catch(e){return error(e?.code==='42501'?403:503,e?.code==='42501'?'forbidden':'service_unavailable');}
}
