// Host-owned synthetic fixture policy. Never approve arbitrary customer
// payloads, including images, medical reports, worker lists or PGRs.
// Separate real-data privacy/retention review is required before production.
import {ORIGINAL_AI_MODES} from './original-ai-service-v2.mjs';
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const png='data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aGLsAAAAASUVORK5CYII=';
// Minimal, valid, synthetic one-page PDF, not a real PGR.
function fixturePdf(){
 const objects=['<< /Type /Catalog /Pages 2 0 R >>','<< /Type /Pages /Kids [3 0 R] /Count 1 >>','<< /Type /Page /Parent 2 0 R /MediaBox [0 0 200 200] /Resources << /Font << /F1 5 0 R >> >> /Contents 4 0 R >>'];
 const stream='BT /F1 12 Tf 20 100 Td (QA synthetic only) Tj ET\n';
 objects.push('<< /Length '+Buffer.byteLength(stream)+' >>\nstream\n'+stream+'endstream','<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>');
 let body='%PDF-1.4\n';const offsets=[0];
 for(let i=0;i<objects.length;i++){offsets.push(Buffer.byteLength(body));body+=(i+1)+' 0 obj\n'+objects[i]+'\nendobj\n';}
 const start=Buffer.byteLength(body);
 body+='xref\n0 '+offsets.length+'\n0000000000 65535 f \n'+offsets.slice(1).map(x=>String(x).padStart(10,'0')+' 00000 n \n').join('')+'trailer\n<< /Size '+offsets.length+' /Root 1 0 R >>\nstartxref\n'+start+'\n%%EOF\n';
 return Buffer.from(body);
}
const docModes=new Set(['report_template_import','employee_pdf_import','medical_pdf_import','training_document_import']);
export function syntheticAiPayload(company,mode){
 if(!uuid.test(company??'')||!ORIGINAL_AI_MODES.includes(mode))throw Error('invalid fixture');
 return {companyId:company,mode,companyName:'Empresa fictícia QA',
  ...(mode.endsWith('_photo')?{images:[png]}:{}),
  ...(docModes.has(mode)?{document:'data:application/pdf;base64,'+fixturePdf().toString('base64')}:{}),
  ...(mode.startsWith('pgr_')?{driveFileId:'qa-synthetic-pgr-v1'}:{})};
}
function exact(a,b){
 if(a===b)return true;
 if(a===null||b===null||typeof a!=='object'||typeof b!=='object'||Array.isArray(a)!==Array.isArray(b))return false;
 const x=Object.keys(a),y=Object.keys(b);
 return x.length===y.length&&x.every(k=>Object.hasOwn(b,k)&&exact(a[k],b[k]));
}
export function createOriginalAiSyntheticPolicy(env={}){
 const company=env.SST_SYNC_QA_COMPANY,subject=env.SST_AI_QA_SUBJECT;
 const enabled=env.NEON_BRANCH_ID==='br-noisy-mode-bess53yc'&&env.SST_ENVIRONMENT==='homologacao'&&env.SST_AI_SYNTHETIC_QA==='true'&&uuid.test(company??'')&&typeof subject==='string'&&subject.length>0&&subject.length<=512;
 if(!enabled)return null;
 return {
  approvePayload:async q=>q?.company===company&&q.subject===subject&&ORIGINAL_AI_MODES.includes(q.mode)&&exact(q.payload,syntheticAiPayload(company,q.mode)),
  resolvePgr:async q=>{
   if(q?.subject!==subject||q.company!==company||q.fileId!=='qa-synthetic-pgr-v1')throw Error('PGR unavailable');
   return fixturePdf();
  }
 };
}
