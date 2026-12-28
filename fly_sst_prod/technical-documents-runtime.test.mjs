import test from 'node:test';
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {createFlyTechnicalDocuments,technicalDocumentsConfiguration,technicalDocumentsRouteMethod,technicalDocumentsBodyLimit,
 technicalDocumentsMediaPath,TECHNICAL_DOCUMENTS_PREFIX} from './technical-documents-runtime.mjs';

const origin='https://auditar-sst-qa.fly.dev';
const c='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',owner='dddddddd-dddd-4ddd-8ddd-dddddddddddd';
const env={FLY_APP_NAME:'auditar-sst-qa',SST_ENVIRONMENT:'homologacao',SST_MEDIA_STAGE:'true',SST_TECH_DOCUMENTS_QA:'true'};
const png=Buffer.concat([Buffer.from([137,80,78,71,13,10,26,10]),Buffer.alloc(200,7)]);
const jpg=Buffer.concat([Buffer.from([255,216,255,224]),Buffer.alloc(300,9),Buffer.from([255,217])]);
const sha=b=>createHash('sha256').update(b).digest('hex');
const url=(tail,query='')=>origin+TECHNICAL_DOCUMENTS_PREFIX+c+'/'+tail+query;
const get=(tail,query='',{token='qa.qa.qa',headers={}}={})=>new Request(url(tail,query),{headers:{authorization:'Bearer '+token,...headers}});
const post=(tail,data,{token='qa.qa.qa',raw}={})=>new Request(url(tail),{method:'POST',headers:{authorization:'Bearer '+token,'content-type':'application/json'},body:raw??JSON.stringify(data)});

function setup({db={},objects=new Map(),putResult}={}){
 const calls=[],r2=[];
 const transaction=async(subject,fn)=>fn(async(sql,args)=>{
  assert.equal(subject,'qa-tech');
  assert.equal(sql,'SELECT auditar_sst.technical_document_v1($1,$2::uuid,$3::jsonb) AS result');
  assert.equal(args[1],c);
  const payload=JSON.parse(args[2]);calls.push({mode:args[0],payload});
  const answer=db[args[0]];
  if(answer instanceof Error)throw answer;
  return {rows:[{result:typeof answer==='function'?answer(payload):answer}]};
 });
 const binding={
  async put(key,body,options){
   r2.push({op:'put',key,body,options});
   if(putResult!==undefined)return putResult;
   if(objects.has(key))return null;
   objects.set(key,{body:Buffer.from(body),type:options.httpMetadata.contentType});return {key,size:body.length};
  },
  async get(key){
   r2.push({op:'get',key});
   const o=objects.get(key);
   return o?{key,size:o.body.length,httpMetadata:{contentType:o.type},arrayBuffer:async()=>Uint8Array.from(o.body).buffer}:null;
  }
 };
 const verify=async t=>{if(t!=='qa.qa.qa')throw Error('bad');return 'qa-tech';};
 return {h:createFlyTechnicalDocuments({verify,transaction,origin,binding}),calls,r2,objects};
}
const sqlError=code=>Object.assign(Error('sql'),{code});

test('technical documents are a QA-only switch that needs the private media stage',()=>{
 assert.equal(technicalDocumentsConfiguration({FLY_APP_NAME:'auditar-sst-qa',SST_ENVIRONMENT:'homologacao'},'auditar-sst-qa'),null);
 assert.deepEqual(technicalDocumentsConfiguration(env,'auditar-sst-qa'),{});
 for(const [e,app] of [[env,'auditar-sst-prod'],[{...env,FLY_APP_NAME:'auditar-sst-prod'},'auditar-sst-qa'],[{...env,SST_ENVIRONMENT:'producao'},'auditar-sst-qa'],
  [{...env,SST_TECH_DOCUMENTS_QA:'1'},'auditar-sst-qa'],[{...env,SST_MEDIA_STAGE:'false'},'auditar-sst-qa']])
  assert.throws(()=>technicalDocumentsConfiguration(e,app),/technical_documents_not_configured/);
 assert.throws(()=>createFlyTechnicalDocuments({verify:async()=>'x',transaction:async()=>{},origin}),TypeError);
});

test('closed route table, methods and body limits',()=>{
 const p=TECHNICAL_DOCUMENTS_PREFIX+c;
 assert.equal(technicalDocumentsRouteMethod(p+'/entries','GET'),'GET');
 assert.equal(technicalDocumentsRouteMethod(p+'/entries','POST'),'POST');
 assert.equal(technicalDocumentsRouteMethod(p+'/entries','PUT'),'GET');
 assert.equal(technicalDocumentsRouteMethod(p+'/media','POST'),'POST');
 assert.equal(technicalDocumentsRouteMethod(p+'/media','GET'),'POST');
 assert.equal(technicalDocumentsRouteMethod(p+'/media/'+sha(png),'GET'),'GET');
 assert.equal(technicalDocumentsRouteMethod(p+'/media/'+sha(png),'POST'),'GET');
 for(const bad of [p,p+'/',p+'/entries/1',p+'/media/'+sha(png).toUpperCase(),p+'/media/abc',TECHNICAL_DOCUMENTS_PREFIX+'not-a-company/entries','/api/v1/companies/'+c+'/entries'])
  assert.equal(technicalDocumentsRouteMethod(bad,'GET'),null,bad);
 assert.equal(technicalDocumentsBodyLimit(p+'/entries'),1048576);
 assert.equal(technicalDocumentsBodyLimit(p+'/media'),4325376);
 assert.equal(technicalDocumentsBodyLimit(p+'/media/'+sha(png)),0);
 assert.equal(technicalDocumentsMediaPath(p+'/media'),true);
 assert.equal(technicalDocumentsMediaPath(p+'/media/'+sha(png)),true);
 assert.equal(technicalDocumentsMediaPath(p+'/entries'),false);
});

test('pull reads only from the verified technician with a strict cursor',async()=>{
 const answer={ok:true,cursor:3,reset:false,hasMore:false,entries:[{key:'risk/apr/draft',revision:2,seq:3,value:'{"version":1}',editedAt:1766900000000}]};
 const a=setup({db:{pull:answer}});
 assert.equal(await a.h(new Request(origin+'/api/v1/cipa/member/dashboard')),null);
 const r=await a.h(get('entries','?since=0'));
 assert.equal(r.status,200);assert.equal(r.headers.get('cache-control'),'private, no-store');
 assert.deepEqual(await r.json(),answer);
 assert.deepEqual(a.calls,[{mode:'pull',payload:{since:0}}]);
 assert.equal((await a.h(get('entries','?since=12&limit=50'))).status,200);
 assert.deepEqual(a.calls[1],{mode:'pull',payload:{since:12,limit:50}});
 for(const q of ['','?since=-1','?since=1.5','?since=abc','?since=1&since=2','?since=1&x=2','?limit=5','?since=99999999999999999','?since=1&limit=0','?since=1&limit=201'])
  assert.equal((await a.h(get('entries',q))).status,400,q);
 assert.equal(a.calls.length,2);
});

test('requests without a valid session or from another origin never reach the database',async()=>{
 const a=setup({db:{pull:{ok:true,cursor:0,reset:false,hasMore:false,entries:[]}}});
 assert.equal((await a.h(get('entries','?since=0',{token:'bad.bad.bad'}))).status,401);
 assert.equal((await a.h(new Request(url('entries','?since=0')))).status,401);
 assert.equal((await a.h(get('entries','?since=0',{headers:{origin:'https://evil.example'}}))).status,403);
 assert.equal((await a.h(new Request('https://other.example'+TECHNICAL_DOCUMENTS_PREFIX+c+'/entries?since=0',{headers:{authorization:'Bearer qa.qa.qa'}}))).status,403);
 assert.equal((await a.h(get('unknown'))).status,404);
 assert.equal((await a.h(new Request(url('entries','?since=0'),{method:'PUT',headers:{authorization:'Bearer qa.qa.qa'},body:'{}'}))).status,405);
 assert.equal(a.calls.length,0);
});

test('push passes the entries unchanged and maps database refusals',async()=>{
 const entries=[{key:'risk/apr/draft',baseRevision:0,editedAt:1766900000000,value:'{"version":1,"kind":"apr"}'}];
 const a=setup({db:{push:{ok:true,accepted:[{key:'risk/apr/draft',revision:1,seq:1}],conflicts:[]}}});
 const r=await a.h(post('entries',{entries}));
 assert.equal(r.status,200);
 assert.deepEqual(await r.json(),{ok:true,accepted:[{key:'risk/apr/draft',revision:1,seq:1}],conflicts:[]});
 assert.deepEqual(a.calls,[{mode:'push',payload:{entries}}]);
 for(const raw of ['not json','[]','{"entries":[],"x":1}','{"entries":{}}','{"entries":[]}',JSON.stringify({entries:Array(21).fill(entries[0])})])
  assert.equal((await a.h(post('entries',null,{raw}))).status,400,raw);
 assert.equal(a.calls.length,1);
 for(const [code,status] of [['42501',403],['22023',400],['23514',409],['XX000',503]]){
  const b=setup({db:{push:sqlError(code)}});
  assert.equal((await b.h(post('entries',{entries}))).status,status,code);
 }
 const odd=setup({db:{push:{ok:true}}});
 assert.equal((await odd.h(post('entries',{entries}))).status,503);
});

test('media upload checks the bytes, writes R2 once and registers the exact key',async()=>{
 const key=`companies/${c}/technical-documents/${owner}/${sha(png)}.png`;
 const a=setup({db:{media_read:{ok:true,exists:false,prefix:`companies/${c}/technical-documents/${owner}/`},media_register:{ok:true,sha256:sha(png),created:true}}});
 const r=await a.h(post('media',{sha256:sha(png),mime:'image/png',base64:png.toString('base64')}));
 assert.equal(r.status,200);
 assert.deepEqual(await r.json(),{ok:true,sha256:sha(png),mime:'image/png',size:png.length,stored:true});
 assert.deepEqual(a.calls.map(x=>x.mode),['media_read','media_register']);
 assert.deepEqual(a.calls[1].payload,{sha256:sha(png),mime:'image/png',size:png.length,objectKey:key});
 assert.equal(a.r2.length,1);assert.equal(a.r2[0].key,key);assert.deepEqual(a.r2[0].body,png);
 assert.equal(a.r2[0].options.onlyIf.get('if-none-match'),'*');
 assert.deepEqual(a.r2[0].options.httpMetadata,{contentType:'image/png',cacheControl:'private, no-store'});
 // Already registered: nothing is written again.
 const b=setup({db:{media_read:{ok:true,exists:true,sha256:sha(jpg),mime:'image/jpeg',size:jpg.length,objectKey:'k'}}});
 const again=await b.h(post('media',{sha256:sha(jpg),mime:'image/jpeg',base64:jpg.toString('base64')}));
 assert.equal(again.status,200);assert.equal((await again.json()).stored,false);
 assert.equal(b.r2.length,0);assert.deepEqual(b.calls.map(x=>x.mode),['media_read']);
 // An object already present in R2 (earlier interrupted upload) is still registered.
 const c2=setup({putResult:null,db:{media_read:{ok:true,exists:false,prefix:`companies/${c}/technical-documents/${owner}/`},media_register:{ok:true,sha256:sha(jpg),created:true}}});
 assert.equal((await c2.h(post('media',{sha256:sha(jpg),mime:'image/jpeg',base64:jpg.toString('base64')}))).status,200);
 assert.equal(c2.calls[1].payload.objectKey,`companies/${c}/technical-documents/${owner}/${sha(jpg)}.jpg`);
});

test('media upload refuses wrong hashes, encodings, types and sizes before any write',async()=>{
 const a=setup({db:{media_read:{ok:true,exists:false,prefix:`companies/${c}/technical-documents/${owner}/`},media_register:{ok:true,created:true}}});
 const big=Buffer.concat([Buffer.from([255,216,255,224]),Buffer.alloc(3145729-4)]);
 for(const body of [
  {sha256:sha(jpg),mime:'image/png',base64:png.toString('base64')},
  {sha256:sha(png),mime:'image/jpeg',base64:png.toString('base64')},
  {sha256:sha(png),mime:'image/gif',base64:png.toString('base64')},
  {sha256:sha(png),mime:'image/png',base64:png.toString('base64')+'@@'},
  {sha256:sha(png),mime:'image/png',base64:png.toString('base64').replace(/=+$/,'')+'A'},
  {sha256:sha(Buffer.alloc(50,1)),mime:'image/png',base64:Buffer.alloc(50,1).toString('base64')},
  {sha256:sha(big),mime:'image/jpeg',base64:big.toString('base64')},
  {sha256:sha(png),mime:'image/png',base64:png.toString('base64'),extra:1},
 ])assert.ok([400,413].includes((await a.h(post('media',body))).status),JSON.stringify(body).slice(0,80));
 assert.equal(a.calls.length,0);assert.equal(a.r2.length,0);
 const fail=setup({db:{media_read:{ok:true,exists:false,prefix:`companies/${c}/technical-documents/${owner}/`},media_register:sqlError('23514')}});
 assert.equal((await fail.h(post('media',{sha256:sha(png),mime:'image/png',base64:png.toString('base64')}))).status,409);
 const badPrefix=setup({db:{media_read:{ok:true,exists:false,prefix:'companies/other/'}}});
 assert.equal((await badPrefix.h(post('media',{sha256:sha(png),mime:'image/png',base64:png.toString('base64')}))).status,503);
 assert.equal(badPrefix.r2.length,0);
});

test('media download returns only verified bytes of the technician',async()=>{
 const key=`companies/${c}/technical-documents/${owner}/${sha(jpg)}.jpg`;
 const objects=new Map([[key,{body:jpg,type:'image/jpeg'}]]);
 const a=setup({objects,db:{media_read:{ok:true,exists:true,sha256:sha(jpg),mime:'image/jpeg',size:jpg.length,objectKey:key}}});
 const r=await a.h(get('media/'+sha(jpg)));
 assert.equal(r.status,200);
 assert.deepEqual(await r.json(),{ok:true,sha256:sha(jpg),mime:'image/jpeg',size:jpg.length,base64:jpg.toString('base64')});
 assert.deepEqual(a.calls,[{mode:'media_read',payload:{sha256:sha(jpg)}}]);
 const missing=setup({db:{media_read:{ok:true,exists:false,prefix:'x'}}});
 assert.equal((await missing.h(get('media/'+sha(jpg)))).status,404);assert.equal(missing.r2.length,0);
 const gone=setup({db:{media_read:{ok:true,exists:true,sha256:sha(jpg),mime:'image/jpeg',size:jpg.length,objectKey:key}}});
 assert.equal((await gone.h(get('media/'+sha(jpg)))).status,503);
 const corrupt=new Map([[key,{body:Buffer.concat([jpg.subarray(0,10),Buffer.from([1]),jpg.subarray(11)]),type:'image/jpeg'}]]);
 const bad=setup({objects:corrupt,db:{media_read:{ok:true,exists:true,sha256:sha(jpg),mime:'image/jpeg',size:jpg.length,objectKey:key}}});
 assert.equal((await bad.h(get('media/'+sha(jpg)))).status,503);
 assert.equal((await a.h(get('media/'+sha(jpg),'?x=1'))).status,400);
});
