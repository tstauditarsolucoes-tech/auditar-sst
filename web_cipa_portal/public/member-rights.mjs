// Orientação educativa. Nunca decidir desligamento, renúncia ou estabilidade pelo app.
const elected=new Set(['vice','titularEmp','suplEmp']);
const appointed=new Set(['president','titularOrg','suplOrg','representative']);
const titular=new Set(['president','vice','titularOrg','titularEmp']);
const dateValid=s=>typeof s==='string'&&/^\d{4}-\d{2}-\d{2}$/.test(s)&&!isNaN(Date.parse(s+'T00:00:00Z'))&&new Date(s+'T00:00:00Z').toISOString().slice(0,10)===s;
export function rightsFor(role,documented=null){
 if(!elected.has(role)&&!appointed.has(role))return null;
 const electedMember=elected.has(role);
 const representative=role==='representative';
 const result={representation:electedMember?'Eleito pelos empregados':representative?'Representante nomeado da NR-5':'Indicado pela empresa',
  elected:electedMember,representative,titular:titular.has(role),stability:electedMember?'Garantia provisória de emprego':'Sem estabilidade específica por esta designação',
  mandate:null,protection:null};
 // Datas apenas do documento conferido pelo TST. Situações especiais exigem análise.
 if(documented?.verified===true&&dateValid(documented.start)&&dateValid(documented.end)&&documented.start<=documented.end){
  result.mandate={start:documented.start,end:documented.end};
  if(electedMember&&documented.specialCase!==true&&dateValid(documented.candidacy)&&documented.candidacy<=documented.start){
   const [y,m,d]=documented.end.split('-').map(Number);
   const last=new Date(Date.UTC(y+1,m,0)).getUTCDate();
   const until=new Date(Date.UTC(y+1,m-1,Math.min(d,last))).toISOString().slice(0,10);
   result.protection={start:documented.candidacy,end:until};
  }
 }
 return result;
}
export function helpFor(role){
 const r=rightsFor(role);if(!r)return [];
 return [
 ['Quero sair da CIPA. O que faço?',r.elected?'Converse com o TST, RH e, se necessário, sindicato. Formalize sua intenção voluntariamente por escrito, sem pressão. A renúncia ao cargo não é pedido de demissão; seus efeitos sobre a garantia de emprego precisam de análise individual. Não existe saída automática pelo aplicativo.':'Comunique sua intenção ao responsável e ao RH. A organização deve formalizar a mudança de representação e atualizar os registros. Sair da função não significa pedir demissão.'],
 ['Faltei ou não poderei ir à reunião.',r.representative?'Avise o responsável sobre a atividade que não poderá realizar e combine o encaminhamento.':'Avise a coordenação e apresente sua justificativa pelos canais da empresa. '+(r.titular?'O titular perde o mandato se acumular mais de quatro ausências sem justificativa em reuniões ordinárias (NR-5, 5.6.6). A situação deve ser conferida e formalizada, nunca decidida automaticamente pelo app.':'Consulte a convocação e as regras de substituição. A regra de perda do mandato do item 5.6.6 refere-se ao titular.')],
 ['Tenho direito a treinamento?', 'Sim. A empresa deve providenciar o treinamento previsto na NR-5 para membros titulares, suplentes e representante nomeado, respeitando os prazos aplicáveis.'],
 ['Recebo salário maior por participar?', 'A NR-5 não cria adicional salarial automático pelo cargo. Outros direitos podem decorrer de norma coletiva ou política da empresa.'],
 ['Posso fazer as atividades durante o expediente?', 'A organização deve oferecer condições e tempo suficiente para as atividades de prevenção previstas no plano de trabalho. Combine a execução com a liderança.'],
 ['Fui pressionado a desistir ou tenho dúvidas sobre meus direitos.', 'Procure orientação do sindicato, RH, TST ou profissional jurídico, conforme o caso. Não assine documentos sem compreender seus efeitos.'],
 ['Encontrei um risco. O que faço?', 'Registre a situação de um local seguro, comunique o responsável e procure o TST. Não se exponha para fotografar ou corrigir um risco.'],
 ...(r.representative?[]:[['Onde encontro minha ata de eleição e posse?', 'Solicite as cópias à organização. O Auditar SST deverá disponibilizar os documentos autorizados para sua consulta no Minha CIPA.']])
 ];
}
export function mountMemberRights(){
 if(!/^\/demo(?:\/|$)/.test(location.pathname))return;
 const role=document.getElementById('learningRole'),home=document.getElementById('home');
 if(!role||!home||document.getElementById('memberRights'))return;
 const n=(tag,text,cls)=>{const x=document.createElement(tag);if(text!=null)x.textContent=text;if(cls)x.className=cls;return x;};
 const section=n('section',null,'card');section.id='memberRights';
 const summary=n('details'),content=n('div');summary.append(n('summary','Meus direitos e meu mandato'),content);section.append(summary);
 const help=n('section',null,'card');help.id='memberRightsHelp';
 const topics=n('div');help.append(n('h2','Precisa de ajuda?'),n('p','Consulte as respostas para dúvidas do seu perfil.','hint'),topics);
 const guide=document.getElementById('roleGuide');if(guide)guide.after(section);else home.append(section);
 home.append(help);
 function render(){
  const rights=rightsFor(role.value,{verified:true,start:'2026-12-01',end:'2027-11-30',candidacy:'2026-10-01'});if(!rights)return;
  const fmt=d=>d.split('-').reverse().join('/');
  content.replaceChildren(n('h3',rights.representation),n('strong',rights.stability),
    n('p',rights.elected?'Em regra, da inscrição da candidatura até um ano após o fim do mandato.':'A designação por si só não gera a garantia dos representantes eleitos; outras proteções legais ou coletivas podem existir.'),
    n('p','Datas fictícias, somente para visualizar o sistema.','hint'),
    n('p','Mandato de exemplo: '+fmt(rights.mandate.start)+' a '+fmt(rights.mandate.end)),
    n('p',rights.protection?'Garantia de emprego de exemplo: '+fmt(rights.protection.start)+' a '+fmt(rights.protection.end):'Sem período de garantia específica calculado pela designação.'),
    n('p','No acesso real, as datas virão da documentação conferida no Auditar SST. Não será calculado período sem os dados necessários.','hint'),
    n('p','Direitos: capacitação, condições e tempo para as atividades de prevenção.'+(rights.representative?'':' Acesso às atas da comissão.')),
    n('p','Base: NR-5, itens 5.3, 5.4, 5.6 e 5.7; ADCT, art. 10, II, a; TST, Tema 284.','hint'));
  topics.replaceChildren();
  for(const [q,a] of helpFor(role.value)){
   const item=n('details');item.append(n('summary',q),n('p',a));topics.append(item);
  }
 }
 role.addEventListener('change',render);render();
}
