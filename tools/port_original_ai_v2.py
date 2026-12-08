#!/usr/bin/env python3
"""Port current original GS AI to an isolated Node QA service. Never deploy or call Gemini."""
import argparse, hashlib, re, zipfile
from pathlib import Path
from extract_original_ai_contract_v2 import repair, SOURCE_SHA256, MODES

def port(raw):
    if hashlib.sha256(raw).hexdigest()!=SOURCE_SHA256: raise ValueError('GS version mismatch')
    src=raw.decode('utf-8-sig').replace('\r\n','\n')
    start=src.index('function runAiAssistant_(')
    stop=src.index('function panelCompanyLogoDataUri_(',start)
    s=repair(src[start:stop]).strip()+'\n'
    assert 'Ãƒ' not in s and '\ufffd' not in s
    match=re.search(r"if \(\[(.*?)\]\.indexOf\(mode\) < 0\)",s)
    assert match and re.findall(r"'([^']+)'",match[1])==MODES
    assert not re.search(r'AIza[A-Za-z0-9_-]{20,}|sk-[A-Za-z0-9_-]{20,}',s)
    def sub(old,new):
        nonlocal s
        assert s.count(old)==1,old[:100]
        s=s.replace(old,new,1)
    sub('function runAiAssistant_(payload) {', '''async function runAiAssistant_(payload) {
  if (!payload || typeof payload !== 'object' || Array.isArray(payload)) return {ok:false,code:'AI_INVALID_REQUEST'};
  if (!enabled || !apiKey || !model || !fastModelConfigured) return {ok:false,code:'AI_NOT_CONFIGURED',message:'IA em homologação; configuração do provedor pendente.'};
  if (!(await authorize(payload))) return {ok:false,code:'AI_FORBIDDEN',message:'Acesso não autorizado.'};''')
    sub("  const props = PropertiesService.getScriptProperties();\n  const apiKey = String(props.getProperty('GEMINI_API_KEY') || '').trim();", "  const props = {getProperty: key => ({AUDITAR_AI_MODEL:model,AUDITAR_AI_FAST_MODEL:fastModelConfigured,AUDITAR_AI_FALLBACK_MODELS:fallbackModels.join(',')})[key]};")
    sub("const pgrBlob = authorizedPgrBlob_(payload.driveFileId, payload.companyId);\n      parts.push({inlineData: {mimeType: 'application/pdf', data: Utilities.base64Encode(pgrBlob.getBytes())}});", "const bytes = await resolvePgr({companyId:payload.companyId, fileId:payload.driveFileId});\n      if (!(bytes instanceof Uint8Array) || bytes.length>13500000 || Buffer.from(bytes.subarray(0,5)).toString()!=='%PDF-') throw Error('PGR indisponível');\n      parts.push({inlineData: {mimeType:'application/pdf',data:Buffer.from(bytes).toString('base64')}});")
    sub("const response = UrlFetchApp.fetch(endpoint, {\n          method: 'post',\n          contentType: 'application/json',\n          headers: {'x-goog-api-key': apiKey},\n          payload: JSON.stringify(body),\n          muteHttpExceptions: true\n        });\n\n        const status = response.getResponseCode();", "if (++requests > maxRequests || Date.now() >= deadline) return {ok:false,code:'AI_TEMPORARILY_UNAVAILABLE',message:'Limite da tentativa atingido; registro preservado.'};\n        const response = await fetcher(endpoint, {\n          method:'POST',headers:{'Content-Type':'application/json','x-goog-api-key':apiKey},\n          body:JSON.stringify(body),redirect:'error',signal:AbortSignal.timeout(Math.max(1,deadline-Date.now()))\n        });\n\n        const status = response.status;")
    sub("const raw = response.getContentText('UTF-8');","const raw = await response.text();\n        if(raw.length>2000000) return {ok:false,code:'AI_INVALID_RESPONSE'};")
    sub('  const requestStartedAt = Date.now();','  const requestStartedAt = Date.now();\n  const deadline = requestStartedAt + timeoutMs;\n  let requests = 0;')
    s=s.replace('Utilities.sleep(', 'await sleep(')
    s=s.replace('message: String(error)',"message: 'PGR indisponível ou sem autorização.'")
    s=s.replace("message: 'Falha ao consultar a IA: ' + String(error)","message: 'Falha ao consultar a IA.'")
    s=s.replace('message: lastApiMessage || ', 'message: ')
    s=re.sub(r'          console\.log\(JSON\.stringify\(\{.*?\}\)\);\n','',s,count=1,flags=re.S)
    sub('return value && list.indexOf(value) === index;', 'return allowedModels.has(value) && list.indexOf(value) === index;')
    sub('          return {\n            ok: true,\n            result: normalizedResult,',"          if(isPhotoMode && !String(normalizedResult.description||'').trim()) return {ok:false,code:'AI_INVALID_RESPONSE'};\n          return {\n            ok: true,\n            result: normalizedResult,")
    boundary=s.index('\nfunction aiGenerationConfig_(')
    head=s[:boundary]; helpers=s[boundary:]
    assert not re.search(r'PropertiesService|UrlFetchApp|Utilities\.|authorizedPgrBlob_',head)
    config='''// Extracted from supplied gs central.txt; source SHA-256: '''+hashlib.sha256(raw).hexdigest()+'''
// Original 16 modes, prompts, schemas, photo normalization and retry decisions.
// QA only: server must bind authentication, company authorization and private PGR resolver.
const GEMINI_API_BASE_URL='https://generativelanguage.googleapis.com/v1beta/models/';
export const ORIGINAL_AI_MODES=Object.freeze('''+repr(MODES)+''');
export function createOriginalAiService({enabled=false,apiKey='',model='',fastModel:fastModelConfigured='',fallbackModels=[],authorize=async()=>false,resolvePgr=async()=>{throw Error('PGR not configured')},fetcher=globalThis.fetch,sleep=ms=>new Promise(r=>setTimeout(r,ms)),maxRequests=4,timeoutMs=60000}={}){
  if(!Array.isArray(fallbackModels)||fallbackModels.length>8||!Number.isInteger(maxRequests)||maxRequests<1||maxRequests>10||!Number.isInteger(timeoutMs)||timeoutMs<1||timeoutMs>120000)throw Error('invalid AI configuration');
  const allowedModels=new Set([model,fastModelConfigured,...fallbackModels].filter(Boolean));
  if([...allowedModels].some(x=>typeof x!=='string'||!/^gemini-[A-Za-z0-9_.-]+$/.test(x)))throw Error('invalid model');
  if(typeof apiKey!=='string'||typeof authorize!=='function'||typeof resolvePgr!=='function'||typeof fetcher!=='function')throw Error('invalid AI configuration');
  apiKey=apiKey.trim();
'''
    return config+head+'\nreturn runAiAssistant_;\n}\n'+helpers+'\nexport {aiSafetyInstructions_,aiUserPrompt_,aiOutputSchema_,aiGenerationConfig_};\n'

if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('zip',type=Path);p.add_argument('output',type=Path);a=p.parse_args()
    with zipfile.ZipFile(a.zip) as z: raw=z.read('gs central.txt')
    a.output.write_text(port(raw),encoding='utf-8',newline='\n')
    print('SOURCE_SHA256',hashlib.sha256(raw).hexdigest())
    print('PORT_SHA256',hashlib.sha256(a.output.read_bytes()).hexdigest())
