import test from 'node:test';
import assert from 'node:assert/strict';
import {createOriginalAiService,ORIGINAL_AI_MODES,aiSafetyInstructions_,aiUserPrompt_,aiOutputSchema_} from './original-ai-service-v2.mjs';
const photo='data:image/jpeg;base64,'+Buffer.from([255,216,...Array(24).fill(0),255,217]).toString('base64');
const pdf=Buffer.from('%PDF-1.4\n%%EOF');
const document='data:application/pdf;base64,'+pdf.toString('base64');
const response=(result)=>Response.json({candidates:[{content:{parts:[{text:JSON.stringify(result)}]}}]});
const config={enabled:true,apiKey:'synthetic-test',model:'gemini-3.5-flash-lite',fastModel:'gemini-3.5-flash',fallbackModels:['gemini-2.5-flash'],authorize:async()=>true,resolvePgr:async()=>pdf,sleep:async()=>{}};
function sample(s){
 if(s.enum)return s.enum[0];
 if(s.type==='object')return Object.fromEntries((s.required??[]).map(k=>[k,sample(s.properties[k])]));
 if(s.type==='array')return [];
 if(s.type==='integer'||s.type==='number')return s.minimum??0;
 if(s.type==='boolean')return false;
 return 'QA sintético';
}
for(const mode of ORIGINAL_AI_MODES)test('original mode: '+mode,async()=>{
 const payload={mode,companyId:'qa-company',driveFileId:'qa-file',companyName:'Empresa fictícia'};
 if(mode.endsWith('_photo'))payload.images=[photo];
 if(['employee_pdf_import','medical_pdf_import','training_document_import','report_template_import'].includes(mode))payload.document=document;
 const schema=aiOutputSchema_(mode),expected=sample(schema);let count=0;
 const run=createOriginalAiService({...config,fetcher:async(url,opts)=>{
   count++;assert.match(url,/^https:\/\/generativelanguage\.googleapis\.com\/v1beta\/models\/gemini-/);
   assert.equal(opts.redirect,'error');const body=JSON.parse(opts.body);
   assert.equal(body.contents[0].parts[0].text,aiSafetyInstructions_()+'\n\n'+aiUserPrompt_(mode,payload));
   assert.deepEqual(body.generationConfig.responseFormat.text.schema,schema);
   if(payload.images||payload.document||mode.startsWith('pgr_'))assert.equal(body.contents[0].parts.length,2);
   return response(expected);
 }});
 const res=await run(payload);assert.equal(res.ok,true,JSON.stringify(res));assert.equal(count,1);assert.equal(typeof res.result,'object');
});
test('disabled or unauthorized: no provider request',async()=>{
 let count=0;const fetcher=async()=>{count++;throw Error('must not run')};
 assert.equal((await createOriginalAiService({fetcher})({mode:'dds_generate'})).code,'AI_NOT_CONFIGURED');
 assert.equal((await createOriginalAiService({...config,authorize:async()=>false,fetcher})({mode:'dds_generate'})).code,'AI_FORBIDDEN');assert.equal(count,0);
});
test('PGR authorization: resolver receives company and file; no fallback to unscoped file',async()=>{
 let count=0;const run=createOriginalAiService({...config,resolvePgr:async x=>{assert.deepEqual(x,{companyId:'qa-company',fileId:'qa-file'});throw Error('private detail');},fetcher:async()=>{count++;throw Error()}});
 const r=await run({mode:'pgr_question',companyId:'qa-company',driveFileId:'qa-file'});assert.equal(r.ok,false);assert.ok(!JSON.stringify(r).includes('private detail'));assert.equal(count,0);
});
test('Checklist does not retry provider overload; deferred Ronda uses approved fallback',async()=>{
 let calls=[];const run=createOriginalAiService({...config,fetcher:async(url)=>{calls.push(url);if(calls.length===1)return Response.json({error:{message:'secret test'}},{status:503});return response({description:'QA',risk:'QA',recommendation:'QA'});}});
 const payload={mode:'checklist_photo',images:[photo]};const first=await run(payload);assert.equal(first.code,'AI_TEMPORARILY_UNAVAILABLE');assert.equal(calls.length,1);calls=[];
 const second=await run({...payload,rondaDeferred:true});assert.equal(second.ok,true);assert.equal(second.fallbackUsed,true);assert.equal(calls.length,2);assert.match(calls[1],/gemini-3.5-flash-lite/);
});
test('schema rejection uses original compatibility fallback without changing model',async()=>{
 let n=0;const run=createOriginalAiService({...config,fetcher:async(url,opts)=>{n++;const b=JSON.parse(opts.body);if(n===1)return Response.json({error:{message:'invalid argument'}},{status:400});assert.equal(b.generationConfig.responseFormat,undefined);assert.match(b.contents[0].parts[0].text,/Retorne SOMENTE/);return response({description:'QA'});}});
 const r=await run({mode:'checklist_photo',images:[photo]});assert.equal(r.ok,true);assert.equal(r.schemaFallbackUsed,true);assert.equal(n,2);
});
