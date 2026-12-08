import test from 'node:test';
import assert from 'node:assert/strict';
import {suggestFindings} from './external-report-suggestions.mjs';
import {createExternalReportsRouter} from './external-reports-router.mjs';
import {createHash} from 'node:crypto';
test('extracts report labels and preserves missing fields without inventing data',()=>{
 const r=suggestFindings([{page:1,text:'Situação: Andaime sem guarda-corpo. Risco: Queda. Correção: Instalar proteção. PRIORIDADE: IMEDIATA Situação: Extintor sem sinalização. Recomendação: Sinalizar. Prioridade: MÉDIO'},{page:2,text:'Problema: Máquina sem proteção. Risco: contato.'},{page:3,text:''}]);
 assert.equal(r.suggestions.length,3);assert.equal(r.suggestions[0].classification,'Imediata');
 assert.equal(r.suggestions[0].recommendation,'Instalar proteção.');assert.equal(r.suggestions[1].classification,'Média');
 assert.equal(r.suggestions[2].classification,null);assert.equal(r.suggestions[2].recommendation,'');assert.equal(r.suggestions[2].sourcePage,2);
 assert.equal(r.scannedOrEmptyPages,1);assert.equal(r.requiresReview,true);
 assert.equal(suggestFindings([{page:1,text:'Texto sem campos identificáveis.'}]).suggestions.length,0);
});
test('suggestion reads draft and private bytes only, checks authorization again, never publishes',async()=>{
 const c='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa',id='bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb',pdf=Buffer.from('%PDF-1.4\nQA bytes\n%%EOF'),sha256=createHash('sha256').update(pdf).digest('hex');
 let denied=false,changed=false,extractions=0;const modes=[];
 const h=createExternalReportsRouter({verify:async()=> 'qa',transaction:async(s,fn)=>fn(async(sql,args)=>{
  modes.push(args[2]);if(denied)throw Object.assign(Error(),{code:'42501'});
  return {rows:[{result:{ok:true,id,status:changed?'published':'draft',sha256,base64:pdf.toString('base64')}}]};
 }),extractPdf:async()=>{extractions++;return {ok:true,suggestions:[],requiresReview:true};}});
 const req=confirmed=>new Request('https://qa.example/api/v1/companies/'+c+'/external-reports/'+id+'/suggest',{method:'POST',headers:{authorization:'Bearer qa.qa.qa','content-type':'application/json'},body:JSON.stringify({confirmed})});
 assert.equal((await h(req(false))).status,400);assert.equal(modes.length,0);
 assert.equal((await h(req(true))).status,200);assert.deepEqual(modes,['read','file','read']);assert.equal(extractions,1);
 denied=true;assert.equal((await h(req(true))).status,403);assert.equal(extractions,1);
 denied=false;changed=true;assert.equal((await h(req(true))).status,409);assert.equal(extractions,1);
});
