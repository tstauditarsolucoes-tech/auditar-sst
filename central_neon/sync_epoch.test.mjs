import test from 'node:test';
import assert from 'node:assert/strict';
import {syncEpochGate,hasDuplicateChanges} from './sync_epoch.mjs';
const epoch='qa_epoch_20261207';
const company='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa';
const pull='/api/v1/companies/'+company+'/sync/pull';
const caps='/api/v1/sync/capabilities';
const gate=(url,syncEpoch=epoch,profile={registered:true,active:true,role:'tecnico'})=>syncEpochGate({
 method:'GET',url,syncEpoch,subject:'qa',
 transaction:async(subject,fn)=>fn(async()=>({rows:[{result:profile}]}))
});
test('missing config stops sync',async()=>assert.equal((await gate(pull,'')).status,503));
test('legacy and repeated epochs blocked',async()=>{
 for(const q of ['', '?epoch=old','?epoch='+epoch+'&epoch='+epoch])assert.equal((await gate(pull+q)).status,409)
});
test('correct epoch permits scoped endpoint',async()=>assert.equal(await gate(pull+'?epoch='+epoch),null));
test('capabilities require active staff',async()=>{
 assert.equal((await gate(caps,epoch,{registered:true,active:false,role:'tecnico'})).status,403);
 assert.equal((await gate(caps,epoch,{registered:true,active:true,role:'cliente'})).status,403);
 assert.equal((await gate(caps)).data.epoch,epoch);
});
test('unrelated module unaffected',async()=>assert.equal(await gate('/api/v1/me',''),null));
test('duplicate row IDs scoped by table',()=>{
 assert.equal(hasDuplicateChanges([{table:'workers',id:'a'},{table:'workers',id:'a'}]),true);
 assert.equal(hasDuplicateChanges([{table:'workers',id:'a'},{table:'inspections',id:'a'}]),false);
});
