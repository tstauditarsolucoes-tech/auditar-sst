import test from 'node:test';
import assert from 'node:assert/strict';
import http from 'node:http';
import {createHash} from 'node:crypto';
import {createPrivateMediaRoute} from '../central_neon/private-media-route.mjs';
import {makeProductionServer} from './server.mjs';
import {createIdentityRoutes} from './identity-runtime.mjs';
import {createStageHttpHandler} from './stage-http.mjs';
import {ORIGIN,EPOCH} from './config.mjs';
const company='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaa1',other='bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbb2';
const token='fixture.token.signature',subject='fixture-tech';
const profile={ok:true,account:subject,name:'Fixture',role:'tecnico',companies:[{id:company,role:'technician',legacyId:'company-fixture'}]};
const goodHeaders={host:new URL(ORIGIN).host,'fly-client-ip':'192.0.2.10'};
async function within(probe,handle,run,{allowMedia=false,storageProbe=null,allowClientPanel=false,allowClientMedia=false,allowAdmin=false,allowPublication=false,allowCipaStaff=false,allowTechnicalDocuments=false,allowCipaMember=false,allowTechnicianLegacy=false,allowOriginalAi=false}={}){
 const ips=new WeakMap();
 const server=makeProductionServer({probe,stage:createStageHttpHandler(req=>handle(req,ips),ips,{allowMedia,allowClientPanel,allowClientMedia,allowAdmin,allowPublication,allowCipaStaff,allowTechnicalDocuments,allowCipaMember,allowTechnicianLegacy,allowOriginalAi}),allowMedia,storageProbe,allowClientPanel,allowClientMedia,allowAdmin,allowPublication,allowTechnicalDocuments});
 await new Promise(r=>server.listen(0,'127.0.0.1',r));
 const request=(path,{method='GET',headers={},body}={})=>new Promise((resolve,reject)=>{
  const req=http.request({host:'127.0.0.1',port:server.address().port,path,method,headers:{...goodHeaders,...headers,...(body?{'content-length':Buffer.byteLength(body)}:{})}},res=>{
   const chunks=[];res.on('data',c=>chunks.push(c));res.on('end',()=>{const bytes=Buffer.concat(chunks);resolve({status:res.statusCode,data:res.headers['content-type']?.startsWith('application/json')?JSON.parse(bytes.toString()):null,bytes,headers:res.headers});});});req.on('error',reject);req.end(body);
 });
 try{await run(request);}finally{await new Promise(r=>server.close(r));}
}
test('public stage is fail-closed, no cross-origin or spoofed forwarding headers, exact raw body',async()=>{
 let calls=0;
 await within(async()=> 'ready',async(req,ips)=>{
  calls++;assert.equal(req.url,ORIGIN+'/api/v1/auth/device-login');assert.equal(ips.get(req),'192.0.2.10');
  assert.equal(req.headers.get('x-forwarded-for'),null);assert.equal(req.headers.get('fly-client-ip'),null);
  assert.equal(await req.text(),'{"password": "synthetic", "email":"test@example.invalid"}');
  return Response.json({ok:true});
 },async request=>{
  const h=await request('/api/health');assert.equal(h.data.apiEnabled,true);assert.equal(h.data.operational,false);assert.equal(h.data.stage,'identity_sync');
  assert.equal((await request('/api/v1/auth/device-login')).status,405);
  assert.equal((await request('/api/v1/device/session',{headers:{host:'wrong.example'}})).status,403);
  assert.equal((await request('/api/v1/device/session',{headers:{'fly-client-ip':'bad'}})).status,403);
  assert.equal((await request('/api/v1/device/session',{headers:{origin:'https://wrong.example'}})).status,403);
  assert.equal((await request('/api/v1/device%2fsession')).status,404);
  assert.equal((await request('/api/v1/device/admin/company-directory')).status,503);
  assert.equal((await request('/api/v1/auth/device-login',{method:'POST',headers:{'content-type':'application/json'},body:'x'.repeat(8193)})).status,413);
  const ok=await request('/api/v1/auth/device-login',{method:'POST',headers:{'content-type':'application/json','x-forwarded-for':'203.0.113.1'},body:'{"password": "synthetic", "email":"test@example.invalid"}'});
  assert.equal(ok.status,200);assert.equal(ok.headers['cache-control'],'private, no-store');assert.equal(calls,1);
 });
});
test('database failure blocks stage before processing',async()=>{
 await within(async()=> 'blocked',async()=>{throw Error('must not run')},async request=>{
  assert.equal((await request('/api/v1/device/session')).status,503);
  assert.equal((await request('/api/health')).status,503);
 });
});
test('stage mounts original scoped sync API but cannot enable registration, media or publication',async()=>{
 let calls=[];
 const handle=createIdentityRoutes({origin:ORIGIN,syncEpoch:EPOCH,allowSync:true,auth:{login:async()=>null,verify:async t=>{if(t!==token)throw Error();return subject;}},
  limitLogin:async()=>true,transaction:async(s,fn)=>fn(async(sql,args)=>{calls.push({sql,args});return{rows:[{result:sql.includes('device_session')?profile:sql.includes('device_sync_pull')?{ok:true,changes:[],version:0,nextSinceVersion:0,hasMore:false}:sql.includes('device_sync_push')?{ok:true,accepted:1}:null}]};})});
 await within(async()=> 'ready',handle,async request=>{
  const headers={authorization:'Bearer '+token};
  const route='/api/v1/companies/'+company+'/sync/';
  assert.equal((await request(route+'pull?epoch='+EPOCH+'&sinceVersion=0')).status,401);
  assert.equal((await request(route+'pull?epoch='+EPOCH+'&sinceVersion=0',{headers})).status,200);
  assert.equal((await request('/api/v1/companies/'+other+'/sync/pull?epoch='+EPOCH+'&sinceVersion=0',{headers})).status,403);
  assert.equal((await request(route+'pull?epoch=sst-old-epoch-12345&sinceVersion=0',{headers})).status,409);
  assert.equal((await request(route+'pull?epoch='+EPOCH+'&epoch='+EPOCH+'&sinceVersion=0',{headers})).status,400);
  assert.equal((await request(route+'publish-inspection',{method:'POST',headers,body:'{}'})).status,503);
  const body=JSON.stringify({operation_id:other,deviceId:'synthetic',platform:'web',changes:[{table:'inspections',id:'fixture',companyId:company,deleted:false,localVersion:1,baseServerVersion:0,payload:{title:'fixture'}}]});
  assert.equal((await request(route+'push?epoch='+EPOCH,{method:'POST',headers:{...headers,'content-type':'application/json'},body})).status,200);
  assert.equal(calls.filter(c=>c.sql.includes('device_sync_push')).length,1);
  assert.equal((await request('/api/v1/device/companies',{method:'POST',headers,body:'{}'})).status,503);
 });
});

test('media gate preserves original binary protocol and JWT, epoch, MIME and isolation checks',async()=>{
 const path='/api/v1/companies/'+company+'/media/pdf/fixture/'+other, url=path+'?epoch='+EPOCH;
 const bytes=Buffer.from('%PDF-1.4 synthetic adapter test'),digest=createHash('sha256').update(bytes).digest('hex');
 const auth={login:async()=>null,verify:async t=>t===token?subject:null};
 let written=0,read=0;
 const media=createPrivateMediaRoute({verify:auth.verify,syncEpoch:EPOCH,serviceFor:({scope})=>({
  upload:async input=>{if(scope.companyId!==company)return{status:403,data:{ok:false,error:'forbidden'}};written++;assert.deepEqual(input.bytes,bytes);assert.equal(input.checksum,digest);return {status:201,data:{ok:true}};},
  download:async()=>{if(scope.companyId!==company)return{status:403,data:{ok:false,error:'forbidden'}};read++;return{status:200,bytes,headers:{'Content-Type':'application/pdf','Content-Length':String(bytes.length),'X-Content-SHA256':digest,'Content-Disposition':'attachment; filename="auditar-media.pdf"'}};}
 })});
 const handle=createIdentityRoutes({auth,transaction:async()=>{throw Error('unused');},limitLogin:async()=>true,syncEpoch:EPOCH,origin:ORIGIN,allowSync:true,media});
 const headers={authorization:'Bearer '+token,'content-type':'application/pdf','x-content-sha256':digest};
 await within(async()=> 'ready',handle,async request=>{
  const health=await request('/api/health');assert.equal(health.data.stage,'identity_sync_media');assert.equal(health.data.operational,false);
  assert.equal((await request(url)).status,401);
  assert.equal((await request(url,{method:'POST'})).status,405);
  assert.equal((await request(url+'&epoch='+EPOCH,{headers})).status,400);
  assert.equal((await request(url+'&token=bad',{headers})).status,400);
  assert.equal((await request(path+'?epoch=old-epoch',{headers})).status,409);
  assert.equal((await request(url,{method:'PUT',headers:{...headers,'content-encoding':'gzip'},body:bytes})).status,415);
  assert.equal((await request(url,{method:'PUT',headers:{...headers,'x-content-sha256':'bad'},body:bytes})).status,400);
  assert.equal((await request(url,{method:'PUT',headers,body:Buffer.alloc(3145729)})).status,413);
  assert.equal((await request(url.replace(company,other),{headers})).status,403);
  assert.equal((await request(url,{method:'PUT',headers,body:bytes})).status,201);
  const got=await request(url,{headers});assert.equal(got.status,200);assert.deepEqual(got.bytes,bytes);
  assert.equal(got.headers['x-content-sha256'],digest);assert.equal(got.headers['cache-control'],'private, no-store');
  assert.equal(got.headers['content-type'],'application/pdf');assert.equal(got.headers['content-length'],String(bytes.length));assert.equal(written,1);assert.equal(read,1);
 },{allowMedia:true,storageProbe:async()=> 'ready'});
 await within(async()=> 'ready',handle,async request=>{assert.equal((await request(url,{headers})).status,503);},{allowMedia:true,storageProbe:async()=> 'blocked'});
 await within(async()=> 'ready',handle,async request=>{assert.equal((await request(url,{headers})).status,503);});
 assert.equal(written,1);assert.equal(read,1);
});


test('public HTTP adapter admits only staged client paths; original sync and media gates preserved',async()=>{
 let calls=0;
 await within(async()=> 'ready',async req=>{calls++;assert.ok(req.url.startsWith(ORIGIN+'/api/v1/'));return Response.json({ok:true});},async request=>{
  const base='/api/v1/companies/'+company;
  const h=await request('/api/health');assert.equal(h.data.stage,'identity_sync_client_panel');assert.equal(h.data.operational,false);
  assert.equal((await request('/api/v1/panels/client/companies')).status,200);
  assert.equal((await request(base+'/treatments/GERAL/events',{method:'POST',headers:{'content-type':'application/json'},body:'{}'})).status,200);
  assert.equal((await request(base+'/notifications/preferences',{method:'POST',headers:{'content-type':'application/json'},body:'x'.repeat(4097)})).status,413);
  assert.equal((await request(base+'/findings/'+other+'/correction-evidence',{method:'POST',headers:{'content-type':'application/json'},body:'{}'})).status,405);
  assert.equal((await request('/api/v1/panels/admin/overview')).status,503);
  assert.equal((await request(base+'/media/pdf/fixture/'+other)).status,503);
  assert.equal(calls,2);
 },{allowClientPanel:true});
});


test('HTTP adapter forwards private client download bytes, refuses tampered hashes and respects the separate gate',async()=>{
 const bytes=Buffer.from('%PDF-1.4 synthetic only'),digest=createHash('sha256').update(bytes).digest('hex');
 const path='/api/v1/companies/'+company+'/published-inspections/'+other+'/media/pdf/'+company;
 const response=req=>new Response(bytes,{headers:{'content-type':'application/pdf','content-length':String(bytes.length),'x-content-sha256':req.headers.get('authorization')==='Bearer bad.hash.token'?'0'.repeat(64):digest,'content-disposition':'attachment; filename="auditar-evidencia.pdf"'}});
 await within(async()=> 'ready',response,async request=>{
  const got=await request(path);assert.equal(got.status,200);assert.deepEqual(got.bytes,bytes);assert.equal(got.headers['x-content-sha256'],digest);
  assert.equal((await request(path,{headers:{authorization:'Bearer bad.hash.token'}})).status,503);
  assert.equal((await request(path,{method:'PUT'})).status,405);
 },{allowClientPanel:true,allowClientMedia:true,storageProbe:async()=> 'ready'});
 await within(async()=> 'ready',response,async request=>assert.equal((await request(path)).status,503),{allowClientPanel:true});
});
test('ADM JSON PUT is admitted only for exact company edit path, without relaxing private-media rules',async()=>{
 const route='/api/v1/device/companies/'+company,body=JSON.stringify({name:'QA',cnpj:null,city:null,uf:null});
 let hit=0;
 await within(async()=> 'ready',async req=>{hit++;assert.equal(req.method,'PUT');assert.equal(req.headers.get('content-type'),'application/json');assert.equal(await req.text(),body);return Response.json({ok:true});},async request=>{
  assert.equal((await request(route,{method:'PUT',headers:{'content-type':'application/json'},body})).status,200);
  assert.equal((await request(route,{method:'PUT',headers:{'content-type':'application/octet-stream'},body})).status,415);
  assert.equal((await request('/api/v1/device/admin/company-directory/'+company+'/status',{method:'PUT',headers:{'content-type':'application/json'},body})).status,503);
  assert.equal((await request('/api/v1/companies/'+company+'/media/pdf/fixture/'+other,{method:'PUT',headers:{'content-type':'application/json'},body})).status,400);
  assert.equal(hit,1);
 },{allowAdmin:true,allowMedia:true,storageProbe:async()=> 'ready'});
});
test('new original access edits admit JSON PUT only for explicit paths; gated and bounded',async()=>{
 const path='/api/v1/panels/admin/client-users/'+company+'/permissions',tech='/api/v1/device/admin/technicians/'+company,archive='/api/v1/panels/admin/companies/'+company+'/archive',body='{"fixture":true}';
 let hit=0;
 await within(async()=> 'ready',async req=>{hit++;assert.equal(req.method,'PUT');return Response.json({ok:true});},async request=>{
  for(const p of [path,tech,archive]){
   assert.equal((await request(p,{method:'PUT',headers:{'content-type':'application/json'},body})).status,200);
   assert.equal((await request(p,{method:'PUT',headers:{'content-type':'application/octet-stream'},body})).status,415);
  }
  assert.equal((await request(path,{method:'PUT',headers:{'content-type':'application/json'},body:'x'.repeat(4097)})).status,413);
  assert.equal((await request(path,{method:'POST',headers:{'content-type':'application/json'},body})).status,405);
  assert.equal((await request(archive,{method:'PUT',headers:{'content-type':'application/json'},body:'x'.repeat(4097)})).status,413);
  assert.equal(hit,3);
 },{allowAdmin:true});
 await within(async()=> 'ready',async()=>{throw Error('disabled');},async request=>assert.equal((await request(path,{method:'PUT',headers:{'content-type':'application/json'},body})).status,503));
});

test('ADM evidence routes forward only explicit JSON review and verified private photo bytes',async()=>{
 const base='/api/v1/panels/admin/companies/'+company+'/findings/'+other+'/correction-evidence/'+other,review=base+'/review',photo=base+'/after';
 const body=JSON.stringify({operationId:other,decision:'approved',reason:'',confirmed:true}),bytes=Buffer.from([255,216,255,...Array(20).fill(42),255,217]),digest=createHash('sha256').update(bytes).digest('hex');
 let hit=0;
 const handle=async req=>{hit++;if(req.method==='POST'){assert.equal(await req.text(),body);return Response.json({ok:true});}
  return new Response(bytes,{headers:{'content-type':'application/octet-stream','content-length':String(bytes.length),'x-content-sha256':digest,'content-disposition':'attachment; filename="evidencia-adequacao.jpg"'}});
 };
 await within(async()=> 'ready',handle,async request=>{
  assert.equal((await request(review,{method:'POST',headers:{'content-type':'application/json'},body})).status,200);
  assert.equal((await request(review,{method:'POST',headers:{'content-type':'application/json'},body:'x'.repeat(24577)})).status,413);
  assert.equal((await request(review)).status,405);
  assert.equal((await request(photo,{method:'POST',headers:{'content-type':'application/json'},body})).status,405);
  assert.deepEqual((await request(photo)).bytes,bytes);assert.equal(hit,2);
 },{allowAdmin:true,allowClientMedia:true,storageProbe:async()=> 'ready'});
 await within(async()=> 'ready',handle,async request=>assert.equal((await request(photo)).status,503),{allowAdmin:true,allowClientMedia:true,storageProbe:async()=> 'blocked'});
 await within(async()=> 'ready',handle,async request=>assert.equal((await request(review,{method:'POST',headers:{'content-type':'application/json'},body})).status,503));
});

test('original publication is gated independently, tenant-scoped and idempotent; no implicit publication on push',async()=>{
 const route='/api/v1/companies/'+company+'/sync/publish-inspection',url=route+'?epoch='+EPOCH;
 const auth={login:async()=>null,verify:async t=>t===token?subject:t==='fixture.client.token'?'fixture-client':null};
 const operations=new Map();let published=0;
 const handle=createIdentityRoutes({origin:ORIGIN,syncEpoch:EPOCH,allowSync:true,allowPublication:true,auth,limitLogin:async()=>true,
  transaction:async(s,fn)=>fn(async(sql,args)=>{
   if(sql.includes('device_session'))return {rows:[{result:s===subject?profile:{...profile,account:'fixture-client',role:'cliente',companies:[{id:company,role:'client'}]}}]};
   if(!sql.includes('publish_synced_inspection'))throw Error('unexpected query');
   assert.equal(s,subject);assert.equal(args[0],company);
   if(args[2]!==12)throw Object.assign(Error('version conflict'),{code:'23514'});
   const previous=operations.get(args[5]);
   if(previous&&previous.hash!==args[6])throw Object.assign(Error('operation conflict'),{code:'23505'});
   if(!previous){published++;operations.set(args[5],{hash:args[6],result:{ok:true,status:'published',inspectionId:other,findings:1}});}
   return {rows:[{result:operations.get(args[5]).result}]};
  })});
 const body={recordId:'inspection-fixture',serverVersion:12,inspection:{title:'Vistoria de teste',site:'QA',inspectedAt:'2026-12-22T20:00:00Z'},findings:[{recordId:'finding-fixture',serverVersion:3,title:'Achado',description:'Descrição',priority:'high'}],operation_id:other};
 const headers={authorization:'Bearer '+token,'content-type':'application/json'};
 const post=(request,path,b=body,h=headers)=>request(path,{method:'POST',headers:h,body:JSON.stringify(b)});
 await within(async()=> 'ready',handle,async request=>{
  assert.equal((await request('/api/health')).data.stage,'identity_sync_client_panel_publication');
  assert.equal((await request(url)).status,405);
  assert.equal((await post(request,url,body,{'content-type':'application/json'})).status,401);
  assert.equal((await post(request,url,body,{...headers,authorization:'Bearer fixture.client.token'})).status,403);
  assert.equal((await post(request,url.replace(company,other))).status,403);
  assert.equal((await post(request,route+'?epoch=sst-old-epoch-12345')).status,409);
  assert.equal((await post(request,url+'&epoch='+EPOCH)).status,400);
  assert.equal((await post(request,url,{...body,serverVersion:11})).status,409);
  assert.equal((await post(request,url,{...body,findings:[...body.findings,...body.findings]})).status,400);
  assert.equal((await request(url,{method:'POST',headers,body:'x'.repeat(490001)})).status,413);
  assert.equal(published,0);
  const first=await post(request,url);assert.equal(first.status,200);assert.equal(first.data.status,'published');
  const retry=await post(request,url);assert.deepEqual(retry.data,first.data);assert.equal(published,1);
  assert.equal((await post(request,url,{...body,inspection:{...body.inspection,title:'Alterado'}})).status,409);
  assert.equal(published,1);
 },{allowClientPanel:true,allowPublication:true});
 await within(async()=> 'ready',handle,async request=>assert.equal((await post(request,url)).status,503),{allowClientPanel:true});
});

test('original publication preview is read-only, version-scoped, staff-only and private until explicitly published',async()=>{
 const path='/api/v1/companies/'+company+'/sync/publication-preview',url=path+'?epoch='+EPOCH;
 const headers={authorization:'Bearer '+token,'content-type':'application/json'};
 const input={recordId:'inspection-qa',serverVersion:12};
 const projection={ok:true,companyId:company,published:false,request:{...input,inspection:{title:'Checklist QA',site:'Setor',inspectedAt:'2026-12-23T12:00:00.000Z'},
  findings:[{recordId:'nc-qa',serverVersion:13,title:'Proteção',description:'Adequar',recommendation:'Instalar proteção',priority:'critical',dueAt:'2026-12-26T03:00:00.000Z'}]},findingStatuses:{'nc-qa':'open'}};
 let calls=0,mode='good';
 const auth={login:async()=>null,verify:async t=>t===token?subject:t==='fixture.client.token'?'fixture-client':null};
 const handle=createIdentityRoutes({origin:ORIGIN,syncEpoch:EPOCH,allowSync:true,allowPublication:true,auth,limitLogin:async()=>true,
  transaction:async(s,fn)=>fn(async(sql,args)=>{
   if(sql.includes('device_session'))return {rows:[{result:s===subject?profile:{...profile,account:'fixture-client',role:'cliente',companies:[{id:company,role:'client'}]}}]};
   if(!sql.includes('original_publication_projection_v1'))throw Error('unexpected write or query');
   calls++;assert.equal(s,subject);assert.deepEqual(args,[company,input.recordId,input.serverVersion]);
   if(mode==='conflict')throw Object.assign(Error('source changed'),{code:'23514'});
   const result=structuredClone(projection);
   if(mode==='raw')result.request.findings[0].privateSignature='not public';
   if(mode==='wrongcompany')result.companyId=other;
   if(mode==='published')result.published=true;
   if(mode==='wrongstatus')result.findingStatuses['nc-qa']='invented';
   return {rows:[{result}]};
  })});
 const post=(request,p=url,b=input,h=headers)=>request(p,{method:'POST',headers:h,body:JSON.stringify(b)});
 await within(async()=> 'ready',handle,async request=>{
  assert.equal((await request(url)).status,405);
  assert.equal((await post(request,url,input,{'content-type':'application/json'})).status,401);
  assert.equal((await post(request,url,input,{...headers,authorization:'Bearer fixture.client.token'})).status,403);
  assert.equal((await post(request,url.replace(company,other))).status,403);
  assert.equal((await post(request,path+'?epoch=old-epoch-123456789')).status,409);
  assert.equal((await post(request,url+'&epoch='+EPOCH)).status,400);
  assert.equal((await post(request,url,{...input,serverVersion:0})).status,400);
  assert.equal((await post(request,url,{...input,confirmed:true})).status,400);
  assert.equal((await request(url,{method:'POST',headers,body:'x'.repeat(4097)})).status,413);
  assert.equal(calls,0);
  const r=await post(request);assert.equal(r.status,200);assert.deepEqual(r.data,projection);assert.equal(r.headers['cache-control'],'private, no-store');
  for(const m of ['raw','wrongcompany','published','wrongstatus']){mode=m;const bad=await post(request);assert.equal(bad.status,503);assert.equal(bad.data.error,'central_unavailable');}
  mode='conflict';assert.equal((await post(request)).status,409);
  assert.equal(calls,6);
 },{allowClientPanel:true,allowPublication:true});
 await within(async()=> 'ready',handle,async request=>assert.equal((await post(request)).status,503),{allowClientPanel:true});
});

test('CIPA staff routes pass the public stage only when enabled, with JSON writes and their own size limit',async()=>{
 const base='/api/v1/cipa/staff/companies/'+company+'/';
 const mandate='cccccccc-cccc-4ccc-8ccc-cccccccccccc',member='dddddddd-dddd-4ddd-8ddd-dddddddddddd';
 const seen=[];
 const handle=async req=>{seen.push(req.method+' '+new URL(req.url).pathname+' '+(req.method==='GET'?'':await req.text()));return Response.json({ok:true});};
 await within(async()=>'ready',handle,async request=>{
  assert.equal((await request(base+'mandates',{headers:{authorization:'Bearer '+token}})).status,503);
 });
 assert.equal(seen.length,0);
 await within(async()=>'ready',handle,async request=>{
  const headers={authorization:'Bearer '+token};
  assert.equal((await request(base+'mandates',{headers})).status,200);
  const body=JSON.stringify({baseVersion:0,workerId:'w-1',representation:'Empregados',confirmed:true});
  assert.equal((await request(base+'mandates/'+mandate+'/member-profiles/'+member,{method:'PUT',headers:{...headers,'content-type':'application/json'},body})).status,200);
  assert.equal((await request(base+'mandates/'+mandate+'/member-profiles/'+member,{method:'PUT',headers:{...headers,'content-type':'text/plain'},body})).status,415);
  assert.equal((await request(base+'mandates/'+mandate+'/member-profiles/'+member,{method:'PUT',headers:{...headers,'content-type':'application/json'},body:'x'.repeat(32001)})).status,413);
  assert.equal((await request(base+'mandates',{method:'POST',headers:{...headers,'content-type':'application/json'},body:'{}'})).status,405);
  assert.equal((await request(base+'unknown',{headers})).status,503);
  // Other closed routes stay closed.
  assert.equal((await request('/api/v1/companies/'+company+'/operational-drafts/apr/abcde',{headers})).status,503);
 },{allowCipaStaff:true});
 assert.deepEqual(seen,['GET '+base+'mandates ','PUT '+base+'mandates/'+mandate+'/member-profiles/'+member+' {"baseVersion":0,"workerId":"w-1","representation":"Empregados","confirmed":true}']);
});

test('the app AI route passes the public stage only when enabled, POST JSON up to 18 MB',async()=>{
 const path='/api/v1/companies/'+company+'/ai/assistant',seen=[];
 const handle=async req=>{seen.push(req.method+' '+new URL(req.url).pathname+' '+(await req.text()).length);return Response.json({ok:true});};
 const json={authorization:'Bearer '+token,'content-type':'application/json'};
 await within(async()=>'ready',handle,async request=>{
  assert.equal((await request(path,{method:'POST',headers:json,body:'{"mode":"report_conclusion"}'})).status,503);
 });
 assert.equal(seen.length,0);
 const big=JSON.stringify({mode:'checklist_photo',images:['x'.repeat(5000000)]});
 await within(async()=>'ready',handle,async request=>{
  assert.equal((await request(path,{method:'POST',headers:json,body:'{"mode":"report_conclusion"}'})).status,200);
  assert.equal((await request(path,{method:'POST',headers:json,body:big})).status,200);
  assert.equal((await request(path,{headers:{authorization:'Bearer '+token}})).status,405);
  assert.equal((await request(path,{method:'POST',headers:{...json,'content-type':'text/plain'},body:'{}'})).status,415);
  assert.equal((await request(path,{method:'POST',headers:{...json,'content-length':'18050001'}})).status,413);
 },{allowOriginalAi:true});
 assert.deepEqual(seen,['POST '+path+' 28','POST '+path+' '+big.length]);
});

test('technician legacy actions pass the public stage only when enabled, POST JSON within the action limit',async()=>{
 const path='/api/v1/technician/legacy/agenda_tecnicos_v1',seen=[];
 const handle=async req=>{seen.push(req.method+' '+new URL(req.url).pathname+' '+await req.text());return Response.json({ok:true});};
 const json={authorization:'Bearer '+token,'content-type':'application/json'};
 await within(async()=>'ready',handle,async request=>{
  assert.equal((await request(path,{method:'POST',headers:json,body:'{"operation":"list"}'})).status,503);
 });
 assert.equal(seen.length,0);
 await within(async()=>'ready',handle,async request=>{
  assert.equal((await request(path,{method:'POST',headers:json,body:'{"operation":"list"}'})).status,200);
  assert.equal((await request(path,{headers:{authorization:'Bearer '+token}})).status,405);
  assert.equal((await request(path,{method:'POST',headers:{...json,'content-type':'text/plain'},body:'{}'})).status,415);
  assert.equal((await request(path,{method:'POST',headers:json,body:'x'.repeat(16385)})).status,413);
  assert.equal((await request('/api/v1/technician/legacy/auth_users_list',{method:'POST',headers:json,body:'{}'})).status,503);
 },{allowTechnicianLegacy:true});
 assert.deepEqual(seen,['POST '+path+' {"operation":"list"}']);
});

test('technical documents pass the public stage only when enabled, JSON only, with their own limits and storage gate',async()=>{
 const base='/api/v1/technical-documents/companies/'+company+'/';
 const sha='a'.repeat(64),seen=[];
 const handle=async req=>{seen.push(req.method+' '+new URL(req.url).pathname+new URL(req.url).search);return Response.json({ok:true});};
 await within(async()=>'ready',handle,async request=>{
  assert.equal((await request(base+'entries?since=0',{headers:{authorization:'Bearer '+token}})).status,503);
 });
 assert.equal(seen.length,0);
 await within(async()=>'ready',handle,async request=>{
  const headers={authorization:'Bearer '+token};
  assert.equal((await request(base+'entries?since=0',{headers})).status,200);
  assert.equal((await request(base+'entries',{method:'POST',headers:{...headers,'content-type':'application/json'},body:'{"entries":[]}'})).status,200);
  assert.equal((await request(base+'entries',{method:'POST',headers:{...headers,'content-type':'text/plain'},body:'{}'})).status,415);
  assert.equal((await request(base+'entries',{method:'POST',headers:{...headers,'content-type':'application/json'},body:'x'.repeat(1048577)})).status,413);
  assert.equal((await request(base+'entries',{method:'PUT',headers:{...headers,'content-type':'application/json'},body:'{}'})).status,405);
  // Media follow the storage readiness: blocked while R2 is not ready.
  assert.equal((await request(base+'media/'+sha,{headers})).status,503);
  assert.equal((await request(base+'unknown',{headers})).status,503);
 },{allowTechnicalDocuments:true,storageProbe:async()=>'blocked'});
 await within(async()=>'ready',handle,async request=>{
  const headers={authorization:'Bearer '+token};
  assert.equal((await request(base+'media/'+sha,{headers})).status,200);
  assert.equal((await request(base+'media',{method:'POST',headers:{...headers,'content-type':'application/json'},body:'{"sha256":"x"}'})).status,200);
  assert.equal((await request(base+'media',{method:'POST',headers:{...headers,'content-type':'application/json'},body:'x'.repeat(1900001)})).status,413);
 },{allowTechnicalDocuments:true,storageProbe:async()=>'ready'});
 assert.deepEqual(seen,['GET '+base+'entries?since=0','POST '+base+'entries','GET '+base+'media/'+sha,'POST '+base+'media']);
});

test('Minha CIPA member paths pass the public stage only when enabled, JSON writes and checked binaries',async()=>{
 const C='/api/v1/companies/'+company+'/cipa',id='cccccccc-cccc-4ccc-8ccc-cccccccccccc';
 const jpeg=Buffer.concat([Buffer.from([0xff,0xd8,0xff]),Buffer.alloc(40,3)]),sha=createHash('sha256').update(jpeg).digest('hex');
 const pdf=Buffer.from('%PDF-1.4 fixture');
 const seen=[];
 const handle=async req=>{
  const path=new URL(req.url).pathname;seen.push(req.method+' '+path);
  if(path.endsWith('/photos/before'))return new Response(jpeg,{status:200,headers:{'content-type':'image/jpeg','content-length':String(jpeg.length),'x-content-sha256':sha}});
  if(path.endsWith('/photos/after'))return new Response(jpeg,{status:200,headers:{'content-type':'image/jpeg','content-length':String(jpeg.length),'x-content-sha256':'b'.repeat(64)}});
  if(path.endsWith('/minutes-publication/pdf'))return new Response(pdf,{status:200,headers:{'content-type':'application/pdf','content-length':String(pdf.length),'content-disposition':'attachment; filename="ata-cipa-'+id+'.pdf"'}});
  return Response.json({ok:true});
 };
 await within(async()=>'ready',handle,async request=>{
  assert.equal((await request('/api/v1/cipa/member/dashboard',{headers:{authorization:'Bearer '+token}})).status,503);
 });
 assert.equal(seen.length,0);
 await within(async()=>'ready',handle,async request=>{
  const headers={authorization:'Bearer '+token};
  assert.equal((await request('/api/v1/cipa/member/dashboard',{headers})).status,200);
  assert.equal((await request(C+'/mandates/'+id+'/inspection-schedules/'+id+'/submit',{method:'PUT',headers:{...headers,'content-type':'application/json'},body:'{"baseVersion":1}'})).status,200);
  assert.equal((await request(C+'/observations/'+id+'/recommendation/ack',{method:'POST',headers:{...headers,'content-type':'application/json'},body:'{"reviewId":"x"}'})).status,200);
  assert.equal((await request(C+'/observations/'+id+'/recommendation',{method:'PUT',headers:{...headers,'content-type':'application/json'},body:'{}'})).status,405);
  assert.equal((await request(C+'/meetings/'+id+'/minutes',{method:'PUT',headers:{...headers,'content-type':'application/json'},body:'x'.repeat(32001)})).status,413);
  assert.equal((await request(C+'/observations/'+id+'/corrections/'+id+'/photos',{method:'PUT',headers:{...headers,'content-type':'application/json'},body:'{"before":1}'})).status,200);
  const photo=await request(C+'/observations/'+id+'/corrections/'+id+'/photos/before',{headers});
  assert.equal(photo.status,200);assert.equal(photo.headers['content-type'],'image/jpeg');assert.deepEqual(photo.bytes,jpeg);assert.equal(photo.headers['x-content-sha256'],sha);
  // A photo whose bytes do not match its digest never leaves the stage.
  assert.equal((await request(C+'/observations/'+id+'/corrections/'+id+'/photos/after',{headers})).status,503);
  const file=await request(C+'/meetings/'+id+'/minutes-publication/pdf',{headers});
  assert.equal(file.status,200);assert.equal(file.headers['content-type'],'application/pdf');assert.deepEqual(file.bytes,pdf);
  assert.equal(file.headers['content-disposition'],'attachment; filename="ata-cipa-'+id+'.pdf"');
  assert.equal((await request(C+'/overview',{headers})).status,503);
 },{allowCipaMember:true});
 assert.equal(seen.filter(x=>x.includes('/overview')).length,0);
});

test('worksite and group stages permit large JSON only with the legacy gate and refuse oversized requests in Portuguese',async()=>{
 const seen=[], handle=async req=>{seen.push([new URL(req.url).pathname,(await req.text()).length]);return Response.json({ok:true});};
 const headers={authorization:'Bearer '+token,'content-type':'application/json'};
 for(const [action,limit] of [['worksite_followup_sync_v1',300000],['company_groups_sync_v1',512000]]){
  const path='/api/v1/technician/legacy/'+action;
  await within(async()=>'ready',handle,async request=>{
   assert.equal((await request(path,{method:'POST',headers,body:'{}'})).status,503);
  });
  await within(async()=>'ready',handle,async request=>{
   const body=JSON.stringify({data:'a'.repeat(25000)});
   assert.equal((await request(path,{method:'POST',headers,body})).status,200);
   const large=await request(path,{method:'POST',headers,body:'a'.repeat(limit+1)});
   assert.equal(large.status,413);
   const error=large.data;
   assert.equal(error.ok,false);assert.equal(error.code,'PAYLOAD_TOO_LARGE');assert.ok(error.message);
  },{allowTechnicianLegacy:true});
 }
 assert.equal(seen.length,2);assert.ok(seen.every(([,size])=>size>16384));
});
