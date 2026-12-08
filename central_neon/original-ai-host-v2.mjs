// Bind original GS service to the current central. No automatic provider activation.
// A private PGR resolver and reviewed server policy must be supplied by the host.
import {createOriginalAiService,ORIGINAL_AI_MODES} from './original-ai-service-v2.mjs';
const origin='https://br-noisy-mode-bess53yc-auditarsst.compute.c-9.us-east-2.aws.neon.tech';
const bounded=(s,max)=>typeof s==='string'&&/^[1-9]\d{0,3}$/.test(s)&&Number(s)<=max?Number(s):0;
export function createOriginalAiHost({env,transaction,approvePayload,resolvePgr,fetcher=globalThis.fetch}={}){
 const globalCap=bounded(env?.SST_AI_DAILY_GLOBAL_BUDGET,1000),userCap=bounded(env?.SST_AI_DAILY_USER_BUDGET,100);
 const maxRequests=4;
 if(env?.NEON_BRANCH_ID!=='br-noisy-mode-bess53yc'||env?.SST_ENVIRONMENT!=='homologacao'||env?.SST_ORIGINAL_AI_QA!=='true'||
    globalCap<maxRequests||userCap<maxRequests||userCap>globalCap||
    typeof transaction!=='function'||typeof approvePayload!=='function'||typeof resolvePgr!=='function'||
    !env.GEMINI_API_KEY?.trim()||!env.AUDITAR_AI_MODEL||!env.AUDITAR_AI_FAST_MODEL)return null;
 const config={enabled:true,apiKey:env.GEMINI_API_KEY,model:env.AUDITAR_AI_MODEL,fastModel:env.AUDITAR_AI_FAST_MODEL,
  fallbackModels:(env.AUDITAR_AI_FALLBACK_MODELS??'').split(',').map(x=>x.trim()).filter(Boolean),fetcher,maxRequests};
 // Validate static provider configuration now, not after reserving budget.
 try{createOriginalAiService(config);}catch{return null;}
 return {origin,
  approvePayload:async(scope)=>ORIGINAL_AI_MODES.includes(scope.mode)&&await approvePayload(scope)===true,
  allowRequest:async({subject,company})=>await transaction(subject,async q=>
    (await q('SELECT auditar_sst.original_ai_reserve_v1($1::uuid,$2::integer,$3::integer,$4::integer) AS allowed',[company,maxRequests,globalCap,userCap])).rows[0]?.allowed===true),
  runOriginal:async({subject,company,payload})=>{
   // Route already verified the token and company membership. Keep provider and
   // document resolution scoped to the same authenticated request.
   const run=createOriginalAiService({...config,authorize:async p=>p===payload&&p.companyId===company,
     resolvePgr:async p=>{
       if(p.companyId!==company)throw Error('scope mismatch');
       return resolvePgr({subject,company,fileId:p.fileId});
     }});
   return run(payload);
  }
 };
}
