import test from 'node:test';
import assert from 'node:assert/strict';
import {once} from 'node:events';
import {createPortal,validateEndpoint,memberPayload,relay} from './server.mjs';
const endpoint='https://script.google.com/macros/s/fictitious_test/exec';
const token='x'.repeat(90);
test('endpoint and member action allowlist',()=>{
  assert.equal(validateEndpoint(endpoint).href,endpoint);
  assert.throws(()=>validateEndpoint('https://script.google.com.evil.test/macros/s/a/exec'));
  assert.throws(()=>memberPayload({action:'device_sync_pull',sessionToken:token}));
  assert.throws(()=>memberPayload({action:'cipa_member_admin_list',sessionToken:token}));
  assert.deepEqual(memberPayload({action:'cipa_member_dashboard',sessionToken:token,authToken:'ignore'}),{action:'cipa_member_dashboard',sessionToken:token});
  assert.throws(()=>memberPayload({action:'cipa_member_dashboard',sessionToken:'short'}));
});
test('only Google response redirect, no forwarding token on GET',async()=>{
  let n=0;
  const result=await relay(endpoint,{action:'cipa_member_dashboard',sessionToken:token},async(url,opt)=>{
    n++;
    if(n===1){assert.equal(opt.method,'POST');return new Response(null,{status:302,headers:{location:'https://script.googleusercontent.com/macros/echo?test=1'}});}
    assert.equal(opt.method,'GET');assert.equal(opt.body,undefined);return Response.json({ok:true});
  });
  assert.equal(result.ok,true);assert.equal(n,2);
  await assert.rejects(relay(endpoint,{},async()=>new Response(null,{status:302,headers:{location:'https://evil.test'}})),/INVALID_REDIRECT/);
});
async function withServer(config,fn){
  const s=createPortal(config);s.listen(0,'127.0.0.1');await once(s,'listening');
  try{await fn('http://127.0.0.1:'+s.address().port);}
  finally{await new Promise(resolve=>s.close(resolve));}
}
const origin='https://cipa.example.test';
const post=(url,data,o=origin)=>fetch(url+'/api/member',{method:'POST',headers:{origin:o,'Content-Type':'application/json'},body:JSON.stringify(data)});
test('unconfigured portal serves UI but fails closed',async()=>{
  await withServer({publicOrigin:origin},async url=>{
    const response=await fetch(url);
    assert.match(await response.text(),/Minha CIPA/);
    assert.equal(response.headers.get('cache-control'),'no-store');
    assert.match(response.headers.get('content-security-policy'),/frame-ancestors 'none'/);
    assert.equal((await (await fetch(url+'/api/status')).json()).configured,false);
    assert.equal((await post(url,{action:'cipa_member_begin',email:'test@example.test'})).status,503);
  });
});
test('real HTTP gateway rejects foreign origin and forwards only individual action',async()=>{
  let calls=0;
  await withServer({endpoint,publicOrigin:origin,fetcher:async(url,options)=>{
    calls++;assert.equal(url.href,endpoint);
    assert.deepEqual(JSON.parse(options.body),{action:'cipa_member_dashboard',sessionToken:token});
    return Response.json({ok:true,profile:{memberId:'test'}});
  }},async url=>{
    assert.equal((await post(url,{action:'cipa_member_dashboard',sessionToken:token},'https://other.test')).status,403);
    assert.equal((await post(url,{action:'cipa_member_admin_list',sessionToken:token})).status,400);
    assert.equal(calls,0);
    const r=await post(url,{action:'cipa_member_dashboard',sessionToken:token,authToken:'discard'});
    assert.equal((await r.json()).profile.memberId,'test');
    assert.equal(calls,1);
  });
});
