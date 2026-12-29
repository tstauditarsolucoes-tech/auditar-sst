import test from 'node:test';
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {createFirstAccessStage,firstAccessConfiguration} from './first-access-runtime.mjs';
import {loadFirstAccessPage} from './original-portal-page.mjs';

const app='auditar-sst-qa',origin='https://auditar-sst-qa.fly.dev';
const baseUrl='https://provider.example.invalid/neondb/auth';
const emails=Array.from({length:5},(_,i)=>'fixture'+i+'@example.invalid');
const rows=emails.map((e,i)=>({emailDigest:createHash('sha256').update(e).digest('hex'),subject:'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa'+i}));
const env={FLY_APP_NAME:app,SST_ENVIRONMENT:'homologacao',SST_FIRST_ACCESS_STAGE:'true',SST_FIRST_ACCESS_QA_BINDINGS:JSON.stringify(rows)};
test('QA activation has an explicit app, stage and isolated digest/subject allowlist',()=>{
 assert.deepEqual(firstAccessConfiguration(env,app),{qaBindings:rows});
 assert.equal(firstAccessConfiguration({},'auditar-sst-prod'),null);
 assert.deepEqual(firstAccessConfiguration({SST_FIRST_ACCESS_STAGE:'true',SST_FIRST_ACCESS_EMAIL_SHA256:rows[0].emailDigest,SST_FIRST_ACCESS_SUBJECT:rows[0].subject},'auditar-sst-prod'),rows[0]);
 for(const [config,target] of [
  [{...env,FLY_APP_NAME:'auditar-sst-prod'},app],
  [env,'auditar-sst-prod'],
  [{...env,SST_FIRST_ACCESS_STAGE:'false'},app],
  [{...env,SST_ENVIRONMENT:'producao'},app],
  [{...env,SST_FIRST_ACCESS_EMAIL_SHA256:rows[0].emailDigest},app],
  [{...env,SST_FIRST_ACCESS_SUBJECT:rows[0].subject},app],
  [{...env,SST_FIRST_ACCESS_QA_BINDINGS:'[]'},app],
  [{...env,SST_FIRST_ACCESS_QA_BINDINGS:'{bad'},app],
  [{...env,SST_FIRST_ACCESS_QA_BINDINGS:JSON.stringify([...rows,rows[0]])},app],
  [{...env,SST_FIRST_ACCESS_QA_BINDINGS:JSON.stringify([rows[0],rows[0]])},app],
  [{...env,SST_FIRST_ACCESS_QA_BINDINGS:JSON.stringify([rows[0],{...rows[1],subject:rows[0].subject}])},app],
  [{...env,SST_FIRST_ACCESS_QA_BINDINGS:JSON.stringify([{...rows[0],role:'admin'}])},app],
  [{...env,SST_FIRST_ACCESS_QA_BINDINGS:JSON.stringify([{...rows[0],subject:'bad'}])},app]
 ]) assert.throws(()=>firstAccessConfiguration(config,target),/first_access_not_configured/);
});
function fixture({registered=[],wrongSubject=false,limited=false}={}){
 const seen=[],calls=[];
 const handle=createFirstAccessStage({baseUrl,origin,qaBindings:rows,
  transaction:async(s,fn)=>{seen.push(s);return fn(async()=>({rows:[{result:{registered:registered.includes(s)}}]}));},
  limitLogin:async()=>!limited,
  fetcher:async(url,options)=>{
   const {email,otp,password}=JSON.parse(options.body);calls.push(email);
   const subject=rows[emails.indexOf(email)].subject;
   return Response.json(url.pathname.endsWith('/verify-email')?
    {status:true,user:{id:wrongSubject?rows[0].subject:subject,emailVerified:true},token:'never-forward'}:
    {success:true,token:'never-forward'});
  }});
 const req=(email,operation='email-code',extra={})=>handle(new Request(origin+'/api/v1/auth/first-access/'+operation,{method:'POST',headers:{'content-type':'application/json',origin},body:JSON.stringify({email,...extra})}));
 return {req,seen,calls};
}
test('all five exact identities select the server pinned subject, not a request role',async()=>{
 const f=fixture();
 for(const email of emails){
  const r=await f.req(email,'verify-email',{otp:'123456'});
  assert.equal(r.status,200);assert.deepEqual(await r.json(),{ok:true});
 }
 assert.deepEqual(f.seen,rows.map(row=>row.subject));
 assert.deepEqual(f.calls,emails);
 assert.equal((await f.req('unknown@example.invalid')).status,403);
 assert.equal((await f.req(emails[0],'email-code',{subject:rows[1].subject})).status,400);
 assert.equal((await f.req(emails[0],'email-code',{role:'admin'})).status,400);
 assert.equal(f.calls.length,5);
});
test('a linked identity, provider mismatch or rate limit is closed without affecting other aliases',async()=>{
 const f=fixture({registered:[rows[1].subject]});
 assert.equal((await f.req(emails[1])).status,403);
 assert.equal((await f.req(emails[2])).status,200);
 assert.deepEqual(f.calls,[emails[2]]);
 const bad=fixture({wrongSubject:true});
 assert.equal((await bad.req(emails[1],'verify-email',{otp:'123456'})).status,503);
 const limited=fixture({limited:true});
 assert.equal((await limited.req(emails[0])).status,429);
 assert.equal(limited.calls.length,0);
});
test('multi-account runtime cannot be created for production origin or mixed with a single identity',()=>{
 const base={baseUrl,transaction:async()=>{},limitLogin:async()=>true};
 assert.throws(()=>createFirstAccessStage({...base,origin:'https://auditar-sst-prod.fly.dev',qaBindings:rows}),/first_access_not_configured/);
 assert.throws(()=>createFirstAccessStage({...base,origin,qaBindings:rows,...rows[0]}),/first_access_not_configured/);
 assert.doesNotThrow(()=>createFirstAccessStage({...base,origin:'https://auditar-sst-prod.fly.dev',...rows[0]}));
});
test('QA page clearly says fictional homologation accounts, preserves production page and CSP',()=>{
 const get=qa=>{const headers={};let body;
 const page=loadFirstAccessPage(qa);
 page({method:'GET'},{setHeader:(k,v)=>headers[k]=v,end:b=>body=b.toString()});
 return {headers,body};};
 const qa=get(true),prod=get(false);
 assert.match(qa.body,/Primeiro acesso de homologação/);assert.match(qa.body,/conta fictícia/);
 assert.match(prod.body,/Primeiro acesso administrativo/);assert.doesNotMatch(prod.body,/conta fictícia/);
 assert.match(qa.headers['Content-Security-Policy'],/connect-src 'self'/);
 assert.equal(qa.headers['Content-Security-Policy'],prod.headers['Content-Security-Policy']);
 assert.ok(!qa.body.includes(emails[0]));assert.ok(!qa.body.includes(rows[0].emailDigest));
});

test('director first access only with QA gates; existing clients and CIPA retain priority; accept uses director-specific function',async()=>{
 const flags={FLY_APP_NAME:app,SST_ENVIRONMENT:'homologacao',SST_FIRST_ACCESS_STAGE:'true',SST_CLIENT_INVITE_QA:'true',SST_CIPA_MEMBER_INVITE_QA:'true',SST_ORIGINAL_FULL_PANEL_QA:'true',SST_DIRECTOR_INVITE_QA:'true'};
 assert.deepEqual(firstAccessConfiguration(flags,app),{clientInvites:true,cipaMemberInvites:true,directorInvites:true});
 for(const bad of [{...flags,SST_CLIENT_INVITE_QA:'false'},{...flags,SST_ORIGINAL_FULL_PANEL_QA:'false'},{...flags,FLY_APP_NAME:'auditar-sst-prod'}])assert.throws(()=>firstAccessConfiguration(bad,app),/first_access_not_configured/);
 const sub=rows[0].subject,seen=[];let client=false,cipa=false,missing=false;
 const handle=createFirstAccessStage({baseUrl,origin,clientInvites:true,cipaMemberInvites:true,directorInvites:true,limitLogin:async()=>true,
  transaction:async(s,fn)=>fn(async(sql,args)=>{seen.push({s,sql});let result;
   if(sql.includes('account_status'))result={registered:false};
   else if(sql.includes("'pending'")){
    const available=sql.includes('original_client')?client:sql.includes('cipa_member')?cipa:!missing&&!client&&!cipa;
    result={ok:true,available,name:'Diretor QA',subject:sub};
   }else if(sql.includes("'accept'")){assert.equal(s,sub);result={ok:true,accepted:true};}
   else throw Error('unexpected SQL');
   return {rows:[{result}]};
  }),fetcher:async()=>Response.json({success:true})});
 const go=()=>handle(new Request(origin+'/api/v1/auth/first-access/set-password',{method:'POST',headers:{'content-type':'application/json',origin},body:JSON.stringify({email:emails[0],otp:'123456',password:'synthetic-pass-123'})}));
 assert.deepEqual(await(await go()).json(),{ok:true,accepted:true});assert.ok(seen.at(-1).sql.includes('original_director_v1'));
 client=true;assert.equal((await go()).status,200);assert.ok(seen.at(-1).sql.includes('original_client_invite_v1'));
 client=false;cipa=true;assert.equal((await go()).status,200);assert.ok(seen.at(-1).sql.includes('cipa_member_invite_v1'));
 cipa=false;missing=true;assert.equal((await go()).status,403);
});
