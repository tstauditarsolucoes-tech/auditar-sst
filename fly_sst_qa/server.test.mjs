import {test} from 'node:test';
import assert from 'node:assert/strict';
import {configuration,databaseState,makeServer} from './server.mjs';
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
    assert.equal((await fetch(url+'/api/v1/device/session')).status,404);
    assert.equal((await fetch(url+'/api/health',{method:'POST'})).status,405);
  } finally {await new Promise(resolve=>server.close(resolve));}
});
