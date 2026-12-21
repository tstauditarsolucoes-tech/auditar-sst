import {test} from 'node:test';
import assert from 'node:assert/strict';
import {configuration,databaseState,r2State,makeServer} from './server.mjs';
const env={SST_ENVIRONMENT:'homologacao',SST_NATIVE_ENABLED:'false'};
test('environment guard and opt-in probe', async()=>{
  assert.equal(configuration(env).port,8080);
  assert.throws(()=>configuration({...env,SST_NATIVE_ENABLED:'true'}));
  assert.throws(()=>configuration({...env,SST_ENVIRONMENT:'production'}));
  assert.throws(()=>configuration({...env,PORT:'80'}));
  const never=()=>{throw Error('must not connect')};
  assert.equal(await databaseState(env,never),'not_configured');
  assert.equal(await databaseState({...env,SST_FLY_QA_DB_PREFLIGHT:'true'},never),'blocked');
  assert.equal(await databaseState({...env,SST_FLY_QA_DB_PREFLIGHT:'true',SST_DATABASE_URL:'synthetic'},async()=>({ok:true})),'ready');
  assert.equal(await databaseState({...env,SST_FLY_QA_DB_PREFLIGHT:'true',SST_DATABASE_URL:'synthetic'},never),'blocked');
});
for(const database of ['not_configured','ready','blocked']) test(`health only: ${database}`,async ()=>{
  const server=makeServer({database});
  await new Promise(resolve=>server.listen(0,'127.0.0.1',resolve));
  const url=`http://127.0.0.1:${server.address().port}`;
  try {
    const r=await fetch(url+'/api/health');
    assert.equal(r.status,database==='blocked'?503:200);
    assert.equal(r.headers.get('cache-control'),'no-store');
    assert.deepEqual(await r.json(),{ok:database!=='blocked',service:'auditar-sst-fly-qa',environment:'homologacao',apiEnabled:false,database,r2:'not_configured'});
    const live=await fetch(url+'/api/live');
    assert.equal(live.status,200);
    assert.deepEqual(await live.json(),{ok:true,service:'auditar-sst-fly-qa',environment:'homologacao',apiEnabled:false});
    assert.equal((await fetch(url+'/api/live',{method:'POST'})).status,405);
    assert.equal((await fetch(url+'/api/v1/device/session')).status,404);
    assert.equal((await fetch(url+'/api/health',{method:'POST'})).status,405);
  } finally {await new Promise(resolve=>server.close(resolve));}
});

const marker='Auditar SST - homologacao: teste de armazenamento sem dados de clientes.';
const r2env={...env,SST_FLY_QA_R2_PREFLIGHT:'true',SST_R2_QA_READ_TOKEN:'synthetic'};
test('R2 probe only reads the fixed private QA marker, with no redirects',async()=>{
  const never=()=>{throw Error('must not connect')};
  assert.equal(await r2State(env,never),'not_configured');
  assert.equal(await r2State({...r2env,SST_R2_QA_READ_TOKEN:''},never),'blocked');
  assert.equal(await r2State(r2env,async(url,options)=>{
    assert.equal(url,'https://api.cloudflare.com/client/v4/accounts/ea1bb9956bb1415b95f33aee8927c8dc/r2/buckets/auditar-sst-qa-media/objects/qa-diagnostic-20261221.txt');
    assert.equal(options.headers.Authorization,'Bearer synthetic');
    assert.equal(options.redirect,'error');
    assert.equal(options.method,'GET');
    return new Response(marker);
  }),'ready');
  assert.equal(await r2State(r2env,async()=>new Response(marker,{status:403})),'blocked');
  assert.equal(await r2State(r2env,async()=>new Response('different')),'blocked');
  assert.equal(await r2State(r2env,async()=>new Response(marker+'extra')),'blocked');
  assert.equal(await r2State(r2env,never),'blocked');
});
test('R2 failure makes health fail closed without exposing secrets',async()=>{
  const server=makeServer({database:'ready',r2:'blocked'});
  await new Promise(resolve=>server.listen(0,'127.0.0.1',resolve));
  try {
    const r=await fetch(`http://127.0.0.1:${server.address().port}/api/health`);
    assert.equal(r.status,503);
    assert.deepEqual(await r.json(),{ok:false,service:'auditar-sst-fly-qa',environment:'homologacao',apiEnabled:false,database:'ready',r2:'blocked'});
  } finally {await new Promise(resolve=>server.close(resolve));}
});
