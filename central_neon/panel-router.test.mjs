import test from 'node:test';
import assert from 'node:assert/strict';
import {createPanelRouter} from './panel-router.mjs';
const c='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa',other='bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb';
const company='/api/v1/panels/companies/';
const admin='/api/v1/panels/admin/';
function fixture(){
 let profile={ok:true,role:'cliente',globalAdmin:false},calls=[];
 const handle=createPanelRouter({verify:async t=>{if(t!=='qa.qa.qa')throw Error();return 'qa';},
  transaction:async(subject,fn)=>fn(async(sql,args)=>{
   calls.push({subject,sql,args});
   if(sql.includes('panel_session'))return {rows:[{result:profile}]};
   if(sql.includes('portal_overview')&&args[0]!==c)throw Object.assign(Error(),{code:'42501'});
   return {rows:[{result:sql.includes('business_catalog')?{ok:true,partial:true,groups:[],units:[]}:{inspections:3}}]};
  })});
 const req=(path,method='GET',token='qa.qa.qa')=>new Request('https://example.test'+path,{method,headers:{authorization:'Bearer '+token}});
 return {handle,req,calls,profile:p=>{profile=p;}};
}
test('client restricted to authorized company and read-only routes',async()=>{
 const f=fixture();
 assert.equal(await f.handle(f.req('/api/legacy')),null);
 assert.equal((await f.handle(f.req(company+c+'/overview','POST'))).status,405);
 const r=await f.handle(f.req(company+c+'/overview'));
 assert.equal(r.status,200);assert.equal((await r.json()).data.inspections,3);
 assert.equal(r.headers.get('cache-control'),'private, no-store');
 assert.equal((await f.handle(f.req(company+other+'/overview'))).status,403);
 assert.equal((await f.handle(f.req(admin+'overview'))).status,403);
 assert.equal((await f.handle(f.req(company+c+'/overview','GET','bad.bad.bad'))).status,401);
 f.profile({ok:false});assert.equal((await f.handle(f.req(company+c+'/overview'))).status,403);
});
test('global admin only, filter validation and partial group response preserved',async()=>{
 const f=fixture();f.profile({ok:true,role:'admin',globalAdmin:false});
 assert.equal((await f.handle(f.req(admin+'overview'))).status,403);
 f.profile({ok:true,role:'admin',globalAdmin:true});
 assert.equal((await f.handle(f.req(admin+'overview'))).status,200);
 const r=await f.handle(f.req(admin+'business'));assert.equal((await r.json()).data.partial,true);
 assert.equal((await f.handle(f.req(admin+'supervision?days=91'))).status,400);
 assert.equal((await f.handle(f.req(admin+'supervision?limit=2&limit=3'))).status,400);
 assert.equal((await f.handle(f.req(admin+'supervision?days=7&limit=20'))).status,200);
 assert.deepEqual(f.calls.at(-1).args,[7,20]);
});

test('client catalog and published details require individual client role and explicit scope',async()=>{
 const id='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa',path='/api/v1/panels/client/companies';
 let role='cliente',denied=false;
 const h=createPanelRouter({verify:async()=> 'qa',transaction:async(s,fn)=>fn(async(sql,args)=>{
  if(sql.includes('panel_session_v1'))return {rows:[{result:{ok:true,role,globalAdmin:false}}]};
  assert.match(sql,/client_panel_catalog_v1/);
  if(denied)throw Object.assign(Error(),{code:'42501'});
  return {rows:[{result:{ok:true,protocol:'client-panel-v1',...(args[0]===null?{companies:[{id}]}:{company:{id:args[0]}})}}]};
 })});
 const req=p=>new Request('https://qa.example'+p,{headers:{authorization:'Bearer qa.qa.qa'}});
 assert.equal((await h(req(path))).status,200);
 assert.equal((await h(req(path+'/'+id))).status,200);
 assert.equal((await h(req(path+'/invalid'))).status,400);
 denied=true;assert.equal((await h(req(path+'/'+id))).status,403);
 role='tecnico';assert.equal((await h(req(path))).status,403);
});
