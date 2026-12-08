import test from 'node:test';
import assert from 'node:assert/strict';
import {createCipaMinutesPdf} from './cipa-minutes-pdf.mjs';
const doc={ok:true,certifiedSignature:false,attendanceNotesOmitted:true,companyName:'Empresa de Teste',mandateTitle:'2026/2027',title:'Reunião ordinária',startsAt:'2026-12-08T09:00:00-03:00',endsAt:'2026-12-08T10:00:00-03:00',format:'online',kind:'ordinary',content:'Discussão de prevenção.\n'+('Linha com informações de segurança.\n').repeat(100)+'FIM DA ATA',participants:[{name:'João',role:'Titular',status:'present',participation:'online'}],revision:2,validatedBy:'João',validatedAt:'2026-12-08T10:01:00-03:00',attendanceFingerprint:'a'.repeat(64),documentFingerprint:'b'.repeat(64),exportedAt:'2026-12-08T10:03:00-03:00',signatureMethod:'authenticated_explicit_acceptance',signatures:[{memberName:'João',role:'Titular',signed:true,signedAt:'2026-12-08T10:02:00-03:00'}]};
test('multipage PDF has full final line and correct xref offsets',()=>{
 const bytes=createCipaMinutesPdf(doc),s=bytes.toString('ascii');assert.ok(s.startsWith('%PDF-1.4'));
 assert.match(s,/\/Count [3-9]/);assert.ok(s.includes(Buffer.from('FIM DA ATA','latin1').toString('hex')));
 const pos=Number(/startxref\n(\d+)/.exec(s)[1]);assert.equal(s.slice(pos,pos+4),'xref');
 const entries=s.slice(pos).split('\n').filter(x=>/^\d{10} 00000 n /.test(x));
 entries.forEach((x,i)=>assert.ok(s.slice(Number(x.slice(0,10))).startsWith((i+1)+' 0 obj')));
 assert.throws(()=>createCipaMinutesPdf({...doc,content:'😀'}),/unsupported_minutes_character/);
 assert.throws(()=>createCipaMinutesPdf({...doc,certifiedSignature:true}));
});

test('signed and pending status appear in PDF; missing signature data fails closed',()=>{
 const p={...doc,participants:[...doc.participants,{name:'Ana',role:'Suplente',status:'present',participation:'online'}],signatures:[...doc.signatures,{memberName:'Ana',role:'Suplente',signed:false,signedAt:null}]};
 const s=createCipaMinutesPdf(p).toString('ascii');
 assert.ok(s.includes(Buffer.from('Ana | Suplente | Pendente','latin1').toString('hex')));
 assert.ok(s.includes(Buffer.from('João | Titular | Aceite registrado em ','latin1').toString('hex')));
 assert.throws(()=>createCipaMinutesPdf({...p,signatures:[]}));
});
