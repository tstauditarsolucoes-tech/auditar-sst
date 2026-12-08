import test from 'node:test';
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {createOperationalDraftRouter} from './operational-draft-router.mjs';
const c='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa',p='/api/v1/companies/'+c+'/operational-drafts/apr/qa-doc-1';
test('private drafts, exact snapshot, conflicts and no work authorization',async()=>{
 let denied=false,conflict=false,stored=null;
 const handle=createOperationalDraftRouter({verify:async t=>{if(t!=='qa.qa.qa')throw Error();return 'qa';},transaction:async(s,fn)=>fn(async(sql,args)=>{
  if(denied)throw Object.assign(Error(),{code:'42501'});
  const [company,kind,id,mode,base,raw]=args;
  assert.equal(company,c);assert.equal(s,'qa');
  if(mode==='save'&&!conflict){assert.equal(base,0);stored=raw;}
  return {rows:[{result:{ok:!conflict,code:conflict?'DRAFT_CONFLICT':undefined,kind,draftId:id,revision:stored?1:0,snapshot:stored,fingerprint:stored?createHash('sha256').update(stored).digest('hex'):null,status:'draft',authorizesWork:false}}]};
 })});
 const req=(path=p,method='GET',b,token='qa.qa.qa')=>new Request('https://qa.example'+path,{method,headers:{authorization:'Bearer '+token,...(b?{'content-type':'application/json'}:{})},...(b?{body:JSON.stringify(b)}:{})});
 const snapshot=JSON.stringify({version:1,id:'qa-doc-1',kind:'apr',companyId:c,items:[]});
 assert.equal((await handle(req())).status,200);
 const r=await handle(req(p,'PUT',{baseVersion:0,snapshot}));assert.equal(r.status,200);assert.equal((await r.json()).authorizesWork,false);
 conflict=true;assert.equal((await handle(req(p,'PUT',{baseVersion:0,snapshot}))).status,409);
 assert.equal((await handle(req(p,'PUT',{baseVersion:0,snapshot:'{}'}))).status,400);
 conflict=false;
 const incident=JSON.stringify({version:1,id:'qa-doc-1',kind:'incident',companyId:c,answers:{}});
 assert.equal((await handle(req(p.replace('/apr/','/incident/'),'PUT',{baseVersion:0,snapshot:incident}))).status,200);
 denied=true;assert.equal((await handle(req())).status,403);
 assert.equal((await handle(req(p,'GET',undefined,'bad.bad.bad'))).status,401);
});
