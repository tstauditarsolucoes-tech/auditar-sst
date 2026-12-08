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

export function createPostgresMediaRoute({verify,transaction,syncEpoch}){
 return createPrivateMediaRoute({verify,syncEpoch,serviceFor:({subject,scope})=>postgresPrivateMedia({subject,scope,transaction})});
}
