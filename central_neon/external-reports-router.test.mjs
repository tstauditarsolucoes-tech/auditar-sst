import test from 'node:test';
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {createExternalReportsRouter} from './external-reports-router.mjs';
const c='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa',id='bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb';
const base='/api/v1/companies/'+c+'/external-reports',filters='/api/v1/panels/client/companies/'+c+'/findings';
const pdf=Buffer.from('%PDF-1.4\nQA synthetic bytes\n%%EOF'),hash=createHash('sha256').update(pdf).digest('hex');
function fixture(){
 let denied=false,corrupt=false,calls=[];
 const h=createExternalReportsRouter({verify:async()=> 'qa',transaction:async(s,fn)=>fn(async(sql,args)=>{
  calls.push({sql,args});if(denied)throw Object.assign(Error(),{code:'42501'});
  return {rows:[{result:sql.includes('client_findings_filter')?{ok:true,companyId:c,items:[],counts:{immediate:2}}:args[2]==='list'?{ok:true,items:[]}:{ok:true,id,status:args[2]==='publish'?'published':'draft',...(args[2]==='file'?{base64:pdf.toString('base64'),sha256:corrupt?'0'.repeat(64):hash}:{})}}]};
 })});
 const req=(p,method='GET',data,auth=true)=>new Request('https://qa.example'+p,{method,headers:{...(auth?{authorization:'Bearer qa.qa.qa'}:{}),...(data?{'content-type':'application/json'}:{})},...(data?{body:JSON.stringify(data)}:{})});
 return {h,req,calls,deny:()=>denied=true,corrupt:()=>corrupt=true};
}
test('external PDF stays private with scoped upload and explicit publish route',async()=>{
 const f=fixture();
 assert.equal((await f.h(f.req(base,'GET',null,false))).status,401);
 assert.equal((await f.h(f.req(base+'/'+id,'PUT',{filename:'QA.pdf',base64:pdf.toString('base64')}))).status,200);
 assert.equal(f.calls.at(-1).args[2],'upload');
 assert.equal((await f.h(f.req(base+'/'+id+'/publish','POST',{confirmed:true}))).status,200);
 assert.equal(f.calls.at(-1).args[2],'publish');
 const r=await f.h(f.req(base+'/'+id+'/file'));
 assert.equal(r.status,200);assert.match(r.headers.get('content-disposition'),/^attachment/);assert.equal(r.headers.get('cache-control'),'private, no-store');assert.deepEqual(Buffer.from(await r.arrayBuffer()),pdf);
 f.corrupt();assert.equal((await f.h(f.req(base+'/'+id+'/file'))).status,503);
 f.deny();assert.equal((await f.h(f.req(base+'/'+id))).status,403);
});
test('priority and status filters preserve Portuguese report labels and bounded pagination',async()=>{
 const f=fixture();const r=await f.h(f.req(filters+'?classification=M%C3%A9dio&status=open&limit=20&offset=40'));
 assert.equal(r.status,200);assert.deepEqual(f.calls.at(-1).args,[c,'Médio','open',20,40]);assert.equal((await r.json()).counts.immediate,2);
 assert.equal((await f.h(f.req(filters+'?limit=201'))).status,400);
 assert.equal((await f.h(f.req(filters+'?classification=Alta&classification=M%C3%A9dia'))).status,400);
 f.deny();assert.equal((await f.h(f.req(filters))).status,403);
});

test('all external report routes deny unauthorized callers, including writes',async()=>{
 const f=fixture();f.deny();
 for(const [path,method,data] of [[base,'GET'],[base+'/'+id,'GET'],[base+'/'+id+'/file','GET'],[base+'/'+id,'PUT',{filename:'QA.pdf',base64:pdf.toString('base64')}],[base+'/'+id+'/publish','POST',{confirmed:true}]]){
  const r=await f.h(f.req(path,method,data));assert.equal(r.status,403);
  assert.deepEqual(await r.json(),{ok:false,error:'forbidden'});
 }
});
