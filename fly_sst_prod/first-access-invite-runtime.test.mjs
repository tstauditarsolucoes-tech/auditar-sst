import test from 'node:test';
import assert from 'node:assert/strict';
import {createFirstAccessStage,firstAccessConfiguration} from './first-access-runtime.mjs';
import {loadFirstAccessPage} from './original-portal-page.mjs';

const app='auditar-sst-qa',origin='https://auditar-sst-qa.fly.dev';
const baseUrl='https://provider.example.invalid/neondb/auth';
const SUB='cccccccc-0000-4000-8000-000000000001';
const env={FLY_APP_NAME:app,SST_ENVIRONMENT:'homologacao',SST_FIRST_ACCESS_STAGE:'true',SST_CLIENT_INVITE_QA:'true'};

test('client invitations are a QA-only first-access mode, never mixed with fixed bindings',()=>{
 assert.deepEqual(firstAccessConfiguration(env,app),{clientInvites:true});
 const digest='a'.repeat(64);
 for(const [config,target] of [
  [env,'auditar-sst-prod'],
  [{...env,FLY_APP_NAME:'auditar-sst-prod'},app],
  [{...env,SST_ENVIRONMENT:'producao'},app],
  [{...env,SST_FIRST_ACCESS_STAGE:'false'},app],
  [{...env,SST_CLIENT_INVITE_QA:'1'},app],
  [{...env,SST_FIRST_ACCESS_QA_BINDINGS:JSON.stringify([{emailDigest:digest,subject:SUB}])},app],
  [{...env,SST_FIRST_ACCESS_EMAIL_SHA256:digest},app],
  [{...env,SST_FIRST_ACCESS_SUBJECT:SUB},app]
 ])assert.throws(()=>firstAccessConfiguration(config,target),/first_access_not_configured/);
 assert.throws(()=>createFirstAccessStage({baseUrl,origin:'https://auditar-sst-prod.fly.dev',clientInvites:true,transaction:async()=>{},limitLogin:async()=>true}),/first_access_not_configured/);
});

function fixture({invited=true,providerSubject=null,registered=false,limited=false,acceptFails=false,signUpEmail=null,signUpStatus=200}={}){
 const state={subject:providerSubject},db=[],provider=[];
 const transaction=async(subject,fn)=>fn(async(sql,args=[])=>{
  db.push({subject,sql,args});
  if(sql.includes("original_client_invite_v1('pending'")){
   assert.equal(subject,'');
   const {email}=JSON.parse(args[0]);
   return {rows:[{result:invited&&email==='novo@empresa.com'?{ok:true,available:true,name:'Novo Cliente',subject:state.subject}:{ok:true,available:false}}]};
  }
  if(sql.includes('account_status()'))return {rows:[{result:{registered}}]};
  if(sql.includes("original_client_invite_v1('accept'")){
   if(acceptFails)throw Object.assign(Error('provider session open'),{code:'23514'});
   return {rows:[{result:{ok:true,accepted:true,name:'Novo Cliente',active:true}}]};
  }
  throw Error('unexpected statement');
 });
 const fetcher=async(url,options)=>{
  const path=url.pathname.replace('/neondb/auth/',''),body=JSON.parse(options.body);
  provider.push({path,body,origin:options.headers.Origin});
  if(path==='sign-up/email'){
   if(signUpStatus!==200)return Response.json({message:'nope'},{status:signUpStatus});
   state.subject=SUB;
   return Response.json({token:'never-forward',user:{id:SUB,email:signUpEmail??body.email,emailVerified:false}});
  }
  if(path==='email-otp/verify-email')return Response.json({status:true,token:'never-forward',user:{id:state.subject,emailVerified:true}});
  return Response.json({success:true,token:'never-forward'});
 };
 const handle=createFirstAccessStage({baseUrl,origin,clientInvites:true,transaction,limitLogin:async()=>!limited,fetcher});
 const req=(operation,extra={},email='novo@empresa.com')=>handle(new Request(origin+'/api/v1/auth/first-access/'+operation,
  {method:'POST',headers:{'content-type':'application/json',origin},body:JSON.stringify({email,...extra})}));
 return {req,db,provider,state};
}

test('an invited client creates the provider account, confirms the e-mail, sets the password and is accepted',async()=>{
 const f=fixture();
 let r=await f.req('email-code',{},' Novo@Empresa.com ');
 assert.equal(r.status,200);assert.deepEqual(await r.json(),{ok:true});
 assert.deepEqual(f.provider.map(x=>x.path),['sign-up/email','email-otp/send-verification-otp']);
 const signUp=f.provider[0].body;
 assert.deepEqual(Object.keys(signUp).sort(),['email','name','password']);
 assert.equal(signUp.email,'novo@empresa.com');assert.equal(signUp.name,'Novo Cliente');assert.ok(signUp.password.length>=40);
 assert.deepEqual(f.provider[1].body,{email:'novo@empresa.com',type:'email-verification'});
 assert.ok(f.provider.every(x=>x.origin===origin));
 r=await f.req('verify-email',{otp:'123456'});assert.equal(r.status,200);assert.deepEqual(await r.json(),{ok:true});
 r=await f.req('password-code');assert.equal(r.status,200);
 r=await f.req('set-password',{otp:'654321',password:'uma senha longa de teste'});
 assert.equal(r.status,200);assert.deepEqual(await r.json(),{ok:true,accepted:true});
 const accept=f.db.find(x=>x.sql.includes("'accept'"));assert.equal(accept.subject,SUB);
 // The random sign-up password is never reused or returned.
 assert.ok(f.provider.every(x=>x.path==='sign-up/email'||x.body.password!==signUp.password));
 assert.equal(f.provider.filter(x=>x.path==='sign-up/email').length,1);
});

test('without an invitation, or once registered, nothing reaches the provider',async()=>{
 for(const opts of [{invited:false},{providerSubject:SUB,registered:true}]){
  const f=fixture(opts);
  for(const [op,extra] of [['email-code',{}],['verify-email',{otp:'123456'}],['password-code',{}],['set-password',{otp:'123456',password:'uma senha longa de teste'}]]){
   const r=await f.req(op,extra);assert.equal(r.status,403);assert.deepEqual(await r.json(),{ok:false,error:'first_access_unavailable'});
  }
  assert.equal(f.provider.length,0);
 }
});

test('later steps before step 1 ask for the e-mail confirmation first, without creating an account',async()=>{
 const f=fixture();
 for(const [op,extra] of [['verify-email',{otp:'123456'}],['password-code',{}],['set-password',{otp:'123456',password:'uma senha longa de teste'}]]){
  const r=await f.req(op,extra);assert.equal(r.status,409);assert.deepEqual(await r.json(),{ok:false,error:'confirm_email_first'});
 }
 assert.equal(f.provider.length,0);
});

test('an existing provider account skips sign-up; limits, bad codes and provider failures fail closed',async()=>{
 let f=fixture({providerSubject:SUB});
 assert.equal((await f.req('email-code')).status,200);
 assert.deepEqual(f.provider.map(x=>x.path),['email-otp/send-verification-otp']);
 f=fixture({limited:true});
 assert.equal((await f.req('email-code')).status,429);assert.equal(f.provider.length,0);
 f=fixture({providerSubject:SUB});
 assert.equal((await f.req('verify-email',{otp:'12'})).status,400);assert.equal(f.provider.length,0);
 f=fixture({signUpStatus:422});
 assert.equal((await f.req('email-code')).status,503);assert.deepEqual(f.provider.map(x=>x.path),['sign-up/email']);
 f=fixture({signUpEmail:'outro@empresa.com'});
 assert.equal((await f.req('email-code')).status,503);assert.deepEqual(f.provider.map(x=>x.path),['sign-up/email']);
});

test('a password set without acceptance is reported, not hidden',async()=>{
 const f=fixture({providerSubject:SUB,acceptFails:true});
 const r=await f.req('set-password',{otp:'123456',password:'uma senha longa de teste'});
 assert.equal(r.status,200);assert.deepEqual(await r.json(),{ok:true,accepted:false});
});

test('the invitation page speaks to the client and explains each result',()=>{
 let html='';loadFirstAccessPage(true,true)({method:'GET'},{setHeader(){},end:b=>html=b.toString()});
 assert.ok(html.includes('Primeiro acesso do cliente'));
 assert.ok(html.includes('E-mail cadastrado pela Auditar'));
 assert.ok(html.includes('confirm_email_first'));
 assert.ok(html.includes('Acesso liberado'));
 assert.ok(!html.includes('fictícia'));
});
