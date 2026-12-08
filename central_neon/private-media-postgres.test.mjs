import test from 'node:test';
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {createPostgresMediaRoute} from './private-media-postgres.mjs';
const company='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa',asset='bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb';
const epoch='sst-homologacao-20261207';
const bytes=Buffer.from('%PDF-1.7 QA'),sha=createHash('sha256').update(bytes).digest('hex');
const url='https://central.example/api/v1/companies/'+company+'/media/pdf/inspection-1/'+asset+'?epoch='+epoch;
test('request-scoped database adapter, no cross-account storage access',async()=>{
 let stored,subjects=[];
 const transaction=async(subject,fn)=>{
  subjects.push(subject);
  return fn(async(sql,args)=>{
   let result;
   if(sql.includes('allowed'))result=subject==='qa'&&args[0]===company&&args[1]==='inspection-1';
   else if(sql.includes('_put_')){
    assert.equal(subject,'qa');
    assert.deepEqual(args.slice(0,4),[company,'inspection-1','pdf',asset]);
    if(stored)result='exists';
    else{stored={meta:{companyId:company,recordId:'inspection-1',kind:'pdf',assetId:asset,mime:args[4],sha256:args[5],size:bytes.length},base64:args[6]};result='created';}
   }else if(sql.includes('_get_')){assert.equal(subject,'qa');result=stored;}
   else throw Error('unexpected SQL');
   return {rows:[{result}]};
  });
 };
 const handle=createPostgresMediaRoute({verify:async t=>t==='qa.qa.qa'?'qa':'other',transaction,syncEpoch:epoch});
 const put=()=>new Request(url,{method:'PUT',headers:{authorization:'Bearer qa.qa.qa','content-type':'application/pdf','x-content-sha256':sha},body:bytes});
 assert.equal((await handle(put())).status,201);
 assert.equal((await handle(put())).status,200);
 const res=await handle(new Request(url,{headers:{authorization:'Bearer qa.qa.qa'}}));
 assert.deepEqual(Buffer.from(await res.arrayBuffer()),bytes);
 assert.equal((await handle(new Request(url,{headers:{authorization:'Bearer other.qa.qa'}}))).status,403);
 assert.equal(subjects.at(-1),'other');
});
