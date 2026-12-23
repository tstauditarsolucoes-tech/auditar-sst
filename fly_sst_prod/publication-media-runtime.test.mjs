import test from 'node:test';
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {createIdentityRoutes,stageRouteMethod} from './identity-runtime.mjs';
import {createClientPanelStage} from './client-panel-runtime.mjs';
import {EPOCH,ORIGIN} from './config.mjs';
const company='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa',other='bbbbbbbb-bbbb-4bbb-abbb-bbbbbbbbbbbb';
const inspection='cccccccc-cccc-4ccc-accc-cccccccccccc',pdf='dddddddd-dddd-4ddd-addd-dddddddddddd',photo='eeeeeeee-eeee-4eee-aeee-eeeeeeeeeeee';
const assets=new Map([[pdf,{kind:'pdf',mime:'application/pdf',bytes:Buffer.from('%PDF-1.4\nQA synthetic report')}],[photo,{kind:'photo',mime:'image/jpeg',bytes:Buffer.from([255,216,255,224,1,2,255,217])}]]);
const digest=bytes=>createHash('sha256').update(bytes).digest('hex');
const deny=code=>{throw Object.assign(Error('fixture'),{code});};
const req=(p,{method='GET',token='tech.qa.token',body}={})=>new Request(ORIGIN+p,{method,headers:{...(token?{authorization:'Bearer '+token}:{}),...(body?{'content-type':'application/json'}:{})},...(body?{body:JSON.stringify(body)}:{})});
const sharePath=c=>'/api/v1/companies/'+c+'/sync/publication-media?epoch='+EPOCH;
const portalPath=(id,kind,c=company)=>'/api/v1/companies/'+c+'/published-inspections/'+inspection+'/media'+(id?'/'+kind+'/'+id:'');
const input=(assetId,kind,action='share')=>({action,inspectionId:inspection,recordId:'final',kind,assetId});
function fixture({enabled=true}={}){
 const shared=new Set();let corrupt=false,unavailable=false,writes=0,reads=0,permission=true;
 const auth={login:async()=>null,verify:async t=>({'tech.qa.token':'tech','client.qa.token':'client','other.qa.token':'other'}[t]??null)};
 const transaction=async(subject,run)=>run(async(sql,args)=>{
  let result;
  if(sql.includes('panel_session_v1'))result={ok:true,role:subject==='tech'?'tecnico':'cliente'};
  else if(sql.includes('client_panel_visible_v1'))result=subject==='client'&&args[0]===company;
  else if(sql.includes('original_publication_media_v1')){
   const [c,i,r,k,a,action,h]=args;
   if(subject!=='tech'||c!==company)deny('42501');
   if(action==='list'){
    assert.equal(i,null);assert.equal(k,null);assert.equal(a,null);assert.equal(h,null);
    return {rows:[{result:{ok:true,companyId:c,recordId:r,inspectionId:r==='final'?inspection:null,items:r==='final'?[...shared].map(id=>({kind:assets.get(id).kind,assetId:id,mime:assets.get(id).mime,size:assets.get(id).bytes.length,sharedAt:'2026-12-23T12:00:00.000Z',privatePath:'must_not_leak'})):[]}}]};
   }
   if(i!==inspection||r!=='final')deny('P0002');
   if(!assets.has(a)||assets.get(a).kind!==k)deny('P0002');
   if(action==='share'&&h!==digest(assets.get(a).bytes))deny('23514');
   const changed=action==='share'?!shared.has(a):shared.has(a);
   if(action==='share')shared.add(a);else shared.delete(a);
   if(changed)writes++;
   result={ok:true,shared:action==='share',changed};
  }else if(sql.includes('portal_media_v1')){
   if(subject!=='client'||args[0]!==company||!permission)deny('42501');
   result={ok:true,items:[...shared].map(a=>({assetId:a,kind:assets.get(a).kind}))};
  }else throw Error('Unexpected query '+sql);
  return {rows:[{result}]};
 });
 const media=async request=>{
  const subject=await auth.verify(request.headers.get('authorization')?.slice(7));
  if(subject!=='tech')return new Response(null,{status:403});
  const [,c,k,r,a]=new URL(request.url).pathname.match(/companies\/([^/]+)\/media\/([^/]+)\/([^/]+)\/([^/]+)$/);
  if(c!==company)return new Response(null,{status:403});
  if(r!=='final'||!assets.has(a)||assets.get(a).kind!==k||unavailable)return new Response(null,{status:503});
  reads++;const x=assets.get(a);
  return new Response(x.bytes,{headers:{'Content-Type':x.mime,'Content-Length':String(x.bytes.length),'X-Content-SHA256':corrupt?'0'.repeat(64):digest(x.bytes)}});
 };
 const clientPanel=createClientPanelStage({verify:auth.verify,transaction,mediaOptions:{
  env:{SST_CLIENT_MEDIA_STAGE:'true'},binding:{},
  makeBridges:({transaction:scoped})=>({recoverPortal:async({subject,company:c,inspectionId,kind,assetId})=>scoped(subject,async q=>{
   await q('SELECT auditar_sst.portal_media_v1', [c,inspectionId]);
   if(!shared.has(assetId)||!assets.has(assetId)||assets.get(assetId).kind!==kind)deny('P0002');
   const x=assets.get(assetId);
   return {bytes:x.bytes,meta:{companyId:c,inspectionId,kind,assetId,mime:x.mime,size:x.bytes.length,sha256:digest(x.bytes)}};
  })})
 }});
 const handle=createIdentityRoutes({auth,transaction,limitLogin:async()=>true,syncEpoch:EPOCH,origin:ORIGIN,allowSync:true,media,clientPanel,allowClientMedia:true,allowPublication:true,allowPublicationMedia:enabled});
 return {handle,shared,writes:()=>writes,reads:()=>reads,setCorrupt:v=>corrupt=v,setUnavailable:v=>unavailable=v,setPermission:v=>permission=v};
}
test('publication media gate is independent and existing client reads remain read-only',async()=>{
 assert.equal(stageRouteMethod(sharePath(company).split('?')[0],true,true,'POST',true,true,false,false,true,false),null);
 assert.equal(stageRouteMethod(sharePath(company).split('?')[0],true,true,'POST',true,true,false,false,true,true),'POST');
 const f=fixture({enabled:false});
 assert.equal((await f.handle(req(sharePath(company),{method:'POST',body:input(pdf,'pdf')}))).status,503);
 assert.equal(f.writes(),0);
 assert.equal((await f.handle(req(portalPath(null),{token:'client.qa.token'}))).status,200);
});
test('both PDF and photo: explicit sharing, repair-safe replay, exact bytes, revoked permission, revocation',async()=>{
 const f=fixture();
 for(const [id,x] of assets){
  assert.equal((await f.handle(req(portalPath(id,x.kind),{token:'client.qa.token'}))).status,404);
  const send=()=>f.handle(req(sharePath(company),{method:'POST',body:input(id,x.kind)}));
  assert.deepEqual(await (await send()).json(),{ok:true,shared:true,changed:true});
  assert.deepEqual(await (await send()).json(),{ok:true,shared:true,changed:false});
  const reply=await f.handle(req(portalPath(id,x.kind),{token:'client.qa.token'}));
  assert.equal(reply.status,200);assert.equal(reply.headers.get('cache-control'),'private, no-store');
  assert.equal(reply.headers.get('content-type'),x.mime);
  assert.equal(reply.headers.get('x-content-sha256'),digest(x.bytes));
  assert.deepEqual(Buffer.from(await reply.arrayBuffer()),x.bytes);
 }
 assert.equal(f.writes(),2);
 f.setPermission(false);
 assert.equal((await f.handle(req(portalPath(pdf,'pdf'),{token:'client.qa.token'}))).status,403);
 f.setPermission(true);f.setUnavailable(true);
 for(const [id,x] of assets){
  assert.equal((await f.handle(req(sharePath(company),{method:'POST',body:input(id,x.kind,'unshare')}))).status,200);
  assert.equal((await f.handle(req(portalPath(id,x.kind),{token:'client.qa.token'}))).status,404);
 }
 assert.equal(f.writes(),4);
});
test('rejects anonymous, clients, wrong company, unrelated inspection, incompatible media, stale epoch and failed replication',async()=>{
 const f=fixture(),post=(body,token='tech.qa.token',p=sharePath(company))=>f.handle(req(p,{method:'POST',token,body}));
 assert.equal((await post(input(pdf,'pdf'),null)).status,401);
 assert.equal((await post(input(pdf,'pdf'),'client.qa.token')).status,403);
 assert.equal((await post(input(pdf,'pdf'),'tech.qa.token',sharePath(other))).status,403);
 assert.equal((await post({...input(pdf,'pdf'),inspectionId:other})).status,404);
 assert.equal((await post(input(photo,'signature'))).status,400);
 assert.equal((await post({...input(pdf,'pdf'),extra:true})).status,400);
 assert.equal((await post(input(pdf,'pdf'),'tech.qa.token',sharePath(company)+'&epoch='+EPOCH)).status,400);
 assert.equal((await post(input(pdf,'pdf'),'tech.qa.token',sharePath(company).replace(EPOCH,'obsolete'))).status,409);
 f.setCorrupt(true);
 assert.equal((await post(input(pdf,'pdf'))).status,503);
 f.setCorrupt(false);f.setUnavailable(true);
 assert.equal((await post(input(pdf,'pdf'))).status,503);
 assert.equal(f.writes(),0);
 assert.equal((await f.handle(req(portalPath(pdf,'pdf'),{token:'other.qa.token'}))).status,403);
});

test('staff lists only shared assets by original record without a local receipt, no private paths, no writes',async()=>{
 const f=fixture(),list=(recordId='final',token='tech.qa.token',c=company)=>f.handle(req(sharePath(c),{method:'POST',token,body:{action:'list',recordId}}));
 assert.deepEqual(await (await list()).json(),{ok:true,companyId:company,recordId:'final',inspectionId:inspection,items:[]});
 assert.equal((await list('final','client.qa.token')).status,403);
 assert.equal((await list('final','other.qa.token')).status,403);
 assert.equal((await list('final','tech.qa.token',other)).status,403);
 assert.equal((await list('final',null)).status,401);
 assert.equal((await f.handle(req(sharePath(company),{method:'POST',body:{action:'list',recordId:'final',inspectionId:inspection}}))).status,400);
 assert.equal(f.reads(),0);assert.equal(f.writes(),0);
 for(const [id,x] of assets)assert.equal((await f.handle(req(sharePath(company),{method:'POST',body:input(id,x.kind)}))).status,200);
 const r=await (await list()).json();
 assert.equal(r.inspectionId,inspection);assert.equal(r.items.length,2);
 assert.deepEqual(r.items.map(x=>x.assetId),[pdf,photo]);assert.ok(r.items.every(x=>!('privatePath' in x)));
 const missing=await (await list('different-record')).json();
 assert.equal(missing.inspectionId,null);assert.deepEqual(missing.items,[]);
 f.setUnavailable(true);
 assert.equal((await f.handle(req(sharePath(company),{method:'POST',body:input(pdf,'pdf','unshare')}))).status,200);
 assert.deepEqual((await (await list()).json()).items.map(x=>x.assetId),[photo]);
 assert.equal(f.reads(),2);assert.equal(f.writes(),3);
});
