import test from 'node:test';
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {fileURLToPath} from 'node:url';
import {deploymentTarget,targetConfig,targetPostgresOptions,APP,ORIGIN,BRANCH,AUTH_BASE,EPOCH,ENVIRONMENT,R2} from './config.mjs';
import {createFlyHomologationCloudflareMediaBridges,createProductionCloudflareMediaBridges} from '../central_neon/cloudflare-r2-media-v1.mjs';

// Two pinned targets only: production and the Fly homologation app.
// Nothing here reaches a network, database or bucket.
const root=fileURLToPath(new URL('..',import.meta.url));
const prod=deploymentTarget('auditar-sst-prod'),qa=deploymentTarget('auditar-sst-qa');
const plain=t=>({...t,hosts:[...t.hosts],r2:{...t.r2}});
const envFor=t=>({FLY_APP_NAME:t.app,SST_ENVIRONMENT:t.environment,NEON_BRANCH_ID:t.branch,SST_NATIVE_ENABLED:'false',
 SST_SYNC_EPOCH:t.epoch,SST_AUTH_BASE_URL:t.authBase,SST_AUTH_JWKS_URL:t.authBase+'/.well-known/jwks.json',SST_AUTH_ORIGIN:t.origin});
const url=(host,user='auditar_sst_native_login')=>'postgresql://'+user+':synthetic@'+host+'/neondb?sslmode=disable';

test('production target keeps the exact values already pinned',()=>{
 assert.deepEqual(plain(prod),{app:'auditar-sst-prod',origin:'https://auditar-sst-prod.fly.dev',branch:'br-solitary-poetry-be269aeb',
  authBase:'https://ep-shy-haze-bemmfxt1.neonauth.c-9.us-east-2.aws.neon.tech/neondb/auth',epoch:'sst-producao-limpa-20261222',environment:'producao',
  hosts:['ep-shy-haze-bemmfxt1.c-9.us-east-2.aws.neon.tech','ep-shy-haze-bemmfxt1-pooler.c-9.us-east-2.aws.neon.tech'],
  r2:{bucket:'auditar-sst-prod-media',keyVar:'SST_R2_PROD_ACCESS_KEY_ID',tokenVar:'SST_R2_PROD_TOKEN',
   diagnosticKey:'diagnostics/connection-check-20261222.txt',diagnosticMarker:'Auditar SST - production storage connectivity check; no customer data.'}});
 // Outside Fly (tests, local tools) the active target remains production.
 assert.deepEqual([APP,ORIGIN,BRANCH,AUTH_BASE,EPOCH,ENVIRONMENT,R2.bucket],
  [prod.app,prod.origin,prod.branch,prod.authBase,prod.epoch,'producao','auditar-sst-prod-media']);
});

test('homologation target is only the Fly QA app, the verification branch and the QA bucket',()=>{
 assert.deepEqual(plain(qa),{app:'auditar-sst-qa',origin:'https://auditar-sst-qa.fly.dev',branch:'br-snowy-lab-besdjf1f',
  authBase:'https://ep-round-credit-bei9u7i6.neonauth.c-9.us-east-2.aws.neon.tech/neondb/auth',epoch:'sst-homologacao-fly-20261223',environment:'homologacao',
  hosts:['ep-round-credit-bei9u7i6.c-9.us-east-2.aws.neon.tech','ep-round-credit-bei9u7i6-pooler.c-9.us-east-2.aws.neon.tech'],
  r2:{bucket:'auditar-sst-qa-media',keyVar:'SST_R2_QA_MEDIA_ACCESS_KEY_ID',tokenVar:'SST_R2_QA_MEDIA_TOKEN',
   diagnosticKey:'diagnostics/connection-check-homologacao-20261223.txt',diagnosticMarker:'Auditar SST - homologacao storage connectivity check; no customer data.'}});
 assert.ok(Object.isFrozen(qa)&&Object.isFrozen(qa.hosts)&&Object.isFrozen(qa.r2));
 for(const app of ['auditar-sst-homologacao','AUDITAR-SST-QA','',undefined,'__proto__','toString','constructor'])
  assert.throws(()=>deploymentTarget(app),/unknown_deployment_target/);
});

test('each target accepts only its own Fly environment',()=>{
 assert.equal(targetConfig(qa,envFor(qa)).port,8080);
 assert.equal(targetConfig(prod,envFor(prod)).port,8080);
 assert.throws(()=>targetConfig(qa,envFor(prod)),/wrong_production_environment/);
 assert.throws(()=>targetConfig(prod,envFor(qa)),/wrong_production_environment/);
 for(const [key,value] of Object.entries(envFor(prod))){
  if(key==='SST_NATIVE_ENABLED')continue;
  assert.throws(()=>targetConfig(qa,{...envFor(qa),[key]:value}),/wrong_production_environment/,key);
 }
 assert.throws(()=>targetConfig(qa,{...envFor(qa),SST_NATIVE_ENABLED:'true'}),/wrong_production_environment/);
 assert.throws(()=>targetConfig(qa,{...envFor(qa),PORT:'80'}),/invalid_port/);
});

test('database endpoint, restricted role and strict TLS are pinned per target',()=>{
 for(const host of qa.hosts){
  const o=targetPostgresOptions(qa,url(host));
  assert.deepEqual([o.host,o.port,o.user,o.database,o.ssl.rejectUnauthorized],[host,5432,'auditar_sst_native_login','neondb',true]);
  assert.throws(()=>targetPostgresOptions(prod,url(host)),/invalid_production_database/);
 }
 for(const host of prod.hosts){
  assert.equal(targetPostgresOptions(prod,url(host)).host,host);
  assert.throws(()=>targetPostgresOptions(qa,url(host)),/invalid_production_database/);
 }
 assert.throws(()=>targetPostgresOptions(qa,url(qa.hosts[0],'neondb_owner')),/invalid_production_database/);
 assert.throws(()=>targetPostgresOptions(qa,url(qa.hosts[0]).replace('/neondb?','/other?')),/invalid_production_database/);
});

test('QA media bridge never accepts production settings, and production never QA',()=>{
 const transaction=async()=>{},binding={put:async()=>null,get:async()=>null};
 assert.ok(Object.isFrozen(createFlyHomologationCloudflareMediaBridges({env:envFor(qa),transaction,binding})));
 assert.throws(()=>createFlyHomologationCloudflareMediaBridges({env:envFor(prod),transaction,binding}),/homologation R2 disabled/);
 assert.throws(()=>createProductionCloudflareMediaBridges({env:envFor(qa),transaction,binding}),/production R2 disabled/);
 for(const key of ['FLY_APP_NAME','SST_ENVIRONMENT','NEON_BRANCH_ID','SST_SYNC_EPOCH'])
  assert.throws(()=>createFlyHomologationCloudflareMediaBridges({env:{...envFor(qa),[key]:envFor(prod)[key]},transaction,binding}),/homologation R2 disabled/,key);
});

test('Fly homologation config matches the pinned QA target and nothing from production',async()=>{
 const {readFile}=await import('node:fs/promises');
 const text=await readFile(new URL('./fly.homologacao.toml',import.meta.url),'utf8');
 assert.match(text,/^app = "auditar-sst-qa"$/m);
 assert.match(text,/^\s+dockerfile = "fly_sst_prod\/Dockerfile"$/m);
 const section=text.split(/^\[env\]$/m)[1].split(/^\[/m)[0];
 const env=Object.fromEntries([...section.matchAll(/^\s+([A-Z0-9_]+) = "([^"]*)"$/mg)].map(m=>[m[1],m[2]]));
 assert.equal(targetConfig(qa,{...env,FLY_APP_NAME:'auditar-sst-qa'}).port,8080);
 assert.equal(env.SST_AUTH_ISSUER,new URL(qa.authBase).origin);
 assert.equal(env.SST_AUTH_AUDIENCE,new URL(qa.authBase).origin);
 for(const key of ['SST_IDENTITY_SYNC_STAGE','SST_MEDIA_STAGE','SST_CLIENT_PANEL_STAGE','SST_CLIENT_MEDIA_STAGE','SST_CLIENT_PORTAL_PREVIEW',
  'SST_ADMIN_PANEL_STAGE','SST_TECH_PUBLICATION_STAGE','SST_TECH_PUBLICATION_MEDIA_STAGE',
  'SST_ORIGINAL_FULL_PANEL_QA','SST_FIRST_ACCESS_STAGE','SST_CLIENT_INVITE_QA','SST_CIPA_STAFF_QA','SST_CIPA_STAFF_WRITE_QA','SST_TECH_DOCUMENTS_QA','SST_CIPA_MEMBER_QA','SST_CIPA_MEMBER_WRITE_QA','SST_CIPA_MEMBER_INVITE_QA','SST_DIRECTOR_INVITE_QA','SST_TECH_LEGACY_QA'])assert.equal(env[key],'true',key);
 // QA panel and invitation settings survive Web re-packaging; account bindings
 // remain secrets. Web enrollment and the generated build commit remain absent.
 for(const key of ['SST_FIRST_ACCESS_QA_BINDINGS','SST_FIRST_ACCESS_EMAIL_SHA256','SST_FIRST_ACCESS_SUBJECT','SST_TECH_WEB_ENROLL_STAGE','SST_TECH_WEB_PREVIEW','SST_WEB_CANDIDATE_COMMIT'])assert.equal(env[key],undefined,key);
 // The app AI stays off until the owner authorizes it; its key is a secret, never in the file.
 assert.equal(env.SST_ORIGINAL_AI_QA,undefined);
 assert.equal(env.GEMINI_API_KEY,undefined);
 assert.equal(env.SST_AI_MODES_QA.split(',').includes('medical_pdf_import'),false);
 for(const pin of ['auditar-sst-prod','ep-shy-haze-bemmfxt1','br-solitary-poetry-be269aeb','sst-producao-limpa-20261222','producao'])
  assert.equal(text.includes(pin),false,pin);
});

test('inside the Fly QA app the whole server selects the homologation target',()=>{
 const code=`
  const c=await import('./fly_sst_prod/config.mjs');
  const {createProductionR2}=await import('./fly_sst_prod/r2-production.mjs');
  const {createProductionMediaRoute}=await import('./fly_sst_prod/production-media-runtime.mjs');
  const {makeProductionServer}=await import('./fly_sst_prod/server.mjs');
  const t=c.deploymentTarget('auditar-sst-qa');
  const env={FLY_APP_NAME:t.app,SST_ENVIRONMENT:t.environment,NEON_BRANCH_ID:t.branch,SST_NATIVE_ENABLED:'false',SST_SYNC_EPOCH:t.epoch,
   SST_AUTH_BASE_URL:t.authBase,SST_AUTH_JWKS_URL:t.authBase+'/.well-known/jwks.json',SST_AUTH_ORIGIN:t.origin,SST_MEDIA_STAGE:'true',
   SST_R2_QA_MEDIA_ACCESS_KEY_ID:'0'.repeat(32),SST_R2_QA_MEDIA_TOKEN:'q'.repeat(40)};
  const urls=[];
  const r2=createProductionR2({env,fetcher:async u=>{urls.push(u);return new Response(null,{status:404});}});
  const probe=await r2.probe();
  let productionSecrets='accepted';
  try{createProductionR2({env:{...env,SST_R2_QA_MEDIA_ACCESS_KEY_ID:'',SST_R2_QA_MEDIA_TOKEN:'',SST_R2_PROD_ACCESS_KEY_ID:'0'.repeat(32),SST_R2_PROD_TOKEN:'p'.repeat(40)}});}
  catch(e){productionSecrets=e.message;}
  const {createClientPanelMedia}=await import('./fly_sst_prod/client-panel-media-runtime.mjs');
  createProductionMediaRoute({env,verify:async()=>'subject',transaction:async()=>{},binding:r2.binding});
  createClientPanelMedia({env:{...env,SST_CLIENT_MEDIA_STAGE:'true'},binding:r2.binding,verify:async()=>'subject',transaction:async()=>{}});
  const server=makeProductionServer({probe:async()=>'not_configured'});
  await new Promise(r=>server.listen(0,'127.0.0.1',r));
  const live=await (await fetch('http://127.0.0.1:'+server.address().port+'/api/live')).json();
  server.close();
  console.log(JSON.stringify({target:[c.APP,c.ORIGIN,c.BRANCH,c.AUTH_BASE,c.EPOCH,c.ENVIRONMENT,c.R2.bucket],probe,read:urls[0],productionSecrets,live}));`;
 const run=app=>JSON.parse(execFileSync(process.execPath,['--input-type=module','-e',code],
  {cwd:root,encoding:'utf8',env:{...process.env,FLY_APP_NAME:app}}));
 const out=run('auditar-sst-qa');
 assert.deepEqual(out.target,[qa.app,qa.origin,qa.branch,qa.authBase,qa.epoch,'homologacao','auditar-sst-qa-media']);
 assert.equal(out.probe,'blocked');
 assert.equal(out.read,'https://ea1bb9956bb1415b95f33aee8927c8dc.r2.cloudflarestorage.com/auditar-sst-qa-media/diagnostics/connection-check-homologacao-20261223.txt');
 assert.equal(out.productionSecrets,'production_r2_not_configured');
 assert.deepEqual(out.live,{ok:true,service:'auditar-sst-qa',environment:'homologacao',apiEnabled:false});
 // The same image inside any other app cannot reach the QA target settings.
 assert.throws(()=>run('auditar-sst-prod'));
});
