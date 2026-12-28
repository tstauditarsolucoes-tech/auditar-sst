import test from 'node:test';
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {createPublicationMediaStage} from './publication-media-runtime.mjs';
const c='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa',i='bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb',
 old='cccccccc-cccc-4ccc-cccc-cccccccccccc',next='dddddddd-dddd-4ddd-dddd-dddddddddddd';
const bytes=Buffer.from('%PDF-1.4\nFICTITIOUS QA TEST'),hash=createHash('sha256').update(bytes).digest('hex');
const body={action:'replace',inspectionId:i,recordId:'record',kind:'pdf',assetId:next,previousAssetId:old};
const epoch='qa-fixture',url='https://qa.invalid/api/v1/companies/'+c+'/sync/publication-media?epoch='+epoch;
function fixture({mediaStatus=200,digest=hash,dbCode=null,dbMessage='fixture'}={}){
 const calls=[];
 const route=createPublicationMediaStage({syncEpoch:epoch,
  verify:async token=>token==='staff.qa.test'?'staff':null,
  media:async req=>{calls.push(['media',new URL(req.url).pathname]);return new Response(mediaStatus===200?bytes:null,{status:mediaStatus,headers:{'content-type':'application/pdf','content-length':String(bytes.length),'x-content-sha256':digest}});},
  transaction:async(subject,run)=>run(async(sql,args)=>{calls.push(['db',subject,sql,args]);if(dbCode)throw Object.assign(Error(dbMessage),{code:dbCode});return {rows:[{result:{ok:true,shared:true,changed:true}}]};})
 });
 return {calls,post:(v=body,token='staff.qa.test')=>route(new Request(url,{method:'POST',headers:{authorization:'Bearer '+token,'content-type':'application/json'},body:JSON.stringify(v)}))};
}
test('replace validates actual bytes first; only then one atomic SQL call binds old PDF id',async()=>{
 const f=fixture();const r=await f.post();
 assert.equal(r.status,200);assert.deepEqual(await r.json(),{ok:true,shared:true,changed:true});
 assert.deepEqual(f.calls,[['media','/api/v1/companies/'+c+'/media/pdf/record/'+next],['db','staff','SELECT auditar_sst.original_publication_media_v1($1::uuid,$2::uuid,$3,$4,$5::uuid,$6,$7) AS result',[c,i,'record','pdf',next,'replace_pdf:'+old,hash]]]);
});
test('replacement accepts only distinct valid PDF identities and exact request fields',async()=>{
 for(const invalid of [{...body,kind:'photo'},{...body,previousAssetId:next},{...body,previousAssetId:'not-id'},{...body,previousAssetId:undefined},{...body,previousAssetId:old.toUpperCase()},{...body,extra:1},{...body,action:'replace_pdf:'+old}]){
  const f=fixture();assert.equal((await f.post(invalid)).status,400);assert.deepEqual(f.calls,[]);
 }
});
test('authorization, integrity, and failed replication never enter sharing transaction',async()=>{
 const f=fixture();assert.equal((await f.post(body,'anonymous.qa.test')).status,401);assert.deepEqual(f.calls,[]);
 for(const [options,status] of [[{mediaStatus:403},403],[{mediaStatus:404},503],[{mediaStatus:503},503],[{digest:'a'.repeat(64)},503]]){
  const x=fixture(options);assert.equal((await x.post()).status,status);assert.equal(x.calls.length,1);
 }
});
test('database refusal is fail-closed, including stale previous link',async()=>{
 for(const [code,status] of [['23514',409],['42501',403],['P0002',404],['22023',400],['XX000',503]]){
  const f=fixture({dbCode:code});const r=await f.post();assert.equal(r.status,status);assert.equal((await r.json()).ok,false);assert.equal(f.calls.length,2);
 }
});

test('100-link quota has a distinct actionable error without exposing raw database text',async()=>{
 const f=fixture({dbCode:'23514',dbMessage:'limit exceeded'});
 const r=await f.post();assert.equal(r.status,409);assert.deepEqual(await r.json(),{ok:false,error:'media_share_limit'});
});
