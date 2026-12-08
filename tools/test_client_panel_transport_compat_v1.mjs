import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import vm from 'node:vm';
const source=readFileSync(new URL('../feature_sources/client_panel_transport_compat_v1.js',import.meta.url),'utf8');
function setup(fetcher,{fastTimeout=false}={}){
 const window={},timers=new Set(),calls=[];
 const context=vm.createContext({window,AbortController,
  fetch:async(...args)=>{calls.push(args);return fetcher(...args);},
  setTimeout(fn,ms){assert.equal(ms,120000);const handle=setTimeout(fn,fastTimeout?10:ms);timers.add(handle);return handle;},
  clearTimeout(handle){timers.delete(handle);clearTimeout(handle);}
 });
 vm.runInContext(source,context);
 const transport=window.AuditarTransport;
 const run=async(method,args)=>{
  const results=[];
  await transport.call(method,args,data=>results.push({ok:true,data}),message=>results.push({ok:false,message}));
  assert.equal(results.length,1);assert.equal(timers.size,0);
  return results[0];
 };
 return {run,calls,transport,timers};
}
test('preserves original login shape and callback, never sends bearer for login',async()=>{
 const h=setup(async()=>Response.json({ok:true,token:'session'}));
 assert.equal((await h.run('agUnifiedLogin',['qa@example.com','password'])).ok,true);
 const [path,opts]=h.calls[0];assert.equal(path,'/api/legacy');
 assert.equal(opts.method,'POST');assert.equal(opts.credentials,'same-origin');assert.equal(opts.cache,'no-store');
 assert.equal(opts.redirect,'error');assert.equal(opts.headers.Authorization,undefined);
 assert.deepEqual(JSON.parse(opts.body),{method:'agUnifiedLogin',args:['qa@example.com','password']});
});
test('keeps existing authenticated calls and argument order, including application-level errors',async()=>{
 const h=setup(async()=>Response.json({ok:false,message:'Operação não permitida'}));
 const result=await h.run('clientPortalSubmitEvidence',['qa-token','company','finding','note','data:image/jpeg;base64,QA']);
 assert.equal(result.ok,true);assert.equal(result.data.ok,false);
 const opts=h.calls[0][1];assert.equal(opts.headers.Authorization,'Bearer qa-token');
 assert.deepEqual(JSON.parse(opts.body),{method:'clientPortalSubmitEvidence',args:['company','finding','note','data:image/jpeg;base64,QA']});
 assert.equal(h.calls.length,1);
});
test('maps failed and malformed responses without exposing raw HTML',async()=>{
 const h=setup(async()=>new Response('<html>internal</html>',{status:503}));
 assert.match((await h.run('clientPortalData',['qa'])).message,/indisponível/);
 const invalid=setup(async()=>new Response('not json',{status:200}));
 assert.match((await invalid.run('clientPortalData',['qa'])).message,/resposta inválida/);
 const forbidden=setup(async()=>Response.json({message:'Permissão não liberada'},{status:403}));
 assert.equal((await forbidden.run('clientPortalData',['qa'])).message,'Permissão não liberada');
});
test('invalid request and disconnected network have one callback and no retry',async()=>{
 const h=setup(async()=>{throw new TypeError('private network error');});
 assert.equal((await h.run('',[])).message,'Solicitação inválida.');
 assert.equal((await h.run('clientPortalData',null)).message,'Solicitação inválida.');
 assert.equal(h.calls.length,0);
 assert.match((await h.run('clientPortalData',['qa'])).message,/Confira a conexão/);
 assert.equal(h.calls.length,1);
});
test('timeout aborts request and explicitly warns about possibly committed write',async()=>{
 const h=setup(async(path,opts)=>new Promise((resolve,reject)=>opts.signal.addEventListener('abort',()=>reject(Error('aborted')),{once:true})),{fastTimeout:true});
 const result=await h.run('clientPortalSubmitEvidence',['qa','company','finding','note']);
 assert.match(result.message,/Confira se a operação foi concluída/);
 assert.equal(h.calls.length,1);assert.equal(h.calls[0][1].signal.aborted,true);
});
test('timeout also covers response body; exceptions in success do not trigger duplicate fail',async()=>{
 const h=setup(async(path,opts)=>({ok:true,json:()=>new Promise((resolve,reject)=>opts.signal.addEventListener('abort',()=>reject(Error('aborted')),{once:true}))}),{fastTimeout:true});
 assert.match((await h.run('clientPortalReportPdf',['qa','company','report'])).message,/Confira se a operação foi concluída/);
 const normal=setup(async()=>Response.json({ok:true}));let failures=0;
 await assert.rejects(normal.transport.call('clientPortalData',['qa'],()=>{throw Error('UI failure');},()=>failures++),/UI failure/);
 assert.equal(failures,0);assert.equal(normal.timers.size,0);
});
