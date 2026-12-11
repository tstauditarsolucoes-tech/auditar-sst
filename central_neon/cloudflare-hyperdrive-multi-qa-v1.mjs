// Restricted one-shot synthetic remote QA. Never use as production entrypoint.
import pg from 'pg';
import * as jose from 'jose';
import {createHash} from 'node:crypto';
import {createCloudflareAdapter} from './cloudflare-worker-adapter.mjs';
import {createSstDatabase} from './native-infrastructure.mjs';
const company='8390c42a-174d-4b91-9508-31164f180011',actor='8390c42a-174d-4b91-9508-31164f180013';
const record='qa-hyperdrive-multi-20261211',subject='qa-hyperdrive-multi-20261211-staff';
const epoch='qa-hyperdrive-20261211',origin='https://qa.invalid',issuer='https://identity.qa.invalid',audience='auditar-synthetic-remote';
const bytes=Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+a3ioAAAAASUVORK5CYII=','base64');
const jpg=Buffer.from('/9j/4AAQSkZJRgABAQAAAQABAAD/2wBDAAgGBgcGBQgHBwcJCQgKDBQNDAsLDBkSEw8UHRofHh0aHBwgJC4nICIsIxwcKDcpLDAxNDQ0Hyc5PTgyPC4zNDL/2wBDAQkJCQwLDBgNDRgyIRwhMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjL/wAARCAABAAEDASIAAhEBAxEB/8QAFAABAAAAAAAAAAAAAAAAAAAAAP/EABQQAQAAAAAAAAAAAAAAAAAAAAD/xAAUAQEAAAAAAAAAAAAAAAAAAAAA/8QAFBEBAAAAAAAAAAAAAAAAAAAAAP/aAAwDAQACEQMRAD8AAA//2Q==','base64');
function minimalPdf(){
 const objects=['<< /Type /Catalog /Pages 2 0 R >>','<< /Type /Pages /Kids [3 0 R] /Count 1 >>','<< /Type /Page /Parent 2 0 R /MediaBox [0 0 72 72] /Contents 4 0 R >>','<< /Length 0 >>\nstream\nendstream'];
 let data='%PDF-1.4\n';const offsets=[0];
 for(const [i,object] of objects.entries()){offsets.push(Buffer.byteLength(data));data+=(i+1)+' 0 obj\n'+object+'\nendobj\n';}
 const xref=Buffer.byteLength(data);
 data+='xref\n0 5\n0000000000 65535 f \n'+offsets.slice(1).map(n=>String(n).padStart(10,'0')+' 00000 n \n').join('')+'trailer\n<< /Size 5 /Root 1 0 R >>\nstartxref\n'+xref+'\n%%EOF\n';
 return Buffer.from(data);
}

const pdf=minimalPdf(),hash=b=>createHash('sha256').update(b).digest('hex');
const id=n=>'8390c42a-174d-4b91-9508-31164f1800'+n;
const ronda='ronda-'+id('15'),reportId=id('16'),externalAsset=id('17');
const route='/api/v1/companies/'+company;
const headers={'Cache-Control':'private, no-store','X-Robots-Tag':'noindex, nofollow','X-Content-Type-Options':'nosniff'};
const out=(status,data)=>Response.json(data,{status,headers});
export default {async fetch(request,env){
 const u=new URL(request.url);
 if(request.method!=='GET'||u.pathname!=='/api/qa/hyperdrive-multi'||u.search)return out(404,{ok:false});
 const expiry=Number(env.SST_QA_EXPIRES);
 if(env.SST_QA_ENABLED!=='true'||!Number.isSafeInteger(expiry)||expiry<=Date.now()||expiry>Date.now()+300000)return out(410,{ok:false});
 let stage='setup';
 try{
  const {privateKey,publicKey}=await jose.generateKeyPair('ES256',{extractable:true});
  const jwk={...await jose.exportJWK(publicKey),kid:'synthetic-qa',alg:'ES256',use:'sig'};
  const localJose={...jose,createRemoteJWKSet(url,opts){if(url.href!==issuer+'/jwks')throw Error('unexpected issuer');return jose.createRemoteJWKSet(url,{...opts,[jose.customFetch]:async()=>Response.json({keys:[jwk]})});}};
  const sign=async(sub=subject,aud=audience)=>new jose.SignJWT({role:'authenticated'}).setProtectedHeader({alg:'ES256',kid:jwk.kid}).setSubject(sub).setIssuer(issuer).setAudience(aud).setIssuedAt().setExpirationTime(Math.floor(Date.now()/1000)+120).sign(privateKey);
  const token=await sign();
  const runtime={...env,SST_ENVIRONMENT:'homologacao',SST_CLOUDFLARE_ENABLED:'true',SST_NATIVE_ENABLED:'true',SST_HYPERDRIVE_CACHE_DISABLED_CONFIRMED:'true',SST_R2_MEDIA_HTTP_QA:'true',SST_R2_SHADOW_ENABLED:'true',SST_R2_PROVIDER_RECEIPTS_QA:'true',SST_R2_RONDA_QA:'true',SST_R2_EXTERNAL_QA:'true',SST_R2_QA_COMPANY_ID:company,SST_R2_QA_NEON_BRANCH_ID:'br-still-shape-bekdrile',SST_R2_QA_NEON_PROJECT_ID:'plain-lake-39845601',SST_R2_QA_NEON_ENDPOINT_ID:'ep-hidden-truth-bewlb7d0',SST_AUTH_BASE_URL:issuer,SST_AUTH_JWKS_URL:issuer+'/jwks',SST_AUTH_ISSUER:issuer,SST_AUTH_AUDIENCE:audience,SST_AUTH_ALGORITHMS:'ES256',SST_AUTH_ORIGIN:origin,SST_LOGIN_LIMIT_SECRET:'synthetic-only-no-real-account-secret',SST_SYNC_EPOCH:epoch};
  const handle=createCloudflareAdapter({Pool:pg.Pool,jose:localJose});
  const call=(method,p,body=null,mime=null,jwt=token)=>handle(new Request(origin+p,{method,headers:{authorization:'Bearer '+jwt,'CF-Connecting-IP':'192.0.2.10',...(mime?{'content-type':mime}:{}),...(Buffer.isBuffer(body)?{'x-content-sha256':hash(body)}:{})},...(body!==null?{body:Buffer.isBuffer(body)?body:JSON.stringify(body)}:{})}),runtime);
  const confirm=async(p,b,mime,body)=>{const res=await call('PUT',p,body??b,mime);const j=await res.json();if(![200,201].includes(res.status)||j.ok!==true||(j.asset?.sha256??j.sha256)!==hash(b))throw Error('upload '+res.status+' '+j.error);return res.status;};
  const read=async(p,b)=>{const res=await call('GET',p);if(res.status!==200||res.headers.get('x-content-sha256')!==hash(b)||!Buffer.from(await res.arrayBuffer()).equals(b))throw Error('download');};
  const object=async(key,b,mime)=>{const obj=await env.SST_MEDIA.get(key);if(!obj||obj.size!==b.length||obj.httpMetadata?.contentType!==mime||!Buffer.from(await obj.arrayBuffer()).equals(b))throw Error('object');};
  const results=[];
  for(const [kind,rec,asset,b,mime,prefix] of [
   ['photo',record,id('12'),jpg,'image/jpeg','inspections/'+record+'/photo/'],
   ['pdf',record,id('14'),pdf,'application/pdf','inspections/'+record+'/pdf/'],
   ['photo',ronda,id('18'),bytes,'image/png','ronda/'+ronda+'/photo/']
  ]){
   stage='internal_'+kind+'_'+(rec===ronda?'ronda':'inspection');
   const p=route+'/media/'+kind+'/'+rec+'/'+asset+'?epoch='+epoch;
   await confirm(p,b,mime); // diagnostic itself may be replayed by HTTP client
   if(await confirm(p,b,mime)!==200)throw Error('retry');
   await read(p,b);await object('companies/'+company+'/'+prefix+asset+'/'+hash(b),b,mime);
   results.push(stage);
  }
  const reportPath=route+'/external-reports/'+reportId;
  const payload={filename:'qa.pdf',base64:pdf.toString('base64')};
  stage='external_pdf';
  await confirm(reportPath,pdf,'application/json',payload);await confirm(reportPath,pdf,'application/json',payload);
  await read(reportPath+'/file',pdf);await object('companies/'+company+'/external-reports/'+reportId+'/'+hash(pdf)+'.pdf',pdf,'application/pdf');
  // Publication uses the original authorized SQL function; no new public route.
  const pool=new pg.Pool({connectionString:env.SST_DB.connectionString,max:1,connectionTimeoutMillis:8000});
  try{
   const {transaction}=createSstDatabase(pool);
   const q=(sql,args)=>transaction(subject,async run=>(await run(sql,args)).rows[0]?.result);
   stage='publish';
   const review={sha256:hash(pdf),title:'QA synthetic report',site:'QA only',inspectedAt:'2026-12-11T12:00:00-03:00',reviewedForPrivacy:true,confirmed:true,findings:[{title:'QA synthetic finding',description:'Synthetic only',recommendation:'QA only',classification:'medium',sourcePage:1}]};
   const published=await q('SELECT auditar_sst.external_report_v1($1::uuid,$2::uuid,$3,$4::jsonb) AS result',[company,reportId,'publish',JSON.stringify(review)]);
   if(published?.status!=='published')throw Error('publish');
   await confirm(reportPath,pdf,'application/json',payload);await read(reportPath+'/file',pdf);
   results.push('external_pdf_published_retry');
   const listed=await q('SELECT auditar_sst.external_report_findings_v1($1::uuid,$2::uuid) AS result',[company,reportId]);
   const finding=listed?.items?.[0]?.id;if(!finding||listed.items.length!==1)throw Error('finding');
   stage='external_photo';const photoPath=route+'/findings/'+finding+'/external-photos/'+externalAsset;
   const photoPayload={base64:jpg.toString('base64'),sourcePage:1,confirmedSource:true,reviewedForPrivacy:true};
   await confirm(photoPath,jpg,'application/json',photoPayload);await confirm(photoPath,jpg,'application/json',photoPayload);
   await read(photoPath,jpg);await object('companies/'+company+'/findings/'+finding+'/external-photos/'+externalAsset+'/'+hash(jpg)+'.jpg',jpg,'image/jpeg');
   results.push('external_photo');
   stage='unauthorized';if((await call('GET',photoPath,null,null,await sign('qa-hyperdrive-no-membership'))).status!==403)throw Error('external access');
   if((await call('PUT',photoPath,photoPayload,'application/json',await sign(subject,'wrong'))).status!==401)throw Error('bad JWT');
  }finally{await pool.end();}
  return out(200,{ok:true,syntheticOnly:true,results,verifiedObjects:5,invalidJwtRejected:true,unlinkedAccountBlocked:true});
 }catch(e){return out(503,{ok:false,stage,reason:String(e?.message??'failure').slice(0,80)});}
}};
