import test from 'node:test';
import assert from 'node:assert/strict';
import {createPdfSuggestions} from './external-report-pdf-extract.mjs';
// Generate a minimal real PDF, with offsets and text operators, no customer data.
function pdf(){
 const stream='BT /F1 12 Tf 20 700 Td (Situacao: Andaime sem guarda-corpo.) Tj 0 -20 Td (Correcao: Instalar protecao.) Tj 0 -20 Td (Prioridade: Imediata) Tj ET';
 const objects=['<< /Type /Catalog /Pages 2 0 R >>','<< /Type /Pages /Kids [3 0 R] /Count 1 >>','<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Resources << /Font << /F1 4 0 R >> >> /Contents 5 0 R >>','<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>','<< /Length '+Buffer.byteLength(stream)+' >>\nstream\n'+stream+'\nendstream'];
 let data='%PDF-1.4\n';const offsets=[0];objects.forEach((obj,i)=>{offsets.push(Buffer.byteLength(data));data+=(i+1)+' 0 obj\n'+obj+'\nendobj\n';});
 const start=Buffer.byteLength(data);data+='xref\n0 6\n0000000000 65535 f \n'+offsets.slice(1).map(n=>String(n).padStart(10,'0')+' 00000 n \n').join('')+'trailer\n<< /Size 6 /Root 1 0 R >>\nstartxref\n'+start+'\n%%EOF\n';
 return Buffer.from(data);
}
test('worker reads real PDF text and rejects damaged bytes',{timeout:30000},async()=>{
 const extract=createPdfSuggestions(),r=await extract(pdf());
 assert.equal(r.suggestions.length,1);assert.equal(r.suggestions[0].classification,'Imediata');assert.equal(r.suggestions[0].sourcePage,1);
 assert.match(r.suggestions[0].description,/Andaime/);
 await assert.rejects(extract(Buffer.from('%PDF-1.4\ninvalid document\n%%EOF')));
});
