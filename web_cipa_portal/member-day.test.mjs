import test from 'node:test';import assert from 'node:assert/strict';import {personalActions,absenceDraft} from './public/member-day.mjs';
const meeting={title:'Reunião ordinária',date:'2026-12-10',time:'09:00',days:1};
test('next actions put pending minute first and omit completed items',()=>{
 assert.deepEqual(personalActions({meeting,minute:{pending:true},inspectionCount:1,taskCount:2}).map(x=>x.id),['minute','meeting','inspection','tasks']);
 assert.equal(personalActions({meeting,minute:{confirmed:true}})[0].title,'Reunião amanhã');
 assert.deepEqual(personalActions(),[]);
});
test('absence draft stays separate by role and replaces duplicate for same meeting',()=>{
 let rows=absenceDraft([],'titularEmp',meeting,'Imprevisto');
 rows=absenceDraft(rows,'titularEmp',meeting,'Outro');
 rows=absenceDraft(rows,'vice',meeting,'Motivo pessoal');
 assert.equal(rows.length,2);assert.equal(rows[0].reason,'Outro');
 assert.throws(()=>absenceDraft(rows,'representative',meeting,'Outro'));
 assert.throws(()=>absenceDraft(rows,'vice',meeting,'Selecione'));
});
