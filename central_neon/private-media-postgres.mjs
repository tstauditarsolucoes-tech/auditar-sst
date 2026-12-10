// Creates a request-scoped service using the API's verified-subject transaction.
// No shared DB credentials or direct table access. Homologation only.
import {privateMediaService} from './private-media.mjs';
import {createPrivateMediaRoute} from './private-media-route.mjs';
export function postgresPrivateMedia({subject,transaction,scope}){
 if(typeof subject!=='string'||!subject||typeof transaction!=='function'||!scope)throw new TypeError('invalid configuration');
 const s=Object.freeze({...scope});
 const same=q=>q.subject===subject&&q.companyId===s.companyId&&q.recordId===s.recordId&&q.kind===s.kind&&q.assetId===s.assetId;
 const params=[s.companyId,s.recordId,s.kind,s.assetId];
 const run=(sql,args)=>transaction(subject,async q=>(await q(sql,args)).rows[0]?.result);
 return privateMediaService({
  authorize:async q=>same(q)&&(await run('SELECT auditar_sst.private_media_allowed_v1($1::uuid,$2) AS result',params.slice(0,2)))===true,
  storage:{
   async putIfAbsent(_key,{meta,bytes}){
    if(!same({...meta,subject}))throw Error('scope mismatch');
    return run('SELECT auditar_sst.private_media_put_v1($1::uuid,$2,$3,$4::uuid,$5,$6,decode($7,\'base64\')) AS result',
     [...params,meta.mime,meta.sha256,bytes.toString('base64')]);
   },
   async get(_key){
    const row=await run('SELECT auditar_sst.private_media_get_v1($1::uuid,$2,$3,$4::uuid) AS result',params);
    if(row==null)return null;
    return {meta:row.meta,bytes:Buffer.from(row.base64,'base64')};
   }
  }
 });
}

// Reuse the existing binary validation and immutable acknowledgement contract.
// The Ronda SQL functions independently authorize exact manifest metadata.
// No table read or write is performed with owner credentials.
export function postgresRondaPhoto({subject,scope,transaction}){
 const s=Object.freeze({...scope});
 const params=[s.companyId,s.recordId,s.assetId];
 const same=q=>q.subject===subject&&q.companyId===s.companyId&&q.recordId===s.recordId&&q.assetId===s.assetId&&q.kind==='photo';
 const fail=(status,error)=>({status,data:{ok:false,error}});
 const run=(sql,args)=>transaction(subject,async q=>(await q(sql,args)).rows[0]?.result);
 // Each call owns its error state. The service's generic error handling
 // cannot inadvertently turn a denial into a successful acknowledgement.
 const invoke=async(action,input)=>{
  if(!same({...input.scope,subject:input.subject}))return fail(403,'forbidden');
  let dbError=null,downloadHash=null;
  const query=async(sql,args)=>{try{return await run(sql,args);}catch(e){dbError=e?.code;throw e;}};
  const service=privateMediaService({
   authorize:async q=>same(q),
   storage:{
    async putIfAbsent(_key,{meta,bytes}){
     if(!same({...meta,subject}))throw Error('scope mismatch');
     return query("SELECT auditar_sst.ronda_photo_put_v1($1::uuid,$2,$3::uuid,$4,$5,decode($6,'base64')) AS result",[...params,meta.mime,meta.sha256,bytes.toString('base64')]);
    },
    async get(){
     const row=await query('SELECT auditar_sst.ronda_photo_get_v1($1::uuid,$2,$3::uuid) AS result',params);
     if(row==null)return null;
     downloadHash=row.meta?.sha256;
     return {meta:row.meta,bytes:Buffer.from(row.base64,'base64')};
    }
   }
  });
  const result=await service[action](input);
  if(dbError==='42501')return fail(403,'forbidden');
  if(dbError==='23505')return fail(409,'asset_conflict');
  if(dbError==='54000')return fail(413,'media_quota_exceeded');
  if(dbError==='22023')return fail(400,'invalid_media');
  if(action==='download'&&result.status===200)return {...result,headers:{...result.headers,'X-Content-SHA256':downloadHash}};
  return result;
 };
 return {upload:input=>invoke('upload',input),download:input=>invoke('download',input)};
}

export function createPostgresMediaRoute({verify,transaction,syncEpoch,allowRondaPhoto=false}){
 return createPrivateMediaRoute({verify,syncEpoch,serviceFor:({subject,scope})=>{
  if(scope.recordId.startsWith('ronda-')){
   if(allowRondaPhoto!==true||scope.kind!=='photo'||!/^ronda-[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(scope.recordId)){
    const deny=async()=>({status:403,data:{ok:false,error:'forbidden'}});
    return {upload:deny,download:deny};
   }
   return postgresRondaPhoto({subject,scope,transaction});
  }
  return postgresPrivateMedia({subject,scope,transaction});
 }});
}
