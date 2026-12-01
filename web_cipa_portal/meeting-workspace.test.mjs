import test from 'node:test';import assert from 'node:assert/strict';import {meetingAccess,initialMeeting,addSuggestion,addAgendaItem,addDecision,draftMeeting} from './public/meeting-workspace-logic.mjs';
test('members can suggest but cannot organize agenda or record decisions',()=>{let s=initialMeeting();s=addSuggestion(s,'Revisar a circulação','titularEmp');assert.equal(s.suggestions.length,1);assert.throws(()=>addAgendaItem(s,'Novo assunto','titularEmp'));assert.throws(()=>addDecision(s,{action:'Verificar piso',owner:'Empresa'},'suplEmp',false));assert.throws(()=>addSuggestion(s,'Outro assunto','representative'));});
test('president and vice may organize simulated agenda, secretary prepares unsigned draft',()=>{let s=addAgendaItem(initialMeeting(),'Revisar extintores','vice');s=addDecision(s,{action:'Verificar sinalização',owner:'Empresa',due:'2026-12-10'},'president',false);assert.equal(s.decisions[0].due,'2026-12-10');assert.throws(()=>draftMeeting(s,'Discussão de exemplo','president',false));const d=draftMeeting(s,'Discussão de exemplo','titularOrg',true);assert.match(d,/NÃO É ATA OFICIAL/);assert.match(d,/Assinaturas: não coletadas/);assert.match(d,/Verificar sinalização/);});
test('role and secretary remain distinct; invalid dates and duplicate topics rejected',()=>{assert.equal(meetingAccess('vice',false).record,false);assert.equal(meetingAccess('suplEmp',true).record,true);assert.equal(meetingAccess('representative',true).eligible,false);const s=initialMeeting();assert.throws(()=>addDecision(s,{action:'Verificar piso',owner:'Empresa',due:'2026-02-30'},'president',false));assert.throws(()=>addAgendaItem(s,s.agenda[0],'president'));});
test('empty state does not prove attendance or compliance',()=>{const a=initialMeeting(),b=initialMeeting();a.agenda.push('Exemplo');assert.notEqual(a.agenda.length,b.agenda.length);assert.deepEqual(b.attendance,[]);assert.equal(b.decisions.length,0);});

import {demoRoster,reviewAttendance,releaseMinute,acknowledgeMinute,reopenMinute,minuteProgress} from './public/meeting-workspace-logic.mjs';
function reviewed(){return demoRoster.reduce((s,p)=>reviewAttendance(s,p.id,['president','titularEmp'].includes(p.id)?'present':'absent','president',false),initialMeeting());}
test('attendance is explicit, restricted and must be reviewed before release',()=>{
 assert.throws(()=>reviewAttendance(initialMeeting(),'president','present','titularEmp',false));
 assert.throws(()=>releaseMinute(initialMeeting(),'Discussão fictícia','president',true));
 assert.throws(()=>releaseMinute(reviewed(),'Discussão fictícia','president',false));
 const s=releaseMinute(reviewed(),'Discussão fictícia','president',true);
 assert.deepEqual(s.released.signers,['president','titularEmp']);
 assert.match(s.released.body,/NÃO É ATA OFICIAL/);
 assert.throws(()=>addAgendaItem(s,'Novo assunto','president'));
 assert.throws(()=>addDecision(s,{action:'Verificar piso',owner:'Empresa'},'president',false));
 assert.throws(()=>reviewAttendance(s,'vice','present','president',false));
});
test('only present members can confirm the exact released revision, with no duplicate count',()=>{
 let s=releaseMinute(reviewed(),'Discussão fictícia','president',true);
 assert.throws(()=>acknowledgeMinute(s,'vice',1));
 assert.throws(()=>acknowledgeMinute(s,'president',2));
 s=acknowledgeMinute(s,'president',1);s=acknowledgeMinute(s,'president',1);
 assert.deepEqual(minuteProgress(s),{total:2,confirmed:1,complete:false});
 s=acknowledgeMinute(s,'titularEmp',1);
 assert.equal(minuteProgress(s).complete,true);
});
test('correction invalidates prior acknowledgements and records reason',()=>{
 let s=releaseMinute(reviewed(),'Discussão fictícia','president',true);
 s=acknowledgeMinute(s,'president',1);
 assert.throws(()=>reopenMinute(s,'Correção necessária','titularEmp',false));
 s=reopenMinute(s,'Correção necessária','president',false);
 assert.equal(s.revision,2);assert.equal(s.released,null);assert.deepEqual(s.acknowledgements,[]);
 assert.match(s.history.at(-1).event,/Correção necessária/);
 s=releaseMinute(s,'Discussão corrigida','president',true);
 assert.throws(()=>acknowledgeMinute(s,'president',1));
 assert.equal(minuteProgress(s).confirmed,0);
});

import {meetingChecklist,updateDecision,removeDecision} from './public/meeting-workspace-logic.mjs';
test('guided next step is based on real demo state, not tab selection',()=>{
 let s=initialMeeting();
 assert.equal(meetingChecklist(s,'','').next,'attendance');
 s=reviewed();
 assert.equal(meetingChecklist(s,'','').next,'summary');
 assert.equal(meetingChecklist(s,'Discussão fictícia','').next,'review');
 assert.equal(meetingChecklist(s,'Discussão fictícia','minuta').next,'release');
 s=releaseMinute(s,'Discussão fictícia','president',true);
 assert.equal(meetingChecklist(s,'Discussão fictícia','').next,'confirm');
 s=acknowledgeMinute(s,'president',1);s=acknowledgeMinute(s,'titularEmp',1);
 assert.equal(meetingChecklist(s,'Discussão fictícia','').next,'complete');
});
test('decision corrections require authorized editable state and validate content',()=>{
 let s=addDecision(reviewed(),{action:'Revisar piso',owner:'Empresa'},'president',false);
 assert.throws(()=>updateDecision(s,0,{action:'Verificar piso',owner:'Empresa'},'titularEmp',false));
 assert.throws(()=>updateDecision(s,1,{action:'Verificar piso',owner:'Empresa'},'president',false));
 assert.throws(()=>updateDecision(s,0,{action:'Verificar piso',owner:'Empresa',due:'2026-02-30'},'president',false));
 s=updateDecision(s,0,{action:'Corrigir piso',owner:'Manutenção',due:'2026-12-10'},'president',false);
 assert.equal(s.decisions[0].owner,'Manutenção');
 assert.throws(()=>removeDecision(s,0,'titularEmp',false));
 const released=releaseMinute(s,'Discussão fictícia','president',true);
 assert.throws(()=>removeDecision(released,0,'president',false));
 assert.equal(removeDecision(s,0,'president',false).decisions.length,0);
});

import {requestMinuteCorrection,currentCorrections} from './public/meeting-workspace-logic.mjs';
test('present member may request correction before confirming; request is scoped to revision',()=>{
 let s=releaseMinute(reviewed(),'Discussão fictícia','president',true);
 assert.throws(()=>requestMinuteCorrection(s,'vice',1,'Rever o prazo'));
 s=requestMinuteCorrection(s,'titularEmp',1,'Rever o prazo');
 assert.equal(currentCorrections(s).length,1);
 assert.throws(()=>acknowledgeMinute(s,'titularEmp',1));
 s=acknowledgeMinute(s,'president',1,'2026-11-30T20:00:00Z');
 assert.equal(s.confirmationTimes.president,'2026-11-30T20:00:00Z');
 assert.throws(()=>requestMinuteCorrection(s,'president',1,'Rever o prazo'));
 s=reopenMinute(s,'Rever o prazo','president',true);
 assert.deepEqual(s.confirmationTimes,{});
 s=releaseMinute(s,'Discussão corrigida','president',true);
 assert.equal(currentCorrections(s).length,0);
 assert.equal(minuteProgress(s).confirmed,0);
});

test('modalidades preservam participação individual e não duplicam presentes',()=>{
 const row={title:'Reunião mensal',date:'2026-12-10',time:'09:00',mode:'Híbrida',place:'Sala da CIPA'};
 let s=initialMeeting(row);
 assert.throws(()=>reviewAttendance(s,'president','present','president',false));
 s=reviewAttendance(s,'president','present','president',false,'onsite');
 s=reviewAttendance(s,'president','present','president',false,'remote');
 s=reviewAttendance(s,'titularEmp','present','president',false,'onsite');
 for(const p of demoRoster.filter(x=>!['president','titularEmp'].includes(x.id)))s=reviewAttendance(s,p.id,'absent','president',false);
 assert.equal(s.attendance.length,6);
 assert.equal(meetingChecklist(s,'Discussão fictícia','').present,2);
 s=releaseMinute(s,'Discussão fictícia','president',true);
 assert.match(s.released.body,/Modalidade: Híbrida/);
 assert.match(s.released.body,/Local: Sala da CIPA/);
 assert.match(s.released.body,/presente online/);
 assert.match(s.released.body,/presente no local/);
 assert.deepEqual(s.released.signers,['president','titularEmp']);
 const other=initialMeeting({...row,date:'2027-01-10',mode:'Presencial'});
 assert.notEqual(other.key,s.key);assert.equal(other.attendance.length,0);
 assert.throws(()=>reviewAttendance(other,'president','present','president',false,'remote'));
 const online=initialMeeting({...row,mode:'Online'});
 assert.throws(()=>reviewAttendance(online,'president','present','president',false,'onsite'));
});

import {demoMeetLink,setDemoMeetRoom} from './public/meeting-workspace-logic.mjs';
test('Meet link is specific to one online or hybrid meeting and coordination only',()=>{
 const url='https://meet.google.com/abc-defg-hij';
 const online=initialMeeting();
 const hybrid=initialMeeting({title:'Reunião híbrida',date:'2027-01-10',time:'09:00',mode:'Híbrida',place:'Sala'});
 const onsite=initialMeeting({title:'Reunião presencial',date:'2027-02-10',time:'09:00',mode:'Presencial',place:'Sala'});
 for(const bad of ['http://meet.google.com/abc-defg-hij','https://meet.google.com.evil.example/abc-defg-hij','https://meet.google.com/abc-defg-hij?x=1','javascript:alert(1)'])assert.throws(()=>demoMeetLink(bad));
 assert.equal(demoMeetLink(url+'/'),url);
 assert.throws(()=>setDemoMeetRoom(online,url,'titularEmp'));
 assert.throws(()=>setDemoMeetRoom(onsite,url,'president'));
 const linked=setDemoMeetRoom(online,url,'president');
 assert.equal(linked.meetUrl,url);assert.equal(hybrid.meetUrl,undefined);
 assert.equal(linked.attendance.length,0);
 assert.equal(setDemoMeetRoom(linked,null,'vice').meetUrl,'');
 const released=releaseMinute(reviewed(),'Discussão fictícia','president',true);
 assert.throws(()=>setDemoMeetRoom(released,url,'president'));
});
