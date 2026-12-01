// Local-only simulation. Never use demo role selection for real authorization.
import {demoMemberName} from './daily-welcome.mjs';
import {normalizeMeeting,meetingKey,participationOptions} from './meeting-calendar-logic.mjs';
export const meetingExample=Object.freeze({title:'Reunião ordinária',date:'2026-12-10',time:'09:00',timezone:'Brasília',format:'Online (simulação)',mode:'Online',place:'',agenda:['Revisão das pendências anteriores','Condições de segurança e sugestões dos trabalhadores','Definição de encaminhamentos e prazos']});
export function meetingAccess(role,secretary){
 const eligible=['president','vice','titularOrg','titularEmp','suplOrg','suplEmp'].includes(role);
 return {eligible,organize:eligible&&['president','vice'].includes(role),record:eligible&&secretary===true};
}
function clean(value,min,max,label){
 const s=typeof value==='string'?value.trim():'';
 if(s.length<min||s.length>max)throw Error(label+': informe de '+min+' a '+max+' caracteres.');
 return s;
}
export function addSuggestion(state,text,role){
 if(!meetingAccess(role,false).eligible)throw Error('Perfil não vinculado a esta comissão de exemplo.');
 const value=clean(text,5,200,'Assunto');
 if(state.suggestions.length>=15)throw Error('Limite de 15 sugestões na demonstração.');
 if(state.suggestions.includes(value))throw Error('Assunto já registrado neste exemplo.');
 return {...state,suggestions:[...state.suggestions,value]};
}
export function addAgendaItem(state,text,role){
 assertEditable(state);
 if(!meetingAccess(role,false).organize)throw Error('Somente os perfis de coordenação podem organizar a pauta neste exemplo.');
 const value=clean(text,5,200,'Assunto');
 if(state.agenda.length>=15||state.agenda.includes(value))throw Error('Pauta cheia ou assunto repetido.');
 return {...state,agenda:[...state.agenda,value]};
}
function decisionValues(values){
 const action=clean(values.action,5,300,'Encaminhamento'),owner=clean(values.owner,2,100,'Responsável');
 const due=values.due||'A definir';
 if(due!=='A definir'&&(!/^\d{4}-\d{2}-\d{2}$/.test(due)||!Number.isFinite(Date.parse(due))||new Date(due).toISOString().slice(0,10)!==due))throw Error('Prazo inválido.');
 return {action,owner,due,status:'Pendente — exemplo'};
}
function assertDecisionAccess(state,role,secretary){
 assertEditable(state);
 const access=meetingAccess(role,secretary);
 if(!access.organize&&!access.record)throw Error('Registro restrito à coordenação ou ao secretário designado nesta simulação.');
}
export function addDecision(state,values,role,secretary){
 assertDecisionAccess(state,role,secretary);
 if(state.decisions.length>=15)throw Error('Limite de encaminhamentos do exemplo.');
 return {...state,decisions:[...state.decisions,decisionValues(values)]};
}
export function updateDecision(state,index,values,role,secretary){
 assertDecisionAccess(state,role,secretary);
 if(!Number.isInteger(index)||index<0||index>=state.decisions.length)throw Error('Encaminhamento não encontrado.');
 const decision=decisionValues(values);
 return {...state,decisions:state.decisions.map((d,i)=>i===index?decision:d)};
}
export function removeDecision(state,index,role,secretary){
 assertDecisionAccess(state,role,secretary);
 if(!Number.isInteger(index)||index<0||index>=state.decisions.length)throw Error('Encaminhamento não encontrado.');
 return {...state,decisions:state.decisions.filter((_,i)=>i!==index)};
}
export function initialMeeting(row=meetingExample){
 const meeting=normalizeMeeting(row);
 return {meeting,key:meetingKey(meeting),agenda:[...meetingExample.agenda],suggestions:[],decisions:[],attendance:[],discussion:'',released:null,revision:1,history:[],acknowledgements:[],confirmationTimes:{}};
}
export function draftMeeting(state,discussion,role,secretary){
 if(!meetingAccess(role,secretary).record)throw Error('A minuta é preparada pelo secretário designado neste exemplo.');
 const text=clean(discussion,8,1200,'Discussão');
 return ['RASCUNHO DE DEMONSTRAÇÃO — NÃO É ATA OFICIAL',state.meeting.title,state.meeting.date+' às '+state.meeting.time+' (Brasília)','Modalidade: '+state.meeting.mode,...(state.meeting.mode!=='Online'?['Local: '+(state.meeting.place||'A definir')]:[]),'Pauta:',...state.agenda.map((a,i)=>(i+1)+'. '+a),'Discussões: '+text,'Encaminhamentos:',...(state.decisions.length?state.decisions.map(d=>d.action+' | '+d.owner+' | '+d.due):['Nenhum encaminhamento informado no exemplo.']),'Presenças (simulação): '+(state.attendance.length?demoRoster.map(p=>demoMemberName(p.id)+' ('+p.label+') — '+(state.attendance.find(a=>a.id===p.id)?.result==='present'?'presente '+(state.attendance.find(a=>a.id===p.id)?.channel==='remote'?'online':'no local'):state.attendance.find(a=>a.id===p.id)?.result==='absent'?'ausente':'a conferir')).join('; '):'não verificadas.')+' Assinaturas: não coletadas. Revisão e formalização pendentes.'].join('\n');
}

 // Demonstration only: explicit attendance and revision-bound acknowledgements.
 // These are NOT digital signatures or evidence of real attendance.
export const demoRoster=Object.freeze([
 ['president','Presidente'],['vice','Vice-presidente'],['titularOrg','Titular do empregador'],
 ['titularEmp','Titular dos empregados'],['suplOrg','Suplente do empregador'],['suplEmp','Suplente dos empregados']
].map(([id,label])=>Object.freeze({id,label})));
function assertEditable(state){if(state.released)throw Error('Minuta liberada. Reabra a revisão antes de alterar os registros.');}
function canReview(role,secretary){const a=meetingAccess(role,secretary);return a.organize||a.record;}
export function reviewAttendance(state,id,result,role,secretary,channel){
 assertEditable(state);
 if(!canReview(role,secretary))throw Error('Conferência restrita à coordenação ou ao secretário designado.');
 if(!demoRoster.some(p=>p.id===id)||!['present','absent'].includes(result))throw Error('Participante ou situação inválida.');
 const options=participationOptions(state.meeting.mode);
 if(result==='present'){
  if(!channel&&options.length===1)channel=options[0].value;
  if(!options.some(o=>o.value===channel))throw Error('Informe uma forma de participação compatível com a modalidade.');
 }else channel=null;
 return {...state,attendance:[...state.attendance.filter(a=>a.id!==id),{id,result,channel}]};
}
export function releaseMinute(state,discussion,role,secretary){
 assertEditable(state);
 if(!meetingAccess(role,secretary).record)throw Error('Somente o secretário designado libera a minuta de exemplo.');
 if(demoRoster.some(p=>!state.attendance.some(a=>a.id===p.id)))throw Error('Confira todos os participantes antes de liberar.');
 const signers=demoRoster.filter(p=>state.attendance.some(a=>a.id===p.id&&a.result==='present')).map(p=>p.id);
 if(!signers.length)throw Error('Registre pelo menos um participante presente.');
 const body=draftMeeting(state,discussion,role,secretary)+'\nRevisão '+state.revision+' — documento de teste.';
 return {...state,discussion:discussion.trim(),released:{revision:state.revision,body,signers},acknowledgements:[],confirmationTimes:{},history:[...state.history,{revision:state.revision,event:'Minuta liberada para teste'}]};
}
export function acknowledgeMinute(state,role,revision,now=new Date().toISOString()) {
 if(!state.released||state.released.revision!==revision)throw Error('Revisão indisponível ou desatualizada.');
 if(!state.released.signers.includes(role))throw Error('Somente participantes presentes nesta simulação.');
 if(currentCorrections(state).some(r=>r.role===role))throw Error('Há uma correção solicitada. Aguarde a revisão da minuta.');
 if(state.acknowledgements.includes(role))return state;
 if(typeof now!=='string'||!Number.isFinite(Date.parse(now)))throw Error('Horário inválido.');
 return {...state,acknowledgements:[...state.acknowledgements,role],confirmationTimes:{...state.confirmationTimes,[role]:now}};
}
export function reopenMinute(state,reason,role,secretary){
 if(!state.released||!canReview(role,secretary))throw Error('Reabertura indisponível para este perfil.');
 const why=clean(reason,5,200,'Motivo');
 return {...state,released:null,revision:state.revision+1,acknowledgements:[],confirmationTimes:{},history:[...state.history,{revision:state.revision,event:'Revisão encerrada para correção: '+why}]};
}
export function minuteProgress(state){
 const signers=state.released?.signers||[];
 return {total:signers.length,confirmed:signers.filter(id=>state.acknowledgements.includes(id)).length,complete:signers.length>0&&signers.every(id=>state.acknowledgements.includes(id))};
}

export function meetingChecklist(state,discussion,draft){
 const checked=demoRoster.filter(p=>state.attendance.some(a=>a.id===p.id&&['present','absent'].includes(a.result))).length;
 const present=demoRoster.filter(p=>state.attendance.some(a=>a.id===p.id&&a.result==='present')).length;
 const summary=typeof discussion==='string'&&discussion.trim().length>=8&&discussion.trim().length<=1200;
 const attendanceReady=checked===demoRoster.length&&present>0;
 const released=!!state.released;
 const progress=minuteProgress(state);
 return {checked,present,total:demoRoster.length,attendanceReady,summary,reviewed:!!draft||released,released,progress,
 next:released?(progress.complete?'complete':'confirm'):!attendanceReady?'attendance':!summary?'summary':!draft?'review':'release'};
}

export function requestMinuteCorrection(state,role,revision,reason){
 if(!state.released||state.released.revision!==revision||!state.released.signers.includes(role)||state.acknowledgements.includes(role))throw Error('Minuta indisponível para este participante.');
 const why=clean(reason,5,200,'Motivo');
 if((state.correctionRequests||[]).some(r=>r.revision===revision&&r.role===role&&r.reason===why))return state;
 if((state.correctionRequests||[]).length>=60)throw Error('Limite de solicitações de exemplo.');
 return {...state,correctionRequests:[...(state.correctionRequests||[]),{revision,role,reason:why}]};
}
export function currentCorrections(state){return state.released?(state.correctionRequests||[]).filter(r=>r.revision===state.released.revision):[];}

export function demoMeetLink(value){
 if(typeof value!=='string')throw Error('Cole o link do Google Meet.');
 const match=/^https:\/\/meet\.google\.com\/([a-z]{3}-[a-z]{4}-[a-z]{3})\/?$/.exec(value.trim());
 if(!match)throw Error('Use um link no formato https://meet.google.com/abc-defg-hij.');
 return 'https://meet.google.com/'+match[1];
}
export function setDemoMeetRoom(state,value,role){
 if(!meetingAccess(role,false).organize||state.meeting.mode==='Presencial')throw Error('Sala online indisponível para este perfil ou modalidade.');
 assertEditable(state);
 return {...state,meetUrl:value===null?'':demoMeetLink(value)};
}
