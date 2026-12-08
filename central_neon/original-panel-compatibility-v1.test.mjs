import test from 'node:test';
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {createOriginalPanelCompatibility} from './original-panel-compatibility-v1.mjs';
const origin='https://br-noisy-mode-bess53yc-auditarsst.compute.c-9.us-east-2.aws.neon.tech',email='admin@example.test';
const env={NEON_BRANCH_ID:'br-noisy-mode-bess53yc',SST_ENVIRONMENT:'homologacao',SST_ORIGINAL_PANEL_QA:'true',SST_ADMIN_QA_EMAIL:email,SST_LOGIN_LIMIT_SECRET:'x'.repeat(32),SST_DATABASE_URL:'postgresql://auditar_sst_native_login:qa@ep-divine-butterfly-bea0o7k0.c-9.us-east-2.aws.neon.tech/neondb'};
const req=(method,args=[],token='',site=origin)=>new Request(origin+'/api/legacy',{method:'POST',headers:{Origin:site,'Content-Type':'application/json',...(token?{Authorization:'Bearer '+token}:{})},body:JSON.stringify({method,args})});
function fixture({allowed=true,role='admin',authOK=true}={}){
 let calls=[],authCalls=0,closed=0;const sessions=new Map();
 const transaction=async(subject,fn)=>fn(async(sql,args=[])=>{
 calls.push([subject,sql,args]);let result;
 if(sql.includes('native_login_allow_v1'))return {rows:[{allowed}]};
 if(sql.includes('device_session'))result={ok:true,role,globalLegacyAccess:true,account:'qa-subject',name:'Administrador QA'};
 else if(sql.includes('original_panel_session_v1')){
 const [mode,h,ttl]=args;
 if(mode==='issue'){assert.equal(subject,'qa-subject');assert.ok(ttl<=600&&ttl>0);sessions.set(h,subject);result={ok:true};}
 else if(mode==='resolve'){assert.equal(subject,'');if(!sessions.has(h))throw Object.assign(Error('not found'),{code:'42501'});result={ok:true,subject:sessions.get(h)};}
 else{sessions.delete(h);result={ok:true};}
 }else if(sql.includes('panel_session_v1'))result={ok:true,role:'admin',globalAdmin:true};
 else if(sql.includes('original_visible_catalog_v1'))result={ok:true,user:{role:'admin'},companies:[]};
 else if(sql==='SET TRANSACTION READ ONLY')return {};
 else throw Error('unexpected SQL');
 return {rows:[{result}]};
 });
 const h=createOriginalPanelCompatibility({env,Pool:class{async end(){closed++;}},jose:{decodeJwt:()=>({exp:Math.floor(Date.now()/1000)+900})},preflight:async()=>({ok:true}),makeDatabase:()=>({transaction}),makeAuth:()=>({login:async()=>{authCalls++;return authOK?{subject:'qa-subject',token:'provider.jwt.secret'}:null;},verify:async()=> 'qa-subject'})});
 return {h,calls,sessions,counts:()=>[authCalls,closed]};
}
test('original login contract, hashed session, authenticated read and actual logout revocation',async()=>{
 const f=fixture(),r=await f.h(req('agUnifiedLogin',[email,'qa-password']));
 assert.equal(r.status,200);const d=await r.json();assert.equal(d.portalMode,'individual');assert.equal(d.user.role,'admin');assert.match(d.token,/^[a-f0-9]{64}$/);assert.ok(!JSON.stringify(d).includes('provider.jwt.secret'));
 assert.ok(f.sessions.has(createHash('sha256').update(d.token).digest('hex')));assert.ok(!f.sessions.has(d.token));
 const s=await f.h(req('clientPortalStartData',[],d.token));assert.equal(s.status,200);assert.equal((await s.json()).ok,true);
 assert.equal((await f.h(req('clientPortalLogout',[],d.token))).status,200);
 assert.equal((await f.h(req('clientPortalStartData',[],d.token))).status,401);assert.equal(f.sessions.size,0);assert.deepEqual(f.counts(),[1,4]);
});
test('bad origin and unknown account rejected without auth; no session on denied or invalid login',async()=>{
 const f=fixture();assert.equal((await f.h(req('agUnifiedLogin',[email,'qa-password'],'','https://other.test'))).status,403);
 assert.equal((await f.h(req('agUnifiedLogin',['other@example.test','qa-password']))).status,401);assert.equal(f.calls.length,0);
 for(const opts of [{allowed:false},{role:'tecnico'},{authOK:false}]){
 const x=fixture(opts);assert.notEqual((await x.h(req('agUnifiedLogin',[email,'qa-password']))).status,200);assert.equal(x.sessions.size,0);
 }
});