import test from 'node:test';
import assert from 'node:assert/strict';
import {THEMES,validPhoto,validateReport,createRecord,attachCorrection,filterRecords,minuteDraft,demoCalendar} from './public/demo-field-logic.mjs';
const sample='data:image/jpeg;base64,/9j/2Q==';
const when='2026-11-30T20:00:00Z';
const record=()=>createRecord({place:'Cerâmica',detail:'Situação de exemplo',photo:sample},'example',when);
test('validates local photos and report boundaries',()=>{
  assert.equal(validPhoto(sample),true);
  for(const invalid of ['https://example.test/a.jpg','data:image/svg+xml;base64,AAAA','data:image/jpeg;base64,','data:image/jpeg;base64,'+'A'.repeat(2000001),null])assert.equal(validPhoto(invalid),false);
  assert.throws(()=>validateReport('','situação de teste',sample));
  assert.throws(()=>validateReport('Setor','curto',sample));
  assert.throws(()=>validateReport('Setor','descrição adequada',null));
  assert.equal(validateReport(' Setor ',' descrição adequada ',sample).place,'Setor');
});
test('correction is a simulation and preserves initial evidence',()=>{
  const r=record(),c=attachCorrection(r,'data:image/jpeg;base64,AAAA');
  assert.equal(r.after,null);assert.equal(c.photo,r.photo);
  assert.equal(c.after,'data:image/jpeg;base64,AAAA');assert.match(c.status,/aguardando conferência/);
  assert.throws(()=>attachCorrection(r,'https://example.test'));
});
test('filters by accent-insensitive search and explicit correction state',()=>{
  const a=record(),b={...attachCorrection(a,sample),id:'corrected',place:'Oficina'};
  assert.deepEqual(filterRecords([a,b],'ceramica').map(x=>x.id),['example']);
  assert.deepEqual(filterRecords([a,b],'','after').map(x=>x.id),['corrected']);
  assert.deepEqual(filterRecords([a,b],'','before').map(x=>x.id),['example']);
});
test('educational topics and minute never present themselves as official or signed',()=>{
  assert.equal(Object.keys(THEMES).length,6);
  const m=minuteDraft('Ergonomia','Discutir condições observadas','Encaminhar ao responsável');
  assert.match(m,/NÃO É ATA OFICIAL/);assert.match(m,/assinaturas/);
  assert.throws(()=>minuteDraft('inexistente','discussão válida','encaminhamento válido'));
  assert.throws(()=>minuteDraft('Ergonomia','','encaminhamento válido'));
});
test('calendar event is a clearly fictitious opt-in reminder with valid lines',()=>{
  const c=demoCalendar();assert.match(c,/BEGIN:VCALENDAR\r\n/);
  assert.match(c,/DTSTART:20261210T120000Z/);assert.match(c,/TRIGGER:-PT15M/);
  assert.match(c,/Evento ficticio/);assert.match(c,/END:VCALENDAR\r\n$/);
});
