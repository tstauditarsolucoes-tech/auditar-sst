import test from 'node:test';
import assert from 'node:assert/strict';
import {createSstDatabase,createLoginLimiter} from './native-infrastructure.mjs';
test('transaction sets local subject, commits, rolls back and releases',async()=>{
 const calls=[];
 const client={query:async(sql,args)=>{calls.push([sql,args]);return {rows:[{ok:true}]};},release:broken=>calls.push(['release',broken])};
 const {transaction}=createSstDatabase({connect:async()=>client});
 await transaction('qa',q=>q('SELECT 1'));
 assert.deepEqual(calls.map(x=>x[0]),['BEGIN','SET LOCAL ROLE auditar_sst_api',"SELECT set_config('auditar.subject',$1,true)","SET LOCAL statement_timeout = '15s'",'SELECT 1','COMMIT','release']);
 assert.deepEqual(calls[2][1],['qa']);
 calls.length=0;
 await assert.rejects(transaction('other',async()=>{throw Error('QA');}));
 assert.deepEqual(calls.slice(-2),[['ROLLBACK',undefined],['release',false]]);
});
test('limiter passes hashed identity only and fails closed without trusted IP',async()=>{
 let keys,subject,calls=0;
 const transaction=async(s,cb)=>{subject=s;return cb(async(_,args)=>{calls++;keys=args;return {rows:[{allowed:true}]};});};
 const secret='qa-only-secret-not-production-123456789';
 const req=new Request('https://central.example',{headers:{'x-forwarded-for':'1.2.3.4'}});
 const limit=createLoginLimiter({transaction,secret,trustedClientIp:()=> '192.0.2.5'});
 assert.equal(await limit({request:req,email:' QA@Example.com '}),true);
 assert.equal(subject,'');assert.ok(keys.every(k=>/^[a-f0-9]{64}$/.test(k)));
 const first=[...keys];
 await limit({request:req,email:'qa@example.com'});assert.deepEqual(keys,first);
 const blocked=createLoginLimiter({transaction,secret,trustedClientIp:()=>null});
 assert.equal(await blocked({request:req,email:'qa@example.com'}),false);assert.equal(calls,2);
});
