// Suggested cycle, not an official calendar or mandatory legal frequency.
const common=[
 {id:'listen',title:'Ouvir e observar',description:'Converse com os colegas e observe o setor de um local seguro. Não registre informações pessoais.',target:'inspection'},
 {id:'review',title:'Acompanhar pendências',description:'Veja as tarefas e a devolutiva dos responsáveis. Não dê baixa técnica em uma situação.',target:'history'},
 {id:'learn',title:'Reforçar a prevenção',description:'Escolha uma orientação educativa e combine com o TST uma ação adequada.',target:'knowledge'}
];
export function monthlyPlan(role,secretary=false){
 const chair=role==='president',vice=role==='vice',representative=role==='representative';
 const steps=common.map(x=>({...x}));
 steps.splice(1,0,representative?
 {id:'contact',title:'Alinhar com a organização',description:'Converse com o responsável sobre as necessidades de prevenção e os encaminhamentos.',target:'tasks'}:
 {id:'meeting',title:chair?'Preparar e conduzir a reunião':vice?'Apoiar a próxima reunião':'Preparar minha participação',description:chair?'Organize os assuntos, confira convocações e combine encaminhamentos.':vice?'Alinhe com o presidente os assuntos, as atividades e eventuais substituições.':'Consulte a programação oficial e leve sugestões pertinentes à comissão.',target:'meetings'});
 if(secretary===true&&!representative)steps.push({id:'minute',title:'Preparar registro da reunião',description:'Organize a minuta e encaminhe para conferência. A minuta não equivale a ata assinada.',target:'minuteTools'});
 return steps;
}
export const questions=[
 {q:'Nunca participei da CIPA. Por onde começo?',a:'Conheça suas atribuições, consulte a orientação do TST sobre capacitação e a programação da empresa. Experimente a jornada guiada.',target:'guidedJourney',tags:'primeira vez iniciante começar'},
 {q:'O que posso fazer durante uma vistoria?',a:'Observe de local seguro, descreva o que viu e comunique ao responsável. Não toque em máquinas, retire proteções ou entre em áreas restritas.',target:'guided',tags:'risco inspeção máquina'},
 {q:'Encontrei uma situação perigosa. O que faço?',a:'Afaste-se do perigo, avise o responsável imediatamente pelos canais da empresa e siga as orientações de emergência. Registre apenas quando estiver em segurança.',target:'inspection',tags:'urgência acidente perigo'},
 {q:'Posso resolver uma pendência sozinho?',a:'Não execute correções técnicas sem autorização e competência. Colabore informando a situação e acompanhando o encaminhamento. A avaliação técnica cabe aos responsáveis habilitados.',target:'history',tags:'correção resolver ação'},
 {q:'Como preparar uma reunião?',a:'Consulte a convocação, reúna assuntos pertinentes e acompanhe as decisões anteriores. O presidente coordena com apoio do vice-presidente.',target:'meetings',tags:'pauta agenda presidente'},
 {q:'Como funciona a ata?',a:'O secretário designado para a reunião registra discussões e deliberações. A minuta deve ser conferida e a ata formalizada com as assinaturas aplicáveis.',target:'minuteTools',tags:'secretário documento assinatura'},
 {q:'Como agir diante de relato de assédio?',a:'Acolha com respeito, preserve a confidencialidade e oriente sobre os canais oficiais da empresa. Não exponha nomes, imagens ou detalhes em mural de acesso coletivo.',target:'knowledge',tags:'assédio denúncia respeito'},
 {q:'Quem pode alterar meu cargo?',a:'O cadastro e o vínculo formal são administrados pelo responsável no Auditar SST. Os modos CIPA Guiada e CIPA Autônoma não alteram o cargo nem as permissões.',target:'roleGuide',tags:'cargo perfil titular suplente'},
 {q:'Marcar uma etapa significa que cumpri uma obrigação?',a:'Não. As etapas são orientações educativas. Reuniões, treinamentos, documentos e ações precisam de registros próprios e validação conforme aplicável.',target:'guidedJourney',tags:'progresso comprovação certificado'}
];
export function findQuestions(query=''){
 const norm=s=>String(s).normalize('NFD').replace(/[\u0300-\u036f]/g,'').toLowerCase();
 const words=norm(query).trim().split(/\s+/).filter(Boolean);
 return questions.filter(x=>words.every(w=>norm(x.q+' '+x.a+' '+x.tags).includes(w)));
}
export function planProgress(steps,done){
 const completed=steps.filter(s=>done.has(s.id)).length;
 return {completed,total:steps.length,next:steps.find(s=>!done.has(s.id))?.id??null};
}
