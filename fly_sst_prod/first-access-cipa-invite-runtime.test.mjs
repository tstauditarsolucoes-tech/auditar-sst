import test from 'node:test';
import assert from 'node:assert/strict';
import {createFirstAccessStage,firstAccessConfiguration} from './first-access-runtime.mjs';
import {loadFirstAccessPage} from './original-portal-page.mjs';

const app='auditar-sst-qa',origin='https://auditar-sst-qa.fly.dev';
const baseUrl='https://provider.example.invalid/neondb/auth';
const SUB='cccccccc-0000-4000-8000-000000000002';
const env={FLY_APP_NAME:app,SST_ENVIRONMENT:'homologacao',SST_FIRST_ACCESS_STAGE:'true',SST_CLIENT_INVITE_QA:'true',SST_CIPA_MEMBER_INVITE_QA:'true'};

test('CIPA member invitations extend the QA invitation mode and never stand alone',()=>{
 assert.deepEqual(firstAccessConfiguration(env,app),{clientInvites:true,cipaMemberInvites:true});
 const {SST_CIPA_MEMBER_INVITE_QA,...clientOnly}=env;
 assert.deepEqual(firstAccessConfiguration(clientOnly,app),{clientInvites:true});
 for(const [config,target] of [
  [{...env,SST_CIPA_MEMBER_INVITE_QA:'1'},app],
  [{...env,SST_CLIENT_INVITE_QA:undefined},app],
  [{...env,SST_ENVIRONMENT:'producao'},app],
  [env,'auditar-sst-prod']
 ])assert.throws(()=>firstAccessConfiguration(config,target),/first_access_not_configured/);
 assert.throws(()=>createFirstAccessStage({baseUrl,origin,cipaMemberInvites:true,transaction:async()=>{},limitLogin:async()=>true}),/first_access_not_configured/);
});

function fixture({client=false,member=true,enabled=true,providerSubject=null,memberAfterSignUp=true,clientAfterSignUp=false,limit=true}={}){
 const state={subject:providerSubject,signedUp:false},db=[],provider=[],limits=[];
 const transaction=async(subject,fn)=>fn(async(sql,args=[])=>{
  db.push({subject,sql,args});
  if(sql.includes("original_client_invite_v1('pending'")){
   assert.equal(subject,'');
   return {rows:[{result:client||clientAfterSignUp&&state.signedUp?{ok:true,available:true,name:'Cliente',subject:state.subject}:{ok:true,available:false}}]};
  }
  if(sql.includes("cipa_member_invite_v1('pending'")){
   assert.equal(subject,'');
   const {email}=JSON.parse(args[0]);
   const open=member&&email==='maria@empresa.com'&&(!state.signedUp||memberAfterSignUp);
   return {rows:[{result:open?{ok:true,available:true,name:'Maria Souza',subject:state.subject}:{ok:true,available:false}}]};
  }
  if(sql.includes('account_status()'))return {rows:[{result:{registered:false}}]};
  if(sql.includes("original_client_invite_v1('accept'"))return {rows:[{result:{ok:true,accepted:true,name:'Cliente',active:true}}]};
  if(sql.includes("cipa_member_invite_v1('accept'"))return {rows:[{result:{ok:true,accepted:true,name:'Maria Souza'}}]};
  throw Error('unexpected statement');
 });
 const fetcher=async(url,options)=>{
  const path=url.pathname.replace('/neondb/auth/',''),body=JSON.parse(options.body);
  provider.push({path,body});
  if(path==='sign-up/email'){state.subject=SUB;state.signedUp=true;return Response.json({user:{id:SUB,email:body.email,emailVerified:false}});}
  if(path==='email-otp/verify-email')return Response.json({status:true,user:{id:state.subject,emailVerified:true}});
  return Response.json({success:true});
 };
 const handle=createFirstAccessStage({baseUrl,origin,clientInvites:true,...(enabled?{cipaMemberInvites:true}:{}),transaction,limitLogin:async x=>{limits.push({email:x.email,statements:db.length});return limit;},fetcher});
 const req=(operation,extra={},email='maria@empresa.com')=>handle(new Request(origin+'/api/v1/auth/first-access/'+operation,
  {method:'POST',headers:{'content-type':'application/json',origin},body:JSON.stringify({email,...extra})}));
 return {req,db,provider,limits};
}

test('an invited CIPA member goes through the same four steps and is accepted as a member',async()=>{
 const f=fixture();
 let r=await f.req('email-code');
 assert.equal(r.status,200);assert.deepEqual(await r.json(),{ok:true});
 assert.deepEqual(f.provider.map(x=>x.path),['sign-up/email','email-otp/send-verification-otp']);
 assert.equal(f.provider[0].body.name,'Maria Souza');
 assert.equal((await f.req('verify-email',{otp:'123456'})).status,200);
 assert.equal((await f.req('password-code')).status,200);
 r=await f.req('set-password',{otp:'654321',password:'uma senha longa de teste'});
 assert.equal(r.status,200);assert.deepEqual(await r.json(),{ok:true,accepted:true,kind:'cipa'});
 const accepts=f.db.filter(x=>x.sql.includes("'accept'"));
 assert.equal(accepts.length,1);assert.ok(accepts[0].sql.includes('cipa_member_invite_v1'));assert.equal(accepts[0].subject,SUB);
});

test('a client-only invitation keeps its own acceptance',async()=>{
 const f=fixture({client:true,member:false,providerSubject:SUB});
 const r=await f.req('set-password',{otp:'654321',password:'uma senha longa de teste'});
 assert.deepEqual(await r.json(),{ok:true,accepted:true});
 assert.ok(!f.db.some(x=>x.sql.includes("cipa_member_invite_v1('accept'")));
 assert.ok(f.db.some(x=>x.sql.includes("original_client_invite_v1('accept'")));
});

test('an e-mail with a pending client and a pending CIPA invitation is refused, never guessed',async()=>{
 for(const [op,extra,subject] of [['email-code',{},null],['set-password',{otp:'654321',password:'uma senha longa de teste'},SUB]]){
  const f=fixture({client:true,providerSubject:subject});
  const r=await f.req(op,extra);
  assert.equal(r.status,403,op);assert.deepEqual(await r.json(),{ok:false,error:'first_access_unavailable'});
  assert.equal(f.provider.length,0,op);
  assert.ok(!f.db.some(x=>x.sql.includes("'accept'")),op);
 }
});

test('the rate limit is checked before any invitation lookup',async()=>{
 const f=fixture({limit:false});
 const r=await f.req('email-code',{},'qualquer@exemplo.com');
 assert.equal(r.status,429);assert.deepEqual(await r.json(),{ok:false,error:'too_many_attempts'});
 assert.deepEqual(f.limits,[{email:'qualquer@exemplo.com',statements:0}]);
 assert.equal(f.db.length,0);assert.equal(f.provider.length,0);
});

test('without the CIPA flag a member invitation is never consulted',async()=>{
 const f=fixture({enabled:false});
 const r=await f.req('email-code');
 assert.equal(r.status,403);assert.deepEqual(await r.json(),{ok:false,error:'first_access_unavailable'});
 assert.ok(!f.db.some(x=>x.sql.includes('cipa_member_invite_v1')));
 assert.equal(f.provider.length,0);
});

test('an invitation that changes kind or disappears after sign-up fails closed',async()=>{
 for(const opts of [{memberAfterSignUp:false},{clientAfterSignUp:true}]){
  const f=fixture(opts);
  const r=await f.req('email-code');
  assert.equal(r.status,503);
  assert.deepEqual(f.provider.map(x=>x.path),['sign-up/email']);
 }
});

test('the Minha CIPA first-access page speaks to the CIPA member',()=>{
 let html='';loadFirstAccessPage(true,true,'cipa')({method:'GET'},{setHeader(){},end:b=>html=b.toString()});
 assert.ok(html.includes('Primeiro acesso • Minha CIPA'));
 assert.ok(html.includes('E-mail informado pelo técnico'));
 assert.ok(html.includes('/minha-cipa'));
 assert.ok(!html.includes('Painel do Cliente'));
 let client='';loadFirstAccessPage(true,true)({method:'GET'},{setHeader(){},end:b=>client=b.toString()});
 // A member who opens the client page is still told where to sign in.
 assert.ok(client.includes("d.kind==='cipa'"));
 assert.ok(client.includes('Primeiro acesso do cliente'));
});
