import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {questions,help,answers,scopedRows,scheduleCategory,canStartSchedule,canReportTask,inspectionSummary} from './public/inspection.mjs';
const p={companyId:'A',mandateId:'M',memberId:'member-A'};
const row={id:'cipa-inspection-1',companyId:'A',mandateId:'M',assignedMemberId:'member-A',title:'Vistoria: Cerâmica',status:'Programada'};
test('11 guides and 33 questions match Android source',()=>{
  const dart=readFileSync(new URL('../feature_sources/cipa_member_guided_inspection_v1.dart',import.meta.url),'utf8');
  assert.equal(Object.keys(questions).length,11);
  assert.equal(Object.keys(help).length,11);
  for(const [k,qs] of Object.entries(questions)){assert.equal(qs.length,3);assert.ok(dart.includes("'"+k+"'"));for(const q of qs)assert.ok(dart.includes("'"+q+"'"));}
});
test('no preselected or missing answers and length boundaries',()=>{
  const valid={place:'Setor de maromba',category:'Cerâmica',responses:['Sim','Não','Não sei/não verifiquei']};
  const out=inspectionSummary(valid);
  assert.match(out,/Situações informadas para conferência: 1. Respostas não verificadas: 1/);
  assert.match(out,/não constituem laudo/);
  for(const input of [{...valid,responses:['Sim',null,'Não']},{...valid,place:''},{...valid,category:'fake'},{...valid,observation:'a'.repeat(251)}])assert.throws(()=>inspectionSummary(input));
  for(const category of Object.keys(questions))assert.ok(inspectionSummary({place:'x'.repeat(120),category,responses:Array(3).fill(answers[2]),observation:'x'.repeat(250)}).length<=1200);
});
test('scope filtering and scheduled inspection availability',()=>{
  assert.deepEqual(scopedRows([row,{...row,id:'other',companyId:'B'},{...row,id:'other-m',assignedMemberId:'other'}],p),[row]);
  assert.equal(scheduleCategory(row),'Cerâmica');assert.ok(canStartSchedule(row));
  assert.equal(canStartSchedule({...row,status:'Registro enviado'}),false);
  assert.equal(canStartSchedule({...row,title:'Vistoria: desconhecida'}),false);
  assert.equal(canStartSchedule({...row,id:'fake'}),false);
  assert.equal(canReportTask({...row,status:'Concluída'}),false);
  assert.equal(canReportTask({...row,status:'Pendente'}),true);
});
