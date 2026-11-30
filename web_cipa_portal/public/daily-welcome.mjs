// A new tip per calendar day (Brasília). Rotates through the editorial library.
export const tips=Object.freeze([
'Antes de iniciar uma atividade, confira os riscos e as medidas de proteção.',
'Uma passagem livre pode fazer toda a diferença em uma emergência.',
'Comunique condições inseguras ao responsável. Sua observação ajuda a prevenir acidentes.',
'Use os EPIs indicados para a atividade e confira seu estado de conservação.',
'Nunca retire ou neutralize as proteções de uma máquina.',
'Organização e limpeza também são medidas de prevenção.',
'Se uma tarefa parecer insegura, procure orientação antes de executá-la.',
'Conheça as saídas de emergência do seu setor.',
'Respeite as áreas isoladas e a sinalização de segurança.',
'Não improvise ferramentas, escadas ou plataformas de trabalho.',
'Reporte quase acidentes. Eles ajudam a identificar riscos antes que alguém se machuque.',
'Não obstrua extintores, hidrantes ou rotas de fuga.',
'Antes de levantar cargas, avalie o peso e solicite ajuda quando necessário.',
'Proteja sua audição nos ambientes onde há exposição a ruído.',
'Mantenha distância segura de veículos e equipamentos em movimento.',
'Leia e siga as orientações para manusear produtos químicos.',
'Não utilize equipamentos elétricos com danos aparentes. Comunique o responsável.',
'Inspecione visualmente seu equipamento antes de começar a tarefa.',
'Respeite as permissões e os procedimentos de trabalho em altura.',
'Cuide da postura e alterne posições conforme as orientações ergonômicas.',
'Converse com a equipe sobre os riscos das atividades de hoje.',
'Não tente corrigir sozinho uma condição que possa colocar você em risco.',
'Em uma emergência, siga o plano da empresa e procure um local seguro.',
'Avise sobre vazamentos e pisos escorregadios para que sejam tratados.',
'Não opere máquinas sem capacitação e autorização para a atividade.',
'Confirme os procedimentos de segurança antes de iniciar a manutenção.',
'Cuide da hidratação e siga as medidas de prevenção de exposição ao calor.',
'Pausas previstas e recuperação adequada ajudam a manter a atenção.',
'Respeite as orientações de prevenção de assédio e violência no trabalho.',
'Escute as sugestões dos colegas. Segurança é construída em equipe.',
'Confira se as proteções coletivas estão presentes antes de começar.',
'Não use o celular em atividades que exigem atenção contínua.',
'Comunique quando um EPI estiver danificado ou não se ajustar corretamente.',
'Conheça os canais de comunicação e apoio da sua empresa.',
'Antes de circular por um setor diferente, conheça suas regras de segurança.',
'Não entre em espaços confinados sem autorização e procedimentos específicos.',
'Uma decisão segura é mais importante do que terminar uma tarefa depressa.',
'Registre os encaminhamentos da CIPA e acompanhe a solução das pendências.',
'Não armazene materiais em locais destinados à circulação de pessoas.',
'Observe as condições do piso, da iluminação e dos acessos.',
'Proteja as mãos com o EPI apropriado quando indicado para a tarefa.',
'Evite distrações perto de máquinas e veículos.',
'Em caso de dúvida, procure o responsável pela atividade ou o TST.',
'Respeite a capacidade e as condições de uso dos equipamentos.',
'Confira as orientações de emergência antes de iniciar uma atividade diferente.',
'Uma boa comunicação ajuda a evitar riscos durante atividades simultâneas.',
'Não ignore alterações nas condições normais de trabalho.',
'Participe dos treinamentos e esclareça suas dúvidas.',
'Cuide da segurança dos colegas sem se expor a situações perigosas.',
'Informe sintomas ou desconfortos pelos canais de saúde ocupacional.',
'Não bloqueie sinalizações nem altere dispositivos de segurança.',
'Antes de movimentar materiais, confira se a área está livre.',
'Respeite os procedimentos para descarte e armazenamento de resíduos.',
'Observe se há risco de queda de objetos e mantenha distância de áreas isoladas.',
'Na CIPA, transforme observações em sugestões claras de prevenção.',
'Não use equipamentos com defeito. Informe a necessidade de avaliação.',
'Em caso de mudança na atividade, confira novamente os riscos.',
'Preserve a privacidade dos colegas ao registrar situações de segurança.',
'Valorize as medidas de proteção coletiva e siga os procedimentos.',
'Faça da prevenção uma prática diária, não apenas uma tarefa da reunião.'
]);
const format=new Intl.DateTimeFormat('pt-BR',{timeZone:'America/Fortaleza',year:'numeric',month:'numeric',day:'numeric'});
export function dailySafety(date=new Date()){
 const parts=Object.fromEntries(format.formatToParts(date).map(p=>[p.type,p.value]));
 const day=Math.floor(Date.UTC(Number(parts.year),Number(parts.month)-1,Number(parts.day))/86400000);
 return tips[((day%tips.length)+tips.length)%tips.length];
}
const demoNames={president:'Marcos Almeida',vice:'Ana Ribeiro',titularOrg:'Paulo Ferreira',titularEmp:'Camila Santos',suplOrg:'Rafael Lima',suplEmp:'Juliana Costa',representative:'Beatriz Souza'};
export function demoMemberName(role){return demoNames[role]||'Participante de exemplo';}
export function mountDailyWelcome(){
 const portal=document.getElementById('portal'),name=document.getElementById('name');
 if(!portal||!name||document.getElementById('dailyWelcome'))return;
 const demo=/^\/demo(?:\/|$)/.test(location.pathname);
 const home=document.getElementById('home')||name.closest('.profile')||portal;
 const el=(tag,cls)=>{const n=document.createElement(tag);if(cls)n.className=cls;return n;};
 const panel=el('section','daily-welcome');panel.id='dailyWelcome';
 const intro=el('div','daily-welcome-intro'),avatar=el('span','daily-welcome-avatar'),greeting=el('h2'),caption=el('p');intro.append(avatar,greeting,caption);
 const tip=el('div','daily-welcome-tip'),label=el('strong'),message=el('p');label.textContent='Segurança do dia';tip.append(label,message);panel.append(intro,tip);home.prepend(panel);
 const style=el('link');style.rel='stylesheet';style.href='/daily-welcome.css';document.head.append(style);
 function refresh(){
  if(portal.hidden){panel.hidden=true;greeting.textContent='';avatar.textContent='';caption.textContent='';return;}
  panel.hidden=false;
  const role=document.getElementById('learningRole');
  const full=(demo?(demoNames[role?.value]||'Camila Santos'):(name.textContent||'').split(' — ')[0]).trim();
  greeting.textContent=full?'Olá, '+full.split(/\s+/)[0]+'!':'Olá!';
  avatar.textContent=full?full.split(/\s+/).slice(0,2).map(x=>x[0]).join('').toUpperCase():'C';
  avatar.setAttribute('aria-hidden','true');
  caption.textContent=full?(demo?full+' · perfil de exemplo':full):'Bem-vindo ao Minha CIPA';
  message.textContent=dailySafety();
 }
 new MutationObserver(refresh).observe(portal,{attributes:true,attributeFilter:['hidden']});
 new MutationObserver(refresh).observe(name,{childList:true,characterData:true,subtree:true});
 document.addEventListener('change',e=>{if(e.target?.id==='learningRole')refresh();});
 document.addEventListener('visibilitychange',()=>{if(!document.hidden)refresh();});
 setInterval(()=>{if(!document.hidden&&!portal.hidden)refresh();},60000);refresh();
}
