import test from 'node:test';
import assert from 'node:assert/strict';
import {createClientLoginRouter} from './client-login-router.mjs';
import {ClientPanelSession,filterFindings} from './public/cliente/session.mjs';
const id='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa',other='bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb';
const catalog={ok:true,protocol:'client-panel-v1',profile:{role:'cliente',name:'QA'},companies:[{id,name:'QA'}]};
test('login only accepts verified client and same-origin requests',async()=>{
 let allowed=true,denied=false,subject='qa';
 const h=createClientLoginRouter({verify:async()=>subject,login:async()=>({token:'qa.qa.qa',subject:'qa'}),limitLogin:async()=>allowed,transaction:async(s,fn)=>fn(async(sql,args)=>{
  assert.match(sql,/client_panel_catalog_v1/);assert.deepEqual(args,[]);
  if(denied)throw Object.assign(Error(),{code:'42501'});
  return {rows:[{result:catalog}]};
 })});
 const req=origin=>new Request('https://qa.example/api/v1/panels/client/login',{method:'POST',headers:{'content-type':'application/json',origin},body:JSON.stringify({email:'qa@example.com',password:'qa'})});
 assert.equal((await h(req('https://evil.example'))).status,403);
 const r=await h(req('https://qa.example'));assert.equal(r.status,200);assert.equal((await r.json()).token,'qa.qa.qa');assert.match(r.headers.get('cache-control'),/no-store/);
 denied=true;assert.equal((await h(req('https://qa.example'))).status,403);
 denied=false;subject='other';assert.equal((await h(req('https://qa.example'))).status,401);
 allowed=false;assert.equal((await h(req('https://qa.example'))).status,429);
});
test('memory session clears, prevents other company and rejects stale response',async()=>{
 let resolve,revoked=0;
 const s=new ClientPanelSession(async(path,opts)=>{
  assert.equal(opts.credentials,'omit');assert.equal(opts.redirect,'error');
  if(path.endsWith('/login'))return Response.json({...catalog,token:'qa.qa.qa'});
  assert.equal(opts.headers.Authorization,'Bearer qa.qa.qa');
  return await new Promise(r=>resolve=r);
 },()=>revoked++);
 const d=await s.login('qa@example.com','qa');assert.equal(d.token,undefined);
 await assert.rejects(s.company(other),/autorizada/);
 const pending=s.company(id);s.logout();resolve(Response.json({ok:true,protocol:'client-panel-v1',source:'published_only',company:{id,permissions:{}}}));
 await assert.rejects(pending,/Sessão encerrada/);assert.equal(s.signedIn,false);assert.equal(revoked,0);
});
test('finding filters respect permission and accents',()=>{
 const c={permissions:{naoConformidades:true},findings:[{title:'Proteção',site:'Produção',status:'open',priority:'high'},{title:'Oculta',status:'archived',priority:'high'}]};
 assert.equal(filterFindings(c,{search:'protecao',priority:'high'}).length,1);
 assert.equal(filterFindings({...c,permissions:{naoConformidades:'true'}}).length,0);
 assert.equal(filterFindings(c,{status:'resolved'}).length,0);
});
