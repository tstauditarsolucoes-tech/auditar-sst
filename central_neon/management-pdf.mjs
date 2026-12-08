// Single-page management report, built in memory, no third-party requests.
// Standard PDF WinAnsi fonts; Portuguese accents supported, unsupported glyphs replaced.
const datePattern=/^\d{4}-\d{2}-\d{2}$/;
function day(v){
 if(typeof v!=='string'||!datePattern.test(v))throw Error('invalid report date');
 const d=new Date(v+'T00:00:00Z');
 if(!Number.isFinite(d.valueOf())||d.toISOString().slice(0,10)!==v)throw Error('invalid report date');
 return v.slice(8,10)+'/'+v.slice(5,7)+'/'+v.slice(0,4);
}
function clean(v){
 return String(v).normalize('NFC').replace(/[\u0000-\u001f\u007f-\u009f]/g,' ').replace(/[–—]/g,'-').replace(/[‘’]/g,"'").replace(/[“”]/g,'"').replace(/[^\x20-\x7e\u00a0-\u00ff]/gu,'?').replace(/\s+/g,' ').trim();
}
function hex(v){return Buffer.from(clean(v),'latin1').toString('hex');}
function lines(v,width,max){
 let remainder=clean(v),out=[];
 while(remainder&&out.length<max){
  if(remainder.length<=width){out.push(remainder);break;}
  let split=remainder.lastIndexOf(' ',width);
  if(split<1)split=width;
  if(out.length===max-1){out.push(remainder.slice(0,width-3).trimEnd()+'...');break;}
  out.push(remainder.slice(0,split));remainder=remainder.slice(split).trimStart();
 }
 return out;
}
function count(v){
 if(!Number.isSafeInteger(v)||v<0)throw Error('invalid report indicator');
 return new Intl.NumberFormat('pt-BR').format(v);
}
export function createManagementPdf(report){
 if(report?.ok!==true||!['weekly','monthly'].includes(report.kind)||typeof report.companyName!=='string'||
  !report.companyName.trim()||report.currentOpenIsSnapshot!==true||report.timeZone!=='America/Fortaleza')throw Error('invalid report');
 const start=day(report.from),end=day(report.through);
 if(report.from>report.through)throw Error('invalid report period');
 const stamp=new Date(report.generatedAt);
 if(!Number.isFinite(stamp.valueOf()))throw Error('invalid generation date');
 const generated=new Intl.DateTimeFormat('pt-BR',{timeZone:'America/Fortaleza',dateStyle:'short',timeStyle:'short'}).format(stamp);
 const values=[
 ['Vistorias publicadas',count(report.totals?.publishedInspections)],
 ['Não conformidades registradas',count(report.totals?.findingsCreated)],
 ['Correções aprovadas',count(report.totals?.approvedCorrections)]
 ];
 const pending=count(report.totals?.currentOpen);
 const ops=[];
 const rect=(x,y,w,h,fill)=>ops.push(fill+' rg '+x+' '+y+' '+w+' '+h+' re f');
 const line=(x,y,w)=>ops.push('0.83 0.87 0.90 RG 0.6 w '+x+' '+y+' m '+(x+w)+' '+y+' l S');
 const text=(x,y,size,v,bold=false,color='0.12 0.19 0.26')=>ops.push('BT /'+(bold?'F2':'F1')+' '+size+' Tf '+color+' rg 1 0 0 1 '+x+' '+y+' Tm <'+hex(v)+'> Tj ET');
 rect(0,744,595,98,'0.08 0.22 0.32');
 text(40,806,12,'AUDITAR SST',true,'1 1 1');
 text(40,777,24,'Relatório gerencial '+(report.kind==='weekly'?'semanal':'mensal'),true,'1 1 1');
 text(40,720,10,'EMPRESA',true,'0.31 0.38 0.44');
 lines(report.companyName,43,4).forEach((v,i)=>text(40,700-i*15,12,v,true));
 text(40,628,12,'Período: '+start+' a '+end,true);
 text(40,606,10,'Emitido em '+generated+' (horário de Fortaleza)');
 line(40,590,515);
 text(40,566,14,'Resultados do período',true);
 values.forEach(([label,value],i)=>{
  const y=493-i*68;
  rect(40,y,515,56,'0.94 0.96 0.97');
  text(56,y+32,11,label);
  text(56,y+12,18,value,true);
 });
 line(40,342,515);
 text(40,319,14,'Posição atual das pendências',true);
 rect(40,244,515,57,'0.90 0.94 0.97');
 text(56,280,11,'Não conformidades abertas ou aguardando validação');
 text(56,255,18,pending,true);
 text(40,219,10,'Este indicador representa a situação na emissão, não o saldo histórico.');
 text(40,191,10,'Fonte: registros publicados e correções aprovadas no Auditar SST.');
 text(40,176,10,'O documento não substitui a vistoria nem comprova a eficácia das medidas.');
 line(40,65,515);
 text(40,45,9,'Auditar SST | Relatório de acompanhamento gerencial');
 text(520,45,9,'1 / 1');
 const stream=ops.join('\n')+'\n';
 const objects=[
 '<< /Type /Catalog /Pages 2 0 R >>',
 '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
 '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Resources << /Font << /F1 4 0 R /F2 5 0 R >> >> /Contents 6 0 R >>',
 '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>',
 '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold /Encoding /WinAnsiEncoding >>',
 '<< /Length '+Buffer.byteLength(stream,'ascii')+' >>\nstream\n'+stream+'endstream'
 ];
 let output='%PDF-1.4\n';const offsets=[0];
 objects.forEach((obj,i)=>{offsets.push(Buffer.byteLength(output,'ascii'));output+=(i+1)+' 0 obj\n'+obj+'\nendobj\n';});
 const startxref=Buffer.byteLength(output,'ascii');
 output+='xref\n0 '+offsets.length+'\n0000000000 65535 f \n';
 offsets.slice(1).forEach(n=>{output+=String(n).padStart(10,'0')+' 00000 n \n';});
 output+='trailer\n<< /Size '+offsets.length+' /Root 1 0 R >>\nstartxref\n'+startxref+'\n%%EOF\n';
 return Buffer.from(output,'ascii');
}
