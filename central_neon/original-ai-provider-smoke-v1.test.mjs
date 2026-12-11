import test from 'node:test';
import assert from 'node:assert/strict';
import {runOriginalAiProviderSmoke} from './original-ai-provider-smoke-v1.mjs';
import {aiOutputSchema_} from './original-ai-service-v2.mjs';
const env={SST_AI_REAL_QA_CONFIRM:'CONFIRMO DADOS FICTICIOS',GEMINI_API_KEY:'fake-only',AUDITAR_AI_MODEL:'gemini-3.5-flash-lite',AUDITAR_AI_FAST_MODEL:'gemini-3.5-flash'};
function sample(s){if(s.enum)return s.enum[0];if(s.type==='object')return Object.fromEntries((s.required??[]).map(k=>[k,sample(s.properties[k])]));if(s.type==='array')return [];if(['integer','number'].includes(s.type))return s.minimum??0;if(s.type==='boolean')return false;return 'QA synthetic';}
test('requires explicit confirmation and complete provider configuration before network',async()=>{
 let calls=0;const fetcher=async()=>{calls++;throw Error('no network');};
 assert.equal((await runOriginalAiProviderSmoke({env:{},fetcher})).code,'CONFIRMATION_REQUIRED');
 assert.equal((await runOriginalAiProviderSmoke({env:{...env,GEMINI_API_KEY:''},fetcher})).code,'CONFIGURATION_REQUIRED');
 assert.equal((await runOriginalAiProviderSmoke({env:{...env,AUDITAR_AI_MODEL:'bad/path'},fetcher})).code,'CONFIGURATION_REQUIRED');
 assert.equal(calls,0);
});
test('three original modes use only synthetic text, photo and PGR',async()=>{
 const modes=['dds_generate','checklist_photo','pgr_question'];let calls=0;
 const r=await runOriginalAiProviderSmoke({env,fetcher:async(url,opts)=>{
  assert.match(url,/^https:\/\/generativelanguage\.googleapis\.com\/v1beta\/models\/gemini-/);assert.equal(opts.headers['x-goog-api-key'],'fake-only');
  const mode=modes[calls++],body=JSON.parse(opts.body),parts=body.contents[0].parts;
  if(mode==='checklist_photo')assert.equal(parts[1].inlineData.mimeType,'image/png');
  if(mode==='pgr_question')assert.equal(Buffer.from(parts[1].inlineData.data,'base64').subarray(0,5).toString(),'%PDF-');
  return Response.json({candidates:[{content:{parts:[{text:JSON.stringify(sample(aiOutputSchema_(mode)))}]}}]});
 }});
 assert.equal(r.ok,true);assert.equal(r.calls,3);assert.deepEqual(r.results.map(x=>x.mode),modes);assert.ok(!JSON.stringify(r).includes('fake-only'));
});
test('provider failure stops the run without reporting provider text',async()=>{
 const r=await runOriginalAiProviderSmoke({env,fetcher:async()=>Response.json({error:{message:'DO_NOT_LOG'}},{status:403})});
 assert.equal(r.ok,false);assert.equal(r.results.length,1);assert.ok(!JSON.stringify(r).includes('DO_NOT_LOG'));assert.ok(r.calls<=4);
});
