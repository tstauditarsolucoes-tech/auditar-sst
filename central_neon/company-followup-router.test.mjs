import test from 'node:test';
import assert from 'node:assert/strict';
import {createCompanyFollowupRouter} from './company-followup-router.mjs';
const c='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa',path='/api/v1/companies/'+c+'/followup';
test('combined filters, bounded pages, authorization and exact company response',async()=>{
 let denied=false,wrong=false;const calls=[];
 const h=createCompanyFollowupRouter({verify:async()=> 'qa',transaction:async(s,fn)=>fn(async(sql,args)=>{
  calls.push(args);if(denied)throw Object.assign(Error(),{code:'42501'});
  return {rows:[{result:{ok:true,protocol:'company-followup-v1',companyId:wrong?'other':c,total:1,items:[{title:'QA'}],summary:null}}]};
 })});
 const req=(suffix='',method='GET',auth=true)=>new Request('https://qa.example'+path+suffix,{method,headers:auth?{authorization:'Bearer qa.qa.qa'}:{}});
 assert.equal((await h(req('','GET',false))).status,401);
 assert.equal((await h(req('','POST'))).status,405);
 const r=await h(req('?classification=M%C3%A9dia&site=Obra%20A&status=overdue&source=external_report&from=2026-12-01&to=2026-12-08&limit=20&offset=40'));
 assert.equal(r.status,200);assert.deepEqual(JSON.parse(calls[0][1]),{classification:'Média',site:'Obra A',status:'overdue',source:'external_report',from:'2026-12-01',to:'2026-12-08',limit:20,offset:40});
 assert.equal((await r.json()).summary,null);
 for(const s of ['?limit=201','?offset=-1','?site=A&site=B','?status=invalid','?from=bad','?unknown=1'])assert.equal((await h(req(s))).status,400);
 wrong=true;assert.equal((await h(req())).status,503);wrong=false;
 denied=true;assert.equal((await h(req())).status,403);
});
