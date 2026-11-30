import test from 'node:test';
import assert from 'node:assert/strict';
import {createDemoMinutePdf} from './public/meeting-pdf.mjs';
const title='RASCUNHO DE DEMONSTRAÇÃO — NÃO É ATA OFICIAL';
const decode=bytes=>new TextDecoder().decode(bytes);
test('PDF is restricted to marked demonstration drafts',()=>{
 assert.throws(()=>createDemoMinutePdf('Ata oficial'));
 assert.throws(()=>createDemoMinutePdf(title+'a'.repeat(30001)));
 const p=decode(createDemoMinutePdf(title+'\nDiscussão: proteção, ação e revisão.'));
 assert.match(p,/^%PDF-1\.4/);
 assert.match(p,/\/Count 1\b/);
 assert.ok(p.includes('44697363757373e36f3a2070726f7465e7e36f2c2061e7e36f2065207265766973e36f2e'));
 assert.ok(p.includes('53454d20415353494e4154555241204449474954414c'));
});
test('PDF paginates and uses valid byte offsets and stream lengths',()=>{
 const p=decode(createDemoMinutePdf(title+'\n'+Array(120).fill('Ação de segurança no setor (produção).').join('\n')));
 assert.match(p,/\/Count 3\b/);
 const pos=Number(p.match(/startxref\n(\d+)/)[1]);
 assert.equal(p.slice(pos,pos+4),'xref');
 const table=p.slice(pos).split('\n');
 const count=Number(table[1].split(' ')[1]);
 for(let i=1;i<count;i++){
  const off=Number(table[2+i].slice(0,10));
  assert.ok(p.slice(off).startsWith(i+' 0 obj\n'));
 }
 for(const m of p.matchAll(/\/Length (\d+) >>\nstream\n([\s\S]*?)endstream/g))assert.equal(Number(m[1]),m[2].length);
});
test('input cannot inject PDF operators; long words stay inside the page',()=>{
 const p=decode(createDemoMinutePdf(title+'\n) Tj ET /OpenAction\n'+ 'Z'.repeat(250)));
 assert.ok(!p.includes('/OpenAction'));
 for(const m of p.matchAll(/<([a-f0-9]+)> Tj/g))assert.ok(m[1].length<=160);
});
