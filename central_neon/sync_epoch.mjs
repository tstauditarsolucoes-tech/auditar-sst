// Gate compartilhado pela API Neon. Sem epoch provisionado: bloqueio por padrão.
export async function syncEpochGate({method,url,syncEpoch,subject,transaction}){
 const u=url instanceof URL?url:new URL(url,'http://localhost');
 const syncRoute=/^\/api\/v1\/companies\/[^/]+\/sync\/(?:push|pull|publish-inspection|publication-preview)$/.test(u.pathname);
 const ready=typeof syncEpoch==='string'&&/^[A-Za-z0-9_-]{16,100}$/.test(syncEpoch);
 const error=(status,code)=>({status,data:{error:code}});
 if(method==='GET'&&u.pathname==='/api/v1/sync/capabilities'){
  if(!ready)return error(503,'sync_not_configured');
  const profile=await transaction(subject,async q=>(await q('SELECT auditar_sst.account_status() AS result',[])).rows[0].result);
  if(!profile?.registered||!profile.active||!['admin','tecnico'].includes(profile.role))return error(403,'forbidden');
  return {status:200,data:{ok:true,protocol:'sst-sync-v1',epoch:syncEpoch}};
 }
 if(syncRoute){
  if(!ready)return error(503,'sync_not_configured');
  const epochs=u.searchParams.getAll('epoch');
  if(epochs.length!==1||epochs[0]!==syncEpoch)return error(409,'sync_epoch_mismatch');
 }
 return null;
}
export function hasDuplicateChanges(changes){
 return new Set(changes.map(c=>JSON.stringify([c.table,c.id]))).size!==changes.length;
}
