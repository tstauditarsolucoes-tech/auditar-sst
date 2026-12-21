import test from 'node:test';
import assert from 'node:assert/strict';
import http from 'node:http';
import fs from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import {createHash} from 'node:crypto';
import {startFlyServer} from './fly-server.mjs';
const required=['restricted_role','expected_login','no_subject','schema_ok','session_ok','limiter_ok','media_ok','media_private','limits_private','followup_ok','client_catalog_ok','external_report_ok','external_photo_ok','external_report_private','external_photo_private','action_ok','action_private','action_no_public','correction_evidence_ok','correction_evidence_private','correction_evidence_no_public','least_privilege'];
const good=Object.fromEntries(required.map(k=>[k,true]));
const pools=[];
const openPools=()=>pools.filter(p=>p.ends===0).length;
class Pool{
 constructor(){this.ends=0;pools.push(this);}
 row(){return good;}
 async connect(){return {query:async sql=>({rows:sql.includes('restricted_role')?[this.row()]:[]}),release(){}};}
 async end(){this.ends++;}
}
class FailingPreflightPool extends Pool{row(){return {...good,least_privilege:false};}}
const jose={jwtVerify:async()=>{throw Error('not used in this test');},createRemoteJWKSet:()=>async()=>null};
const env={SST_FLY_ENABLED:'true',SST_ENVIRONMENT:'homologacao',SST_NATIVE_ENABLED:'true',
 FLY_APP_NAME:'auditar-sst-homologacao',SST_FLY_APP:'auditar-sst-homologacao',SST_AUTH_ORIGIN:'https://auditar-sst-homologacao.fly.dev',
 SST_DATABASE_URL:'postgresql://auditar_sst_native_login:qa@ep-divine-butterfly-bea0o7k0.c-9.us-east-2.aws.neon.tech/neondb',
 SST_AUTH_BASE_URL:'https://auth.qa.example',SST_AUTH_JWKS_URL:'https://auth.qa.example/jwks',SST_AUTH_ISSUER:'https://auth.qa.example',
 SST_AUTH_AUDIENCE:'https://auth.qa.example',SST_AUTH_ALGORITHMS:'EdDSA',SST_LOGIN_LIMIT_SECRET:'fixture-only-not-a-real-secret-32b!',
 SST_SYNC_EPOCH:'sst-homologacao-20261208-v1'};
async function sitePackage(){
 const dir=await fs.mkdtemp(path.join(os.tmpdir(),'sst-fly-server-')),html='<!doctype html><title>Auditar SST</title>';
 await fs.writeFile(path.join(dir,'index.html'),html);
 await fs.writeFile(path.join(dir,'SHA256SUMS'),`${createHash('sha256').update(html).digest('hex')}  index.html\n`);
 return dir;
}
const siteDir=await sitePackage(),corruptedDir=await sitePackage(),missingDir=await fs.mkdtemp(path.join(os.tmpdir(),'sst-fly-missing-'));
await fs.appendFile(path.join(corruptedDir,'index.html'),'x');
const keepAliveAgent=new http.Agent({keepAlive:true});
function get(app,p,{agent}={}){
 return new Promise((resolve,reject)=>{
  http.get({host:'127.0.0.1',port:app.server.address().port,path:p,agent,headers:{host:'auditar-sst-homologacao.fly.dev','x-forwarded-proto':'https'}},res=>{
   const chunks=[];res.on('data',c=>chunks.push(c));res.on('end',()=>resolve({status:res.statusCode,body:Buffer.concat(chunks).toString()}));
  }).on('error',reject);
 });
}
test('starts after preflight, serves health and site, closes once with a keep-alive client',async()=>{
 const app=await startFlyServer({env,Pool,jose,siteRoot:siteDir,downloadRoot:missingDir,listenPort:0});
 const h=await get(app,'/api/health');assert.equal(h.status,200);
 const body=JSON.parse(h.body);
 assert.deepEqual(Object.keys(body).sort(),['app','downloads','environment','ok','service','site']);
 assert.equal(body.environment,'homologacao');assert.equal(body.app,'auditar-sst-homologacao');assert.equal(body.downloads,null);
 assert.match(body.site,/^[0-9a-f]{64}$/);
 assert.equal((await get(app,'/',{agent:keepAliveAgent})).status,200);
 const started=Date.now();await Promise.all([app.close(),app.close()]);assert.ok(Date.now()-started<2000);
 assert.equal(openPools(),0);assert.ok(pools.every(p=>p.ends===1));
});
test('refuses to start on failed preflight or corrupted site, ending every pool',async()=>{
 await assert.rejects(startFlyServer({env,Pool:FailingPreflightPool,jose,siteRoot:siteDir,downloadRoot:missingDir,listenPort:0}),{message:'database_preflight_failed'});
 await assert.rejects(startFlyServer({env,Pool,jose,siteRoot:corruptedDir,downloadRoot:missingDir,listenPort:0}),{message:'package_invalid'});
 await assert.rejects(startFlyServer({env:{...env,SST_FLY_APP:'outro'},Pool,jose,siteRoot:siteDir,downloadRoot:missingDir,listenPort:0}),{message:'invalid_app'});
 assert.equal(openPools(),0);assert.ok(pools.every(p=>p.ends===1));
});
