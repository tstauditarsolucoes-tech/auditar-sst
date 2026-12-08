import test from 'node:test';
import assert from 'node:assert/strict';
import {createFindingActionRouter} from './finding-action-router.mjs';
const c='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa',f='bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb',op='cccccccc-cccc-4ccc-cccc-cccccccccccc',path='/api/v1/companies/'+c+'/findings/'+f+'/action';
const p={operationId:op,baseRevision:1,responsible:'Equipe manutenção',action:'Instalar proteção',dueDate:'2026-12-15',reason:'Definição técnica',confirmed:true};
test('action permission, read and save, conflict and scope',async()=>{
 let code=null,wrong=false;const calls=[];
 const h=createFindingActionRouter({verify:async()=> 'qa',transaction:async(s,fn)=>fn(async(sql,args)=>{
  calls.push(args);if(code)throw Object.assign(Error(),{code});
  return {rows:[{result:{ok:true,companyId:wrong?'other':c,findingId:f,revision:2,canEdit:true,history:[]}}]};
 })});
 const req=(method='GET',data,auth=true)=>new Request('https://qa.example'+path,{method,headers:{...(auth?{authorization:'Bearer qa.qa.qa'}:{}),...(data?{'content-type':'application/json'}:{})},...(data?{body:JSON.stringify(data)}:{})});
 assert.equal((await h(req('GET',null,false))).status,401);
 assert.equal((await h(req())).status,200);assert.equal(calls.at(-1)[2],'read');
 assert.equal((await h(req('PUT',{...p,confirmed:false}))).status,400);
 assert.equal((await h(req('PUT',p))).status,200);assert.deepEqual(JSON.parse(calls.at(-1)[3]),p);
 code='23514';assert.equal((await h(req('PUT',p))).status,409);
 code='42501';assert.equal((await h(req('PUT',p))).status,403);
 code=null;wrong=true;assert.equal((await h(req())).status,503);
});
