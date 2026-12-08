// Port of the original runAiAssistant_ Gemini request to Node fetch.
// No automatic activation, provider change, fallback to a different provider,
// or logging of payloads, images, secrets or upstream error bodies.
import {aiSafetyInstructions_,aiUserPrompt_,aiOutputSchema_,extractGeminiText_} from './original-ai-contract-v1.mjs';
const photoModes=new Set(['checklist_photo','safety_observation_photo']);
const supported=new Set([...photoModes,'report_conclusion','company_priorities','training_management']);
const invalid=(message,code='AI_INVALID_REQUEST')=>({ok:false,code,message});
export function createOriginalAiService({enabled=false,apiKey='',model='',fetcher=globalThis.fetch}={}){
 const configured=enabled===true&&typeof apiKey==='string'&&apiKey.trim().length>0&&typeof model==='string'&&/^[A-Za-z0-9_.-]{1,100}$/.test(model)&&typeof fetcher==='function';
 return async function runAiAssistant(payload){
  if(!configured)return invalid('Assistente IA ainda não configurado na nova Central.','AI_NOT_CONFIGURED');
  if(!payload||typeof payload!=='object'||Array.isArray(payload)||!supported.has(payload.mode))return invalid('Tipo de análise de IA inválido ou ainda não homologado.');
  const mode=payload.mode,images=payload.images??[];
  if(!Array.isArray(images)||images.length>4||(!photoModes.has(mode)&&images.length)||photoModes.has(mode)&&!images.length||images.some(x=>typeof x!=='string')||images.reduce((n,x)=>n+x.length,0)>14000000||payload.document)return invalid('Fotos ou documento inválidos para esta análise.');
  // Preserve the original instructions/schema and the actual payload fields.
  const safePayload={...payload,images:[]};
  let prompt;
  try{prompt=aiSafetyInstructions_()+'\n\n'+aiUserPrompt_(mode,safePayload);}catch{return invalid('Dados da análise inválidos.');}
  if(prompt.length>300000)return invalid('Dados da análise acima do limite.');
  const parts=[{text:prompt}];
  for(const image of images){
   const match=/^data:(image\/(?:jpeg|png|webp));base64,([A-Za-z0-9+/]+={0,2})$/.exec(image);
   if(!match||match[2].length%4!==0)return invalid('Formato de foto inválido.');
   const bytes=Buffer.from(match[2],'base64');
   const mime=match[1];
   const valid=mime==='image/jpeg'?bytes.length>=4&&bytes[0]===255&&bytes[1]===216&&bytes.at(-2)===255&&bytes.at(-1)===217:
    mime==='image/png'?bytes.length>=8&&bytes.subarray(0,8).equals(Buffer.from([137,80,78,71,13,10,26,10])):
    bytes.length>=12&&bytes.toString('ascii',0,4)==='RIFF'&&bytes.toString('ascii',8,12)==='WEBP';
   if(!valid)return invalid('Conteúdo da fotografia inválido.');
   parts.push({inlineData:{mimeType:mime,data:match[2]}});
  }
  const schema=aiOutputSchema_(mode);
  const body={contents:[{role:'user',parts}],generationConfig:{
   maxOutputTokens:mode==='training_management'?3200:mode==='report_conclusion'?1400:1700,
   responseMimeType:'application/json',responseSchema:schema}};
  try{
   const response=await fetcher('https://generativelanguage.googleapis.com/v1beta/models/'+encodeURIComponent(model)+':generateContent',{
    method:'POST',headers:{'Content-Type':'application/json','x-goog-api-key':apiKey.trim()},
    body:JSON.stringify(body),redirect:'error',signal:AbortSignal.timeout(45000)});
   if(response.status===429)return invalid('A cota da IA foi atingida. Tente novamente mais tarde.','AI_RATE_LIMIT');
   if(!response.ok)return invalid('A IA não está disponível no momento.','AI_PROVIDER_ERROR');
   const raw=await response.text();
   if(raw.length>2000000)return invalid('Resposta da IA acima do limite.','AI_INVALID_RESPONSE');
   const result=JSON.parse(extractGeminiText_(JSON.parse(raw)));
   if(!validResult(result,schema))return invalid('Não foi possível interpretar a análise da IA.','AI_INVALID_RESPONSE');
   return {ok:true,result,model};
  }catch{return invalid('Falha ao consultar a IA.','AI_PROVIDER_ERROR');}
 };
}
function validResult(value,schema){
 if(schema.enum&&!schema.enum.includes(value))return false;
 if(schema.type==='string')return typeof value==='string';
 if(schema.type==='integer')return Number.isSafeInteger(value)&&(schema.minimum===undefined||value>=schema.minimum)&&(schema.maximum===undefined||value<=schema.maximum);
 if(schema.type==='array')return Array.isArray(value)&&value.length<=10000&&value.every(x=>validResult(x,schema.items));
 if(schema.type==='object')return value!==null&&typeof value==='object'&&!Array.isArray(value)&&schema.required.every(k=>Object.hasOwn(value,k))&&Object.keys(value).every(k=>Object.hasOwn(schema.properties,k)&&validResult(value[k],schema.properties[k]));
 return false;
}
