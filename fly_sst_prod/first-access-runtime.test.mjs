import test from 'node:test';
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {readFileSync} from 'node:fs';
import {Script} from 'node:vm';
import {createFirstAccessStage,firstAccessPath} from './first-access-runtime.mjs';
import {stageRouteMethod,stageBodyLimit} from './identity-runtime.mjs';
import {loadFirstAccessPage} from './original-portal-page.mjs';
import {makeProductionServer} from './server.mjs';
const email='fixture@example.invalid',subject='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa1',origin='https://app.example.invalid',baseUrl='https://provider.example.invalid/neondb/auth',prefix='/api/v1/auth/first-access/';
function fixture({registered=false,allowed=true,providerStatus=200,wrongSubject=false}={}){
 const calls=[];
 const handle=createFirstAccessStage({baseUrl,origin,emailDigest:createHash('sha256').update(email).digest('hex'),subject,
  transaction:async(s,fn)=>{assert.equal(s,subject);return fn(async(sql,args)=>{assert.match(sql,/account_status/);assert.deepEqual(args,[]);return {rows:[{result:{registered}}]}});},
  limitLogin:async({email:e})=>{assert.equal(e,email);return allowed;},
  fetcher:async(url,opts)=>{calls.push({url:url.href,body:JSON.parse(opts.body)});assert.equal(opts.headers.Origin,origin);assert.equal(opts.redirect,'error');assert.equal(opts.method,'POST');if(providerStatus!==200)return new Response('secret provider response',{status:providerStatus});
   return Response.json(url.href.endsWith('/verify-email')?{status:true,user:{id:wrongSubject?'other':subject,emailVerified:true},token:'never-expose-this'}:{success:true,token:'never-expose-this'});}
 });
 const req=(op,data,{method='POST',requestOrigin=origin,headers={},query=''}={})=>handle(new Request(origin+prefix+op+query,{method,headers:{'content-type':'application/json',origin:requestOrigin,...headers},...(method==='POST'?{body:JSON.stringify(data)}:{})}));
 return {req,calls};
}
test('four restricted provider OTP operations; no credentials or sessions returned',async()=>{
 const f=fixture();
 for(const [op,body,path] of [
 ['email-code',{email},'/email-otp/send-verification-otp'],
 ['verify-email',{email,otp:'123456'},'/email-otp/verify-email'],
 ['password-code',{email},'/email-otp/request-password-reset'],
 ['set-password',{email,otp:'987654',password:'sample fixture password'},'/email-otp/reset-password']]){
  const r=await f.req(op,body);assert.equal(r.status,200);assert.deepEqual(await r.json(),{ok:true});assert.ok(f.calls.at(-1).url.endsWith(path));
 }
 assert.equal(f.calls[0].body.type,'email-verification');assert.equal(f.calls[3].body.password,'sample fixture password');
});
test('wrong email, query, origin, auth, shape, OTP or password rejected without provider request; registered closes access',async()=>{
 const f=fixture();
 for(const [op,data,opts,status] of [
 ['email-code',{email:'other@example.invalid'}, {},403],
 ['email-code',{email},{requestOrigin:'https://evil.invalid'},403],
 ['email-code',{email},{query:'?a=1'},403],
 ['email-code',{email},{headers:{authorization:'Bearer invalid'}},403],
 ['email-code',{email,subject}, {},400],
 ['verify-email',{email,otp:'x'}, {},400],
 ['set-password',{email,otp:'123456',password:'short'}, {},400],
 ['email-code',{email},{method:'GET'},405]]){
  assert.equal((await f.req(op,data,opts)).status,status);
 }
 assert.equal(f.calls.length,0);
 const closed=fixture({registered:true});assert.equal((await closed.req('email-code',{email})).status,403);assert.equal(closed.calls.length,0);
 const limited=fixture({allowed:false});assert.equal((await limited.req('email-code',{email})).status,429);assert.equal(limited.calls.length,0);
});
test('provider failures sanitized; verified identity must match preauthorized subject',async()=>{
 for(const [cfg,op,status] of [[{providerStatus:400},'verify-email',400],[{providerStatus:429},'email-code',429],[{wrongSubject:true},'verify-email',503]]){
  const f=fixture(cfg);const r=await f.req(op,op==='verify-email'?{email,otp:'123456'}:{email});assert.equal(r.status,status);assert.ok(!JSON.stringify(await r.json()).includes('secret'));
 }
});
test('only exact first access routes are exposed under explicit flag and body limit',()=>{
 for(const op of ['email-code','verify-email','password-code','set-password']){
  const p=prefix+op;assert.equal(firstAccessPath(p),true);assert.equal(stageRouteMethod(p,true,true,'POST',true,true,true,false),null);assert.equal(stageRouteMethod(p,true,true,'POST',true,true,true,true),'POST');assert.equal(stageBodyLimit(p),4096);
 }
 assert.equal(stageRouteMethod(prefix+'register-admin',true,true,'POST',true,true,true,true),null);
});
test('first access document is same origin, no inline handlers or built-in email, and CSP prevents third-party access',async()=>{
 const html=readFileSync(new URL('./first-access.html',import.meta.url),'utf8');
 new Script(html.match(/<script>([\s\S]*?)<\/script>/)[1]);assert.ok(!html.includes(email));assert.ok(html.includes('autocomplete="new-password"'));
 const server=makeProductionServer({probe:async()=> 'ready',firstAccessPage:loadFirstAccessPage()});
 await new Promise(r=>server.listen(0,'127.0.0.1',r));
 try{
  const r=await fetch('http://127.0.0.1:'+server.address().port+'/primeiro-acesso');
  assert.equal(r.status,200);assert.match(r.headers.get('content-security-policy'),/connect-src 'self'/);assert.equal(r.headers.get('cache-control'),'no-store');assert.match(await r.text(),/Primeiro acesso administrativo/);
 }finally{await new Promise(r=>server.close(r));}
});
