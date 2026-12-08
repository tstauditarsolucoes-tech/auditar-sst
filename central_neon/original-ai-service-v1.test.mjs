import test from 'node:test';
import assert from 'node:assert/strict';
import {createOriginalAiService} from './original-ai-service-v1.mjs';
import {aiSafetyInstructions_,aiUserPrompt_,aiOutputSchema_} from './original-ai-contract-v1.mjs';
const jpeg='data:image/jpeg;base64,/9j/2Q==';
function example(s){
 if(s.enum)return s.enum[0];
 if(s.type==='string')return 'QA';
 if(s.type==='integer')return s.minimum??0;
 if(s.type==='array')return [];
 if(s.type==='object')return Object.fromEntries(s.required.map(k=>[k,example(s.properties[k])]));
}
test('original instructions, schema and image passed without provider or prompt substitution',async()=>{
 for(const mode of ['checklist_photo','safety_observation_photo','report_conclusion','company_priorities','training_management']){
  const payload={mode,technicianContext:'QA fictício',images:mode.endsWith('_photo')?[jpeg]:[]};
  const schema=aiOutputSchema_(mode), result=example(schema);
  let calls=0;
  const run=createOriginalAiService({enabled:true,apiKey:'fake-test-key',model:'original-model',fetcher:async(url,opts)=>{
   calls++;
   assert.equal(url,'https://generativelanguage.googleapis.com/v1beta/models/original-model:generateContent');
   assert.equal(opts.redirect,'error');assert.equal(opts.headers['x-goog-api-key'],'fake-test-key');
   const b=JSON.parse(opts.body);
   assert.equal(b.contents[0].parts[0].text,aiSafetyInstructions_()+'\n\n'+aiUserPrompt_(mode,payload));
   assert.deepEqual(b.generationConfig.responseSchema,schema);
   if(payload.images.length)assert.deepEqual(b.contents[0].parts[1],{inlineData:{mimeType:'image/jpeg',data:'/9j/2Q=='}});
   return Response.json({candidates:[{content:{parts:[{text:JSON.stringify(result)}]}}]});
  }});
  assert.deepEqual(await run(payload),{ok:true,result,model:'original-model'});assert.equal(calls,1);
 }
});
test('disabled, missing credentials, invalid images, excluded modes and bounded errors',async()=>{
 let calls=0;
 const fetcher=async()=>{calls++;return Response.json({error:{message:'DO NOT expose'}},{status:429});};
 const payload={mode:'checklist_photo',images:[jpeg]};
 assert.equal((await createOriginalAiService({fetcher})(payload)).code,'AI_NOT_CONFIGURED');
 const run=createOriginalAiService({enabled:true,apiKey:'fake',model:'original',fetcher});
 for(const p of [{...payload,images:[]},{...payload,images:['data:image/png;base64,YQ==']},{...payload,images:Array(5).fill(jpeg)},{mode:'medical_pdf_import',document:'data:application/pdf;base64,YQ=='},{mode:'ronda_text'}])
  assert.equal((await run(p)).ok,false);
 assert.equal(calls,0);
 const r=await run(payload);assert.equal(r.code,'AI_RATE_LIMIT');assert.equal(calls,1);assert.ok(!JSON.stringify(r).includes('DO NOT expose'));
 const malformed=createOriginalAiService({enabled:true,apiKey:'fake',model:'original',fetcher:async()=>Response.json({candidates:[{content:{parts:[{text:'{}'}]}}]})});
 assert.equal((await malformed(payload)).code,'AI_INVALID_RESPONSE');
});
