// Auditar SST: hosting smoke test only. No database, storage, secrets or personal data.
export default {
 async fetch(request) {
  const url=new URL(request.url);
  const headers={'Cache-Control':'no-store','X-Content-Type-Options':'nosniff','X-Robots-Tag':'noindex, nofollow'};
  if(request.method!=='GET')return Response.json({ok:false,error:'method_not_allowed'},{status:405,headers});
  if(!['/','/api/health','/api/v1/health'].includes(url.pathname)||url.search)return Response.json({ok:false,error:'not_found'},{status:404,headers});
  return Response.json({ok:true,service:'auditar-sst',environment:'homologacao',host:'neon-functions',revision:'health-v1',apiEnabled:false,storageEnabled:false},{headers});
 }
};
