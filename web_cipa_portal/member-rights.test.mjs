import test from 'node:test';import assert from 'node:assert/strict';
import {rightsFor,helpFor} from './public/member-rights.mjs';
const docs={verified:true,start:'2026-12-01',end:'2027-11-30',candidacy:'2026-10-01'};
test('only elected representation receives calculated protection',()=>{
 for(const role of ['vice','titularEmp','suplEmp']){
  const r=rightsFor(role,docs);assert.equal(r.elected,true);assert.deepEqual(r.protection,{start:'2026-10-01',end:'2028-11-30'});
 }
 for(const role of ['president','titularOrg','suplOrg','representative'])assert.equal(rightsFor(role,docs).protection,null);
});
test('no calculation without verified documentation, special cases or invalid dates',()=>{
 assert.equal(rightsFor('suplEmp').protection,null);
 assert.equal(rightsFor('vice',{...docs,verified:false}).protection,null);
 assert.equal(rightsFor('vice',{...docs,specialCase:true}).protection,null);
 assert.equal(rightsFor('vice',{...docs,candidacy:'2026-12-05'}).protection,null);
 assert.equal(rightsFor('vice',{...docs,end:'2027-02-30'}).mandate,null);
 assert.equal(rightsFor('unknown',docs),null);
});
test('help distinguishes titular absences and voluntary resignation',()=>{
 assert.match(helpFor('vice')[1][1],/mais de quatro/);
 assert.match(helpFor('suplEmp')[1][1],/refere-se ao titular/);
 assert.match(helpFor('vice')[0][1],/não é pedido de demissão/);
 assert.match(helpFor('titularOrg')[0][1],/não significa pedir demissão/);
});
