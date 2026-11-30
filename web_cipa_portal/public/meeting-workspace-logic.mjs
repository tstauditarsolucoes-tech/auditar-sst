// Local-only simulation. Never use demo role selection for real authorization.
export const meetingExample=Object.freeze({title:'Reunião ordinária — exemplo',date:'2026-12-10',time:'09:00',timezone:'Brasília',format:'Online (simulação)',agenda:['Revisão das pendências anteriores','Condições de segurança e sugestões dos trabalhadores','Definição de encaminhamentos e prazos']});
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
 if(!meetingAccess(role,false).organize)throw Error('Somente os perfis de coordenação podem organizar a pauta neste exemplo.');
 const value=clean(text,5,200,'Assunto');
 if(state.agenda.length>=15||state.agenda.includes(value))throw Error('Pauta cheia ou assunto repetido.');
 return {...state,agenda:[...state.agenda,value]};
}
export function addDecision(state,values,role,secretary){
 const access=meetingAccess(role,secretary);
 if(!access.organize&&!access.record)throw Error('Registro restrito à coordenação ou ao secretário designado nesta simulação.');
 if(state.decisions.length>=15)throw Error('Limite de encaminhamentos do exemplo.');
 const action=clean(values.action,5,300,'Encaminhamento'),owner=clean(values.owner,2,100,'Responsável');
 const due=values.due||'A definir';
 if(due!=='A definir'&&(!/^\d{4}-\d{2}-\d{2}$/.test(due)||!Number.isFinite(Date.parse(due))||new Date(due).toISOString().slice(0,10)!==due))throw Error('Prazo inválido.');
 return {...state,decisions:[...state.decisions,{action,owner,due,status:'Pendente — exemplo'}]};
}
export function initialMeeting(){
 return {agenda:[...meetingExample.agenda],suggestions:[],decisions:[],attendance:[],discussion:''};
}
export function draftMeeting(state,discussion,role,secretary){
 if(!meetingAccess(role,secretary).record)throw Error('A minuta é preparada pelo secretário designado neste exemplo.');
 const text=clean(discussion,8,1200,'Discussão');
 return ['RASCUNHO DE DEMONSTRAÇÃO — NÃO É ATA OFICIAL',meetingExample.title,meetingExample.date+' às '+meetingExample.time+' ('+meetingExample.timezone+')','Pauta:',...state.agenda.map((a,i)=>(i+1)+'. '+a),'Discussões: '+text,'Encaminhamentos:',...(state.decisions.length?state.decisions.map(d=>d.action+' | '+d.owner+' | '+d.due):['Nenhum encaminhamento informado no exemplo.']),'Presenças: não verificadas. Assinaturas: não coletadas. Revisão e formalização pendentes.'].join('\n');
}
