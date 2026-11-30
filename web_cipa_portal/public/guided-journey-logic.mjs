// Educational journey; self-reported progress is not evidence of regulatory compliance.
const stages=[
 {id:'start',title:'Comece por aqui',desc:'Entenda seu papel e a composição da comissão.',tasks:[['role','Conheci minhas atribuições','roleGuide'],['members','Conheci os integrantes e os canais de comunicação','info'],['training','Consultei a orientação de capacitação com o TST','info']]},
 {id:'plan',title:'Organize as atividades',desc:'Combine o trabalho com os demais integrantes.',tasks:[['calendar','Consultei o calendário de reuniões','meetings'],['plan','Consultei as atividades e responsabilidades definidas','tasks'],['listen','Ouvi sugestões dos trabalhadores','inspection']]},
 {id:'observe',title:'Observe e comunique',desc:'Faça observações seguras, sem intervir por conta própria.',tasks:[['inspection','Experimentei um roteiro de vistoria','guided'],['report','Aprendi a registrar uma situação','photoTools'],['follow','Consultei os encaminhamentos das situações','history']]},
 {id:'meeting',title:'Participe das reuniões',desc:'Prepare assuntos, participe e acompanhe decisões.',tasks:[['agenda','Consultei a pauta e a convocação','meetings'],['topic','Escolhi um assunto para discutir','knowledge'],['minutes','Consultei a orientação sobre a ata','minuteTools']]},
 {id:'follow',title:'Acompanhe as melhorias',desc:'Verifique o andamento com os responsáveis.',tasks:[['pending','Conferi tarefas e prazos','tasks'],['comparison','Consultei a evolução das ocorrências','photoMural'],['feedback','Li as orientações do responsável','history']]},
 {id:'review',title:'Prepare a continuidade',desc:'Organize o histórico para apoiar a próxima gestão.',tasks:[['history','Revisei o histórico das atividades','history'],['learning','Identifiquei assuntos para reforçar','knowledge'],['handover','Conversei com o TST sobre a continuidade','tasks']]}
];
const variants={
 president:{plan:['coord','Alinhei o plano de trabalho com o vice-presidente','tasks'],meeting:['conduct','Preparei a condução e os encaminhamentos da reunião','meetings']},
 vice:{plan:['align','Alinhei as atividades com o presidente','tasks'],meeting:['support','Preparei meu apoio à condução da reunião','meetings']},
 titularOrg:{plan:['org','Identifiquei demandas para encaminhar à organização','tasks']},
 titularEmp:{plan:['workers','Organizei as sugestões dos trabalhadores','inspection']},
 suplOrg:{start:['substitution','Entendi como funciona eventual substituição','roleGuide']},
 suplEmp:{start:['substitution','Entendi como funciona eventual substituição','roleGuide']}
};
export function journeyFor(role,secretary=false){
 if(role==='representative')return stages.filter(s=>!['meeting','review'].includes(s.id)).map(s=>({...s,tasks:s.tasks.filter(t=>t[0]!=='calendar'&&t[0]!=='members').map(t=>[...t])}));
 return stages.map(s=>({...s,tasks:[...s.tasks.map(t=>[...t]),...(Object.hasOwn(variants,role)&&variants[role][s.id]?[variants[role][s.id].slice()]:[]),...(secretary===true&&s.id==='meeting'?[['draft','Preparei um rascunho de ata para revisão','minuteTools']]:[])]}));
}
export function journeyProgress(stages,completed){
 const ids=stages.flatMap(s=>s.tasks.map(t=>s.id+':'+t[0]));const count=ids.filter(id=>completed.has(id)).length;
 return {count,total:ids.length,percent:ids.length?Math.round(count*100/ids.length):0,next:ids.find(id=>!completed.has(id))??null};
}
export const meetingTopics=[
 ['Organização e circulação','Quais passagens estão obstruídas? O que pode ser comunicado ao responsável?'],
 ['Proteções de máquinas','Há situações visíveis que precisam de avaliação técnica? Observe somente de local seguro.'],
 ['EPIs','Que dificuldades os trabalhadores relatam sobre uso e conservação?'],
 ['Emergência','As rotas e orientações de emergência são conhecidas?'],
 ['Ergonomia','Quais dificuldades de conforto e organização os trabalhadores relatam?'],
 ['Respeito no trabalho','Os canais de apoio e prevenção do assédio são conhecidos? Não inclua denúncias ou dados pessoais.']
];
