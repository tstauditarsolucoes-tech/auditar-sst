// Actual jose signature validation + local Workers R2 binding + full original API
// composition. SQL is a strict test double: separate Neon rollback proofs cover SQL.
// No real account, remote network, production connection or credentials.
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import * as jose from 'jose';
import {createCloudflareAdapter} from './cloudflare-worker-adapter.mjs';

const company='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',asset='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb';
const other='cccccccc-cccc-4ccc-8ccc-cccccccccccc',record='qa-inspection-local',epoch='qa-epoch-1234567890';
const issuer='https://identity.qa.invalid',audience='auditar-local-qa',origin='https://qa.invalid';
const subject='qa-synthetic-staff',mime='image/png';
const png=Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+a3ioAAAAASUVORK5CYII=','base64');
const hash=createHash('sha256').update(png).digest('hex'),kind='signature';
const meta={companyId:company,recordId:record,kind,assetId:asset,mime,size:png.length,sha256:hash};
const key='companies/'+company+'/inspections/'+record+'/'+kind+'/'+asset+'/'+hash;
const path='/api/v1/companies/'+company+'/media/'+kind+'/'+record+'/'+asset+'?epoch='+epoch;
const rows=result=>({rows:[{result}]});

async function runLocalR2AuthQa(bucket){
 const {privateKey,publicKey}=await jose.generateKeyPair('ES256',{extractable:true});
 const wrong=await jose.generateKeyPair('ES256');
 const jwk={...await jose.exportJWK(publicKey),kid:'local-qa-key',alg:'ES256',use:'sig'};
 const jwks={keys:[jwk]};
 const localJose={...jose,createRemoteJWKSet(url,opts){
  assert.equal(url.href,issuer+'/jwks');
  return jose.createRemoteJWKSet(url,{...opts,[jose.customFetch]:async url=>{
   assert.equal(String(url),issuer+'/jwks');
   return Response.json(jwks);
  }});
 }};
 const sign=async({sub=subject,aud=audience,iss=issuer,role='authenticated',exp=Math.floor(Date.now()/1000)+120,key=privateKey}={})=>
  new jose.SignJWT({role}).setProtectedHeader({alg:'ES256',kid:jwk.kid}).setSubject(sub).setIssuer(iss).setAudience(aud).setIssuedAt().setExpirationTime(exp).sign(key);
 const token=await sign();
 let stored=null,reserved=false,verified=false,allowed=true,transactions=0,writes=0,reads=0,closed=0,preflightOk=true;
 const binding={async put(...args){writes++;return bucket.put(...args);},async get(...args){reads++;return bucket.get(...args);}};
 class Pool{
  constructor(options){assert.equal(options.connectionString,'local-test-double');}
  async end(){closed++;}
  async connect(){
   let active=false,scoped=false,actor=null;
   return {release(){assert.equal(active,false);},async query(sql,args=[]){
    if(sql.includes("session_user='auditar_sst_native_login'"))return {rows:[{expected_login:true,expected_db:true,restricted:true}]};
    if(sql.includes("current_setting('neon.branch_id'")){
     assert.deepEqual(args,['br-local-test','project-local-test','ep-local-test']);
     return {rows:[{expected_branch:preflightOk,expected_project:true,expected_endpoint:true,provider_settings:true,api_member:true,receipt_execute:true}]};
    }
    if(sql==='BEGIN'){assert.equal(active,false);active=true;transactions++;return {rows:[]};}
    if(sql==='COMMIT'||sql==='ROLLBACK'){assert.equal(active,true);active=false;scoped=false;actor=null;return {rows:[]};}
    assert.equal(active,true);
    if(sql==='SET LOCAL ROLE auditar_sst_api'){scoped=true;return {rows:[]};}
    assert.equal(scoped,true);
    if(sql.includes("set_config('auditar.subject'")){actor=args[0];return {rows:[]};}
    if(sql.startsWith('SET LOCAL statement_timeout'))return {rows:[]};
    assert.equal(args[0],company);
    if(sql.includes('private_media_allowed_v1'))return rows(allowed&&actor===subject);
    if(!allowed||actor!==subject){const e=new Error('forbidden');e.code='42501';throw e;}
    if(sql.includes('private_media_put_v1')){
     assert.deepEqual(args.slice(0,6),[company,record,kind,asset,mime,hash]);
     assert.deepEqual(Buffer.from(args[6],'base64'),png);
     if(stored)return rows('exists');
     stored=Buffer.from(args[6],'base64');return rows('created');
    }
    if(sql.includes('private_media_get_v1')){
     assert.deepEqual(args,[company,record,kind,asset]);return rows(stored?{meta,base64:stored.toString('base64')}:null);
    }
    if(sql.includes('r2_shadow_receipt_v1')){
     assert.deepEqual(args.slice(0,6),[company,'internal',record,asset,null,kind]);
     assert.ok(stored);const mode=args[6];
     if(mode==='reserve'||mode==='record_verified'){assert.equal(args[7],hash);assert.equal(args[8],png.length);}
     if(mode==='reserve')reserved=true;
     if(mode==='record_verified'){assert.equal(reserved,true);verified=true;}
     return rows({ok:true,...meta,provider:'cloudflare-r2',objectKey:key,reserved,verified});
    }
    throw Error('unexpected SQL: '+sql);
   }};
  }
 }
 const env={SST_ENVIRONMENT:'homologacao',SST_CLOUDFLARE_ENABLED:'true',SST_NATIVE_ENABLED:'true',SST_HYPERDRIVE_CACHE_DISABLED_CONFIRMED:'true',SST_R2_MEDIA_HTTP_QA:'true',SST_R2_SHADOW_ENABLED:'true',SST_R2_PROVIDER_RECEIPTS_QA:'true',SST_R2_QA_COMPANY_ID:company,SST_R2_QA_NEON_BRANCH_ID:'br-local-test',SST_R2_QA_NEON_PROJECT_ID:'project-local-test',SST_R2_QA_NEON_ENDPOINT_ID:'ep-local-test',SST_MEDIA:binding,SST_DB:{connectionString:'local-test-double'},SST_AUTH_BASE_URL:issuer,SST_AUTH_JWKS_URL:issuer+'/jwks',SST_AUTH_ISSUER:issuer,SST_AUTH_AUDIENCE:audience,SST_AUTH_ALGORITHMS:'ES256',SST_AUTH_ORIGIN:origin,SST_LOGIN_LIMIT_SECRET:'synthetic-local-only-not-a-real-secret',SST_SYNC_EPOCH:epoch};
 const handle=createCloudflareAdapter({Pool,jose:localJose});
 const request=(method='GET',jwt=token,p=path)=>new Request(origin+p,{method,headers:{authorization:'Bearer '+jwt,'CF-Connecting-IP':'192.0.2.10','content-type':mime,'x-content-sha256':hash},...(method==='PUT'?{body:png}:{})});
 for(const bad of [await sign({aud:'wrong'}),await sign({iss:'https://wrong.invalid'}),await sign({role:'admin'}),await sign({exp:Math.floor(Date.now()/1000)-60}),await sign({key:wrong.privateKey})]){
  const r=await handle(request('PUT',bad),env);assert.equal(r.status,401,await r.text());
 }
 assert.equal(transactions,0);assert.equal(writes,0);
 assert.equal((await handle(request('GET',token,path.replace(company,other)),env)).status,404);
 preflightOk=false;assert.equal((await handle(request('PUT'),env)).status,503);assert.equal(transactions,0);preflightOk=true;
 let res=await handle(request('PUT'),env);assert.equal(res.status,201,await res.clone().text());assert.deepEqual((await res.json()).asset,meta);assert.equal(verified,true);
 res=await handle(request('PUT'),env);assert.equal(res.status,200,await res.clone().text());
 assert.equal((await bucket.list()).objects.length,1);assert.equal(writes,2);
 res=await handle(request(),env);assert.equal(res.status,200);assert.equal(res.headers.get('x-content-sha256'),hash);assert.deepEqual(Buffer.from(await res.arrayBuffer()),png);
 const obj=await bucket.get(key);assert.equal(obj.httpMetadata.contentType,mime);
 // Synthetic local object removal tests recovery from original independently authorized bytes.
 await bucket.delete(key);res=await handle(request(),env);assert.equal(res.status,200);assert.deepEqual(Buffer.from(await res.arrayBuffer()),png);
 // The verified subject must still be authorized before fallback or R2 retrieval.
 allowed=false;const before=reads;res=await handle(request(),env);assert.equal(res.status,403);assert.equal(reads,before);
 assert.equal((await handle(request('PUT'),env)).status,403);
 assert.equal((await handle(request('GET',await sign({sub:'qa-other-staff'})),env)).status,403);
 assert.ok(closed>=10);
 return {ok:true,syntheticOnly:true,signedJwt:true,invalidJwtRejected:5,immutableRetry:true,integrity:true,fallback:true,revocation:true,crossCompany:true,wrongDatabase:true};
}
// CI-only Worker entry. Never use this as an application entrypoint.
export default {async fetch(request,env){
 const u=new URL(request.url);
 if(u.hostname!=='127.0.0.1'||u.pathname!=='/qa/authenticated-r2'||request.method!=='GET'||u.search||env.SST_LOCAL_R2_AUTH_QA!=='local-only'||!env.SST_MEDIA)return new Response(null,{status:404});
 try{return Response.json(await runLocalR2AuthQa(env.SST_MEDIA));}
 catch(e){return Response.json({ok:false,error:String(e?.stack??e).slice(0,1200)},{status:500});}
}};
