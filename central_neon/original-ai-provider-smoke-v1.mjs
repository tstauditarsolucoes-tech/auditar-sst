// Real-provider smoke uses only the existing, server-owned synthetic fixtures.
// It never reads customer files, the database, or credentials from the repository.
import {pathToFileURL} from 'node:url';
import {createOriginalAiService,ORIGINAL_AI_MODES} from './original-ai-service-v2.mjs';
import {createOriginalAiSyntheticPolicy,syntheticAiPayload} from './original-ai-synthetic-policy-v1.mjs';
const company='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa',subject='qa-provider-only';
const modelId=/^gemini-[A-Za-z0-9_.-]+$/;
const initialModes=Object.freeze(['dds_generate','checklist_photo','pgr_question']);
export async function runOriginalAiProviderSmoke({env={},fetcher=globalThis.fetch,all=false,report=()=>{}}={}){
 if(env.SST_AI_REAL_QA_CONFIRM!=='CONFIRMO DADOS FICTICIOS')return {ok:false,code:'CONFIRMATION_REQUIRED',results:[]};
 const apiKey=typeof env.GEMINI_API_KEY==='string'?env.GEMINI_API_KEY.trim():'';
 const model=env.AUDITAR_AI_MODEL,fastModel=env.AUDITAR_AI_FAST_MODEL;
 const fallbackModels=String(env.AUDITAR_AI_FALLBACK_MODELS??'').split(',').map(x=>x.trim()).filter(Boolean);
 if(!apiKey||!modelId.test(model??'')||!modelId.test(fastModel??'')||fallbackModels.length>8||fallbackModels.some(x=>!modelId.test(x)))return {ok:false,code:'CONFIGURATION_REQUIRED',results:[]};
 // The original service substitutes this legacy photo model; require its explicit allowlist.
 if(fastModel==='gemini-3.5-flash-lite'&&![model,...fallbackModels].includes('gemini-3.5-flash'))return {ok:false,code:'PHOTO_MODEL_CONFIGURATION_REQUIRED',results:[]};
 const policy=createOriginalAiSyntheticPolicy({NEON_BRANCH_ID:'br-noisy-mode-bess53yc',SST_ENVIRONMENT:'homologacao',SST_AI_SYNTHETIC_QA:'true',SST_SYNC_QA_COMPANY:company,SST_AI_QA_SUBJECT:subject});
 const modes=all?ORIGINAL_AI_MODES:initialModes,results=[];
 let calls=0;
 const boundedFetch=async(url,options)=>{
  if(!/^https:\/\/generativelanguage\.googleapis\.com\/v1beta\/models\/gemini-[A-Za-z0-9_.-]+:generateContent$/.test(url)||options.method!=='POST'||options.redirect!=='error'||++calls>4*modes.length)throw Error('QA request boundary');
  return fetcher(url,options);
 };
 for(const mode of modes){
  const payload=syntheticAiPayload(company,mode);
  const run=createOriginalAiService({enabled:true,apiKey,model,fastModel,fallbackModels,maxRequests:4,timeoutMs:60000,fetcher:boundedFetch,authorize:p=>policy.approvePayload({subject,company,mode,payload:p}),resolvePgr:p=>policy.resolvePgr({subject,company:p.companyId,fileId:p.fileId})});
  let result;
  try{result=await run(payload);}catch{result={ok:false,code:'AI_TEMPORARILY_UNAVAILABLE'};}
  // Never output provider bodies, arbitrary exception text, credentials or fixture content.
  const row={mode,ok:result?.ok===true,code:result?.ok===true?'OK':(/^[A-Z][A-Z0-9_]{0,63}$/.test(result?.code??'')?result.code:'AI_REJECTED')};
  results.push(row);report(row);
  if(!row.ok)return {ok:false,code:'SMOKE_FAILED',results,calls};
 }
 return {ok:true,code:'OK',results,calls};
}
if(process.argv[1]&&import.meta.url===pathToFileURL(process.argv[1]).href){
 const result=await runOriginalAiProviderSmoke({env:process.env,all:process.argv.includes('--all'),report:row=>console.log(JSON.stringify(row))});
 console.log(JSON.stringify({ok:result.ok,code:result.code,completed:result.results.length,calls:result.calls??0}));
 if(!result.ok)process.exitCode=1;
}
