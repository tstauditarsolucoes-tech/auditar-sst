// Generate a deterministic, valid one-page PDF and matching QA approval fields.
// No network, no credentials, no customer data, no automatic send.
import {createHash} from 'node:crypto';
const sha=x=>createHash('sha256').update(x).digest('hex');
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const address=/^[a-z0-9.!#$%&'*+/=?^_`{|}~-]+@gmail\.com$/;
export function makeSyntheticReportPdf(){
 const body='BT /F1 20 Tf 54 740 Td (AUDITAR SST - HOMOLOGACAO) Tj /F1 12 Tf 0 -30 Td (Documento sintetico. Sem dados de clientes.) Tj 0 -20 Td (Teste controlado de anexo PDF.) Tj ET\n';
 const objs=['<< /Type /Catalog /Pages 2 0 R >>','<< /Type /Pages /Kids [3 0 R] /Count 1 >>','<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Resources << /Font << /F1 4 0 R >> >> /Contents 5 0 R >>','<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>','<< /Length '+Buffer.byteLength(body)+' >>\nstream\n'+body+'endstream'];
 let out='%PDF-1.4\n',offsets=[0];
 for(let i=0;i<objs.length;i++){offsets.push(Buffer.byteLength(out));out+=(i+1)+' 0 obj\n'+objs[i]+'\nendobj\n';}
 const xref=Buffer.byteLength(out);
 out+='xref\n0 '+offsets.length+'\n0000000000 65535 f \n';
 for(const x of offsets.slice(1))out+=String(x).padStart(10,'0')+' 00000 n \n';
 out+='trailer\n<< /Size '+offsets.length+' /Root 1 0 R >>\nstartxref\n'+xref+'\n%%EOF\n';
 return Buffer.from(out,'ascii');
}
export function prepareSyntheticReportMail({companyId,subject,sender}){
 if(!uuid.test(companyId??'')||typeof subject!=='string'||!subject.trim()||subject!==subject.trim()||subject.length>512||/[\x00-\x1f\x7f]/.test(subject))throw Error('Explicit QA company and actor required');
 if(typeof sender!=='string'||!address.test(sender)||sender!==sender.trim())throw Error('Explicit lowercase Gmail self-recipient required');
 const bytes=makeSyntheticReportPdf(),inspectionId='qa-email-synthetic-v1',fileName='Auditar_SST_Teste_QA.pdf',digest=sha(bytes);
 const requestId='report-'+sha(JSON.stringify([companyId,inspectionId,sender,'',fileName,digest]));
 return {bytes,payload:{companyId,inspectionId,requestId,to:sender,cc:'',fileName,pdfBase64:bytes.toString('base64')},
  approval:{SST_REPORT_MAIL_QA_COMPANY:companyId,SST_REPORT_MAIL_QA_SUBJECT:subject,SST_REPORT_MAIL_QA_REQUEST_ID:requestId,SST_REPORT_MAIL_QA_INSPECTION:inspectionId,SST_REPORT_MAIL_QA_TO:sender,SST_REPORT_MAIL_QA_CC:'',SST_REPORT_MAIL_QA_FILENAME:fileName,SST_REPORT_MAIL_QA_PDF_SHA256:digest}};
}
