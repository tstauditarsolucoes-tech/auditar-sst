// IA do app do técnico na Central nova (homologação do Fly). Usa a mesma fronteira
// de transporte do app (original-ai-router-v2) e o mesmo serviço do Gemini
// (original-ai-service-v2). Nada liga sozinho: precisa da chave, dos modelos, do
// orçamento diário reservado no banco (original_ai_reserve_v1) e da lista de
// análises que o responsável autorizou a enviar ao Google. Importações de PDF
// (funcionários, ASO, treinamentos, modelos) e PGR ficam fora desta lista.
import {createOriginalAiRouter} from '../central_neon/original-ai-router-v2.mjs';
import {createOriginalAiService} from '../central_neon/original-ai-service-v2.mjs';

const QA_APP='auditar-sst-qa';
const PATH=/^\/api\/v1\/companies\/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\/ai\/assistant$/;
export const ORIGINAL_AI_MAX_BODY=18050000;
// Análises de foto e texto feitas dentro do app.
export const APP_AI_MODES=Object.freeze(['checklist_photo','safety_observation_photo','report_conclusion','report_review_chat',
 'company_priorities','checklist_builder','dds_suggestions','dds_generate','prevention_suggestions']);
const MAX_REQUESTS=4;
const bounded=(s,max)=>typeof s==='string'&&/^[1-9]\d{0,3}$/.test(s)&&Number(s)<=max?Number(s):0;
const gemini=x=>typeof x==='string'&&/^gemini-[A-Za-z0-9_.-]+$/.test(x);

export const originalAiPath=path=>typeof path==='string'&&PATH.test(path);

export function originalAiConfiguration(env,app){
 const flag=env.SST_ORIGINAL_AI_QA;
 if(flag===undefined)return null;
 const fail=()=>{throw Error('original_ai_not_configured');};
 if(flag!=='true'||app!==QA_APP||env.FLY_APP_NAME!==QA_APP||env.SST_ENVIRONMENT!=='homologacao'||env.SST_IDENTITY_SYNC_STAGE!=='true')fail();
 const modes=(env.SST_AI_MODES_QA??'').split(',').map(x=>x.trim()).filter(Boolean);
 if(!modes.length||new Set(modes).size!==modes.length||modes.some(m=>!APP_AI_MODES.includes(m)))fail();
 const globalCap=bounded(env.SST_AI_DAILY_GLOBAL_BUDGET,1000),userCap=bounded(env.SST_AI_DAILY_USER_BUDGET,100);
 if(globalCap<MAX_REQUESTS||userCap<MAX_REQUESTS||userCap>globalCap)fail();
 const apiKey=typeof env.GEMINI_API_KEY==='string'?env.GEMINI_API_KEY.trim():'';
 const fallbackModels=(env.AUDITAR_AI_FALLBACK_MODELS??'').split(',').map(x=>x.trim()).filter(Boolean);
 // Without the key or valid models the server still starts; the route answers that AI is not ready.
 const ready=apiKey.length>0&&gemini(env.AUDITAR_AI_MODEL)&&gemini(env.AUDITAR_AI_FAST_MODEL)&&fallbackModels.every(gemini)&&fallbackModels.length<=8;
 return {ready,modes:new Set(modes),globalCap,userCap,apiKey,model:env.AUDITAR_AI_MODEL,fastModel:env.AUDITAR_AI_FAST_MODEL,fallbackModels};
}

export function createFlyOriginalAi({config,verify,transaction,origin,fetcher=globalThis.fetch}){
 if(!config||typeof verify!=='function'||typeof transaction!=='function'||typeof origin!=='string')throw TypeError('original AI configuration required');
 const service=config.ready?{enabled:true,apiKey:config.apiKey,model:config.model,fastModel:config.fastModel,
  fallbackModels:config.fallbackModels,fetcher,maxRequests:MAX_REQUESTS}:null;
 if(service){try{createOriginalAiService(service);}catch{throw Error('original_ai_not_configured');}}
 return createOriginalAiRouter({enabled:service!==null,verify,transaction,origin,maxBody:ORIGINAL_AI_MAX_BODY,
  // Owner's privacy decision: only the analyses on the authorized list leave for the provider.
  approvePayload:async({mode})=>config.modes.has(mode),
  // Shared, atomic daily budget in the database (per company account and global).
  allowRequest:async({subject,company})=>await transaction(subject,async q=>
   (await q('SELECT auditar_sst.original_ai_reserve_v1($1::uuid,$2::integer,$3::integer,$4::integer) AS allowed',
    [company,MAX_REQUESTS,config.globalCap,config.userCap])).rows[0]?.allowed===true),
  runOriginal:async({company,payload})=>createOriginalAiService({...service,
   authorize:async p=>p===payload&&p.companyId===company,
   resolvePgr:async()=>{throw Error('PGR not available here');}})(payload)});
}
