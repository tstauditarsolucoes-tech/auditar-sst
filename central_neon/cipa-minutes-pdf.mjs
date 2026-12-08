// Multipage A4 export of the authorized, validated, privacy-filtered copy.
// Courier uses fixed glyph widths. Reject unsupported characters instead of
// silently altering the validated minutes. No external font or network call.
const cp1252=new Map([...Array.from("€‚ƒ„…†‡ˆ‰Š‹ŒŽ‘’“”•–—˜™š›œžŸ")].map((c,i)=>[c,[128,130,131,132,133,134,135,136,137,138,139,140,142,145,146,147,148,149,150,151,152,153,154,155,156,158,159][i]]));
function encode(s){
 return Buffer.from(Array.from(s.normalize('NFC'),c=>{
  const n=c.codePointAt(0);if(n>=32&&n<=126||n>=160&&n<=255)return n;
  if(cp1252.has(c))return cp1252.get(c);
  throw Error('unsupported_minutes_character');
 })).toString('hex');
}
function lines(value,max=80){
 if(typeof value!=='string')throw Error('invalid minutes text');
 const out=[];
 for(const original of value.replace(/\r\n?/g,'\n').replace(/\t/g,'    ').split('\n')){
  let s=original.normalize('NFC');
  encode(s);
  while(s.length>max){let n=s.lastIndexOf(' ',max);if(n<1)n=max;out.push(s.slice(0,n));s=s.slice(n);}
  out.push(s);
 }
 return out;
}
function stamp(s){const d=new Date(s);if(typeof s!=='string'||!Number.isFinite(d.valueOf()))throw Error('invalid date');return new Intl.DateTimeFormat('pt-BR',{timeZone:'America/Fortaleza',dateStyle:'short',timeStyle:'short'}).format(d);}
export function createCipaMinutesPdf(r){
 if(r?.ok!==true||r.certifiedSignature!==false||r.attendanceNotesOmitted!==true||
 !Number.isSafeInteger(r.revision)||r.revision<1||typeof r.content!=='string'||!r.content.trim()||r.content.length>20000||
 !Array.isArray(r.participants)||r.participants.length>200||!r.participants.length||
 !/^[a-f0-9]{64}$/.test(r.attendanceFingerprint??''))throw Error('invalid validated minutes');
 const body=[];
 const add=(s,bold=false)=>{for(const line of lines(s,bold?76:80))body.push({line,bold});};
 add('Empresa: '+r.companyName,true);add('Mandato: '+r.mandateTitle);add('Reunião: '+r.title,true);
 add('Início: '+stamp(r.startsAt)+' | Fim: '+stamp(r.endsAt));
 const format={in_person:'Presencial',online:'Online',hybrid:'Híbrida'}[r.format],kind={ordinary:'Ordinária',extraordinary:'Extraordinária'}[r.kind];
 if(!format||!kind)throw Error('invalid meeting');
 add('Modalidade: '+format+' | Tipo: '+kind);add('');
 add('ASSUNTOS E DELIBERAÇÕES',true);add(r.content);add('');
 add('REGISTRO DE PRESENÇA',true);
 for(const p of r.participants){
  const status={present:'Presente',absent:'Ausente',justified:'Falta justificada'}[p.status],part={in_person:'Presencial',online:'Online',none:'-'}[p.participation];
  if(!status||!part||typeof p.name!=='string'||typeof p.role!=='string')throw Error('invalid participant');
  add(p.name+' | '+p.role+' | '+status+' | '+part);
 }
 add('');add('VALIDAÇÃO',true);add('Responsável: '+r.validatedBy);add('Data: '+stamp(r.validatedAt)+' | Revisão: '+r.revision);
 add('SHA-256 da lista e reunião:');add(r.attendanceFingerprint);
 add('Cópia sem justificativas individuais de ausência.');add('Validação registrada no sistema; não é assinatura digital certificada.');
 if(!Array.isArray(r.signatures)||r.signatures.length>200||r.signatures.length!==r.participants.filter(p=>p.status==='present').length||r.signatureMethod!=='authenticated_explicit_acceptance'||!/^[a-f0-9]{64}$/.test(r.documentFingerprint??''))throw Error('invalid signature summary');
 add('');add('ACEITES INDIVIDUAIS DOS PRESENTES',true);
 add('Emitido em: '+stamp(r.exportedAt)+' (horário de Fortaleza)');
 add('Registrados: '+r.signatures.filter(s=>s.signed===true).length+' de '+r.signatures.length);
 for(const s of r.signatures){
  if(typeof s.memberName!=='string'||typeof s.role!=='string'||typeof s.signed!=='boolean'||(!s.signed&&s.signedAt!=null))throw Error('invalid signature');
  add(s.memberName+' | '+s.role+' | '+(s.signed?'Aceite registrado em '+stamp(s.signedAt):'Pendente'));
 }
 add('SHA-256 do conteúdo e da lista:');add(r.documentFingerprint);
 add('Aceite autenticado, sem certificado ICP-Brasil. Situação na emissão.');
 add('Não substitui outras formalidades de assinatura quando exigidas.');
 if(body.length>5000)throw Error('minutes too long');
 const pages=[];for(let i=0;i<body.length;i+=46)pages.push(body.slice(i,i+46));
 const objects=['<< /Type /Catalog /Pages 2 0 R >>','', '<< /Type /Font /Subtype /Type1 /BaseFont /Courier /Encoding /WinAnsiEncoding >>','<< /Type /Font /Subtype /Type1 /BaseFont /Courier-Bold /Encoding /WinAnsiEncoding >>'];
 const kids=[];
 pages.forEach((rows,index)=>{
  const pageId=objects.length+1,streamId=pageId+1;kids.push(pageId+' 0 R');
  const ops=['0.08 0.22 0.32 rg 0 764 595 78 re f'];
  const text=(x,y,size,s,bold=false,color='0.12 0.19 0.26')=>ops.push('BT /'+(bold?'F2':'F1')+' '+size+' Tf '+color+' rg 1 0 0 1 '+x+' '+y+' Tm <'+encode(s)+'> Tj ET');
  text(40,810,12,'AUDITAR SST | MINHA CIPA',true,'1 1 1');text(40,785,18,'Ata de reunião validada',true,'1 1 1');
  rows.forEach((row,i)=>text(40,738-i*14.5,10,row.line,row.bold));
  text(40,45,9,'Ata CIPA | revisão '+r.revision+' | '+(index+1)+' / '+pages.length);
  const stream=ops.join('\n')+'\n';
  objects.push('<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Resources << /Font << /F1 3 0 R /F2 4 0 R >> >> /Contents '+streamId+' 0 R >>','<< /Length '+Buffer.byteLength(stream,'ascii')+' >>\nstream\n'+stream+'endstream');
 });
 objects[1]='<< /Type /Pages /Kids ['+kids.join(' ')+'] /Count '+pages.length+' >>';
 let output='%PDF-1.4\n';const offsets=[0];objects.forEach((o,i)=>{offsets.push(Buffer.byteLength(output,'ascii'));output+=(i+1)+' 0 obj\n'+o+'\nendobj\n';});
 const startxref=Buffer.byteLength(output,'ascii');output+='xref\n0 '+offsets.length+'\n0000000000 65535 f \n';offsets.slice(1).forEach(n=>{output+=String(n).padStart(10,'0')+' 00000 n \n';});
 output+='trailer\n<< /Size '+offsets.length+' /Root 1 0 R >>\nstartxref\n'+startxref+'\n%%EOF\n';return Buffer.from(output,'ascii');
}
