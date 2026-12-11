// Restricted one-shot synthetic remote QA. Never use as production entrypoint.
import pg from 'pg';
import * as jose from 'jose';
import {createHash} from 'node:crypto';
import {createCloudflareAdapter} from './cloudflare-worker-adapter.mjs';
const company='8390c42a-174d-4b91-9508-31164f180001',asset='8390c42a-174d-4b91-9508-31164f180002';
const record='qa-hyperdrive-media-20261211',subject='qa-hyperdrive-media-20261211-staff';
const epoch='qa-hyperdrive-20261211',origin='https://qa.invalid',issuer='https://identity.qa.invalid',audience='auditar-synthetic-remote';
const bytes=Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+a3ioAAAAASUVORK5CYII=','base64');
const sha256=createHash('sha256').update(bytes).digest('hex'),mime='image/png',kind='signature';
const path='/api/v1/companies/'+company+'/media/'+kind+'/'+record+'/'+asset+'?epoch='+epoch;
const key='companies/'+company+'/inspections/'+record+'/'+kind+'/'+asset+'/'+sha256;
const headers={'Cache-Control':'private, no-store','X-Robots-Tag':'noindex, nofollow','X-Content-Type-Options':'nosniff'};
const out=(status,data)=>Response.json(data,{status,headers});
export default {async fetch(request,env){
 const u=new URL(request.url);
 if(request.method!=='GET'||u.pathname!=='/api/qa/hyperdrive-media'||u.search)return out(404,{ok:false});
 const expiry=Number(env.SST_QA_EXPIRES);
 if(env.SST_QA_ENABLED!=='true'||!Number.isSafeInteger(expiry)||expiry<=Date.now()||expiry>Date.now()+300000)return out(410,{ok:false});
 let stage='setup';
 try{
  const {privateKey,publicKey}=await jose.generateKeyPair('ES256',{extractable:true});
  const jwk={...await jose.exportJWK(publicKey),kid:'synthetic-qa',alg:'ES256',use:'sig'};
  const localJose={...jose,createRemoteJWKSet(url,opts){if(url.href!==issuer+'/jwks')throw Error('unexpected issuer');return jose.createRemoteJWKSet(url,{...opts,[jose.customFetch]:async()=>Response.json({keys:[jwk]})});}};
  const sign=async(sub=subject,aud=audience)=>new jose.SignJWT({role:'authenticated'}).setProtectedHeader({alg:'ES256',kid:jwk.kid}).setSubject(sub).setIssuer(issuer).setAudience(aud).setIssuedAt().setExpirationTime(Math.floor(Date.now()/1000)+120).sign(privateKey);
  const token=await sign();
  const runtime={...env,SST_ENVIRONMENT:'homologacao',SST_CLOUDFLARE_ENABLED:'true',SST_NATIVE_ENABLED:'true',SST_HYPERDRIVE_CACHE_DISABLED_CONFIRMED:'true',SST_R2_MEDIA_HTTP_QA:'true',SST_R2_SHADOW_ENABLED:'true',SST_R2_PROVIDER_RECEIPTS_QA:'true',SST_R2_QA_COMPANY_ID:company,SST_R2_QA_NEON_BRANCH_ID:'br-still-shape-bekdrile',SST_R2_QA_NEON_PROJECT_ID:'plain-lake-39845601',SST_R2_QA_NEON_ENDPOINT_ID:'ep-hidden-truth-bewlb7d0',SST_AUTH_BASE_URL:issuer,SST_AUTH_JWKS_URL:issuer+'/jwks',SST_AUTH_ISSUER:issuer,SST_AUTH_AUDIENCE:audience,SST_AUTH_ALGORITHMS:'ES256',SST_AUTH_ORIGIN:origin,SST_LOGIN_LIMIT_SECRET:'synthetic-only-no-real-account-secret',SST_SYNC_EPOCH:epoch};
  const handle=createCloudflareAdapter({Pool:pg.Pool,jose:localJose});
  const call=(method,jwt=token,p=path)=>handle(new Request(origin+p,{method,headers:{authorization:'Bearer '+jwt,'CF-Connecting-IP':'192.0.2.10','content-type':mime,'x-content-sha256':sha256},...(method==='PUT'?{body:bytes}:{})}),runtime);
  stage='invalid_jwt';if((await call('PUT',await sign(subject,'wrong'))).status!==401)throw Error('bad JWT accepted');
  stage='foreign_company';if((await call('GET',token,path.replace(company,'8390c42a-174d-4b91-9508-31164f180099'))).status!==404)throw Error('foreign route');
  stage='write';const first=await call('PUT');const saved=await first.json();if(![200,201].includes(first.status)||saved.ok!==true||saved.asset?.sha256!==sha256||saved.asset?.size!==bytes.length)return out(503,{ok:false,stage,status:first.status,error:saved.error??'invalid_ack'});
  stage='retry';const retry=await call('PUT');if(retry.status!==200)throw Error('retry failed');
  stage='read';const response=await call('GET');if(response.status!==200||response.headers.get('x-content-sha256')!==sha256||!Buffer.from(await response.arrayBuffer()).equals(bytes))throw Error('download mismatch');
  stage='object';const object=await env.SST_MEDIA.get(key);if(!object||object.size!==bytes.length||object.httpMetadata?.contentType!==mime||!Buffer.from(await object.arrayBuffer()).equals(bytes))throw Error('R2 mismatch');
  stage='unauthorized_subject';if((await call('GET',await sign('qa-hyperdrive-no-membership'))).status!==403)throw Error('unlinked account accepted');
  return out(200,{ok:true,syntheticOnly:true,hyperdrive:true,neonWrite:true,r2Verified:true,immutableRetry:true,downloadIntegrity:true,invalidJwtRejected:true,foreignCompanyBlocked:true,unlinkedAccountBlocked:true,firstStatus:first.status});
 }catch{return out(503,{ok:false,stage});}
}};
