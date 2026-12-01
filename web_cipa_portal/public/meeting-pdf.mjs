// Deterministic, local PDF export for fictitious demo data only.
// Standard PDF fonts, WinAnsi glyphs and ASCII hex strings avoid PDF text injection.
const HEADER='MINHA CIPA | DEMONSTRACAO - NAO E ATA OFICIAL';
const WARNING='SEM ASSINATURA DIGITAL | SEM VALIDADE COMO ATA OFICIAL';
const special={'€':128,'‚':130,'ƒ':131,'„':132,'…':133,'†':134,'‡':135,'ˆ':136,'‰':137,'Š':138,'‹':139,'Œ':140,'Ž':142,'‘':145,'’':146,'“':147,'”':148,'•':149,'–':150,'—':151,'˜':152,'™':153,'š':154,'›':155,'œ':156,'ž':158,'Ÿ':159};
function hex(text){
 return Array.from(text.normalize('NFC'),ch=>{
  const code=ch.codePointAt(0);
  return (special[ch]??(code>=32&&code<=126||code>=160&&code<=255?code:63)).toString(16).padStart(2,'0');
 }).join('');
}
function lines(text,width=80){
 const result=[];
 for(const original of text.replace(/\r\n?/g,'\n').split('\n')){
  let row='';
  for(const word of original.replace(/[\t\u0000-\u001f]/g,' ').trim().split(/ +/)){
   if(!word)continue;
   const chars=Array.from(word);
   while(chars.length>width){
    if(row){result.push(row);row='';}
    result.push(chars.splice(0,width).join(''));
   }
   const part=chars.join('');
   if(row&&Array.from(row+' '+part).length>width){result.push(row);row='';}
   row+=(row?' ':'')+part;
  }
  result.push(row);
 }
 return result;
}
function line(text,x,y,size=10,font='F1'){
 return 'BT /'+font+' '+size+' Tf 1 0 0 1 '+x+' '+y+' Tm <'+hex(text)+'> Tj ET\n';
}
export function createDemoMinutePdf(body){
 if(typeof body!=='string'||body.length<20||body.length>30000||!body.startsWith('RASCUNHO DE DEMONSTRAÇÃO — NÃO É ATA OFICIAL'))throw Error('Somente minutas de demonstração podem ser exportadas.');
 const rows=lines(body),pages=[];
 for(let i=0;i<rows.length;i+=46)pages.push(rows.slice(i,i+46));
 const objects=['<< /Type /Catalog /Pages 2 0 R >>','','<< /Type /Font /Subtype /Type1 /BaseFont /Courier /Encoding /WinAnsiEncoding >>','<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold /Encoding /WinAnsiEncoding >>'];
 const kids=[];
 for(let i=0;i<pages.length;i++){
  const pageId=objects.length+1,streamId=pageId+1;kids.push(pageId+' 0 R');
  let stream='0.09 0.15 0.24 rg\n'+line(HEADER,48,797,13,'F2')+'0.14 0.43 0.28 RG 48 782 m 547 782 l S\n0 0 0 rg\n';
  pages[i].forEach((row,j)=>{stream+=line(row,48,759-j*14);});
  stream+='0.45 0.1 0.1 rg\n'+line(WARNING,48,74,10,'F2')+'0.3 0.3 0.3 rg\n'+line('Página '+(i+1)+' de '+pages.length,48,51,10);
  objects.push('<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Resources << /Font << /F1 3 0 R /F2 4 0 R >> >> /Contents '+streamId+' 0 R >>');
  objects.push('<< /Length '+stream.length+' >>\nstream\n'+stream+'endstream');
 }
 objects[1]='<< /Type /Pages /Count '+pages.length+' /Kids ['+kids.join(' ')+'] >>';
 let pdf='%PDF-1.4\n';const offsets=[0];
 objects.forEach((obj,i)=>{offsets.push(pdf.length);pdf+=(i+1)+' 0 obj\n'+obj+'\nendobj\n';});
 const xref=pdf.length;
 pdf+='xref\n0 '+offsets.length+'\n0000000000 65535 f \n'+offsets.slice(1).map(n=>String(n).padStart(10,'0')+' 00000 n \n').join('')+'trailer\n<< /Size '+offsets.length+' /Root 1 0 R >>\nstartxref\n'+xref+'\n%%EOF\n';
 return new TextEncoder().encode(pdf);
}
