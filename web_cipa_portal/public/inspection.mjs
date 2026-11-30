// Same visual observation guides as the existing Android member client.
export const questions=Object.freeze({
  "Organização e circulação": [
    "Existem obstáculos nas passagens de circulação?",
    "Há piso escorregadio ou abertura sem proteção visível?",
    "Há saída ou rota de emergência obstruída?"
  ],
  "Máquinas e equipamentos": [
    "Há parte móvel de máquina acessível sem proteção aparente?",
    "Há cabos, tomadas ou painéis com dano visível?",
    "Há pessoas perto de máquinas sem separação aparente?"
  ],
  "Incêndio e emergência": [
    "Há extintor com acesso obstruído?",
    "Há placa de emergência ilegível ou danificada?",
    "Há saída de emergência sem acesso livre?"
  ],
  "Ambiente e proteção": [
    "Há atividade observada com proteção pessoal aparentemente ausente?",
    "Há poeira, fumaça ou calor incomum percebido de local seguro?",
    "Há materiais empilhados com risco aparente de queda?"
  ],
  "Panificação": [
    "Há máquina com proteção aparentemente ausente?",
    "Há piso escorregadio ou passagem obstruída?",
    "Há extintor com acesso bloqueado?"
  ],
  "Cerâmica": [
    "Há correia ou parte móvel acessível sem proteção visível?",
    "Há passagem perto do forno sem barreira ou aviso visível?",
    "Há canaleta ou abertura sem proteção aparente?"
  ],
  "Construção civil": [
    "Há abertura ou borda elevada sem proteção visível?",
    "Há andaime com peça solta ou base aparentemente instável?",
    "Há circulação com materiais ou entulho obstruindo o caminho?"
  ],
  "Laticínios": [
    "Há máquina com proteção visivelmente ausente?",
    "Há piso molhado na passagem?",
    "Há painel ou cabo elétrico com dano visível?"
  ],
  "Logística e depósitos": [
    "Há materiais empilhados com risco aparente de queda?",
    "Há pedestres circulando perto de veículos sem separação?",
    "Há paletes danificados ou passagens obstruídas?"
  ],
  "Limpeza urbana": [
    "Há operação de veículo sem sinalização aparente?",
    "Há área de trabalho sem isolamento visível de pedestres?",
    "Há ferramentas com proteção aparentemente ausente?"
  ],
  "Comércio e escritórios": [
    "Há saída de emergência bloqueada?",
    "Há cabo elétrico danificado ou tomada com dano visível?",
    "Há piso ou escada com risco aparente de escorregão?"
  ]
});
export const help=Object.freeze({
  "Organização e circulação": "Observe corredores, pisos e saídas sem entrar em áreas restritas.",
  "Máquinas e equipamentos": "Olhe de longe: nunca toque na máquina nem remova proteção.",
  "Incêndio e emergência": "Observe o acesso e a identificação, sem manusear equipamentos.",
  "Ambiente e proteção": "Não se exponha a poeira, calor, ruído ou áreas de movimentação.",
  "Panificação": "Veja máquinas e piso apenas de onde já é permitido circular.",
  "Cerâmica": "Não se aproxime de partes móveis nem entre sob ou dentro do forno.",
  "Construção civil": "Não suba em andaimes ou escadas para conferir uma situação.",
  "Laticínios": "Não abra painéis nem teste sensores ou proteções de máquinas.",
  "Logística e depósitos": "Mantenha distância de empilhadeiras e cargas elevadas.",
  "Limpeza urbana": "Não se aproxime de veículos em manobra ou áreas isoladas.",
  "Comércio e escritórios": "Não toque em instalações elétricas e mantenha rotas livres."
});
export const answers=Object.freeze(['Sim','Não','Não sei/não verifiquei']);
export function scopedRows(rows,p,privateRows=true){
  return (Array.isArray(rows)?rows:[]).filter(r=>r&&typeof r.id==='string'&&r.id&&r.companyId===p.companyId&&
    r.mandateId===p.mandateId&&(privateRows?r.assignedMemberId===p.memberId:r.visibleToAllMembers===true)).slice(0,100);
}
export function scheduleCategory(row){
  const name=typeof row?.title==='string'?row.title.replace(/^Vistoria: /,''):'';
  return Object.hasOwn(questions,name)?name:'';
}
export function canStartSchedule(row){
  return row?.status==='Programada'&&typeof row.id==='string'&&/^cipa-inspection-[A-Za-z0-9_-]+$/.test(row.id)&&!!scheduleCategory(row);
}
export function canReportTask(row){
  return typeof row?.id==='string'&&!!row.id&&!['Resolvida','Concluída','Cancelada','Cancelado','Encerrada'].includes(row.status);
}
export function inspectionSummary({place,category,responses,observation=''}){
  const safePlace=typeof place==='string'?place.trim():'';
  const note=typeof observation==='string'?observation.trim():'';
  if(safePlace.length<2||safePlace.length>120)throw Error('Informe o local da vistoria (2 a 120 caracteres).');
  if(!Object.hasOwn(questions,category)||!Array.isArray(responses)||responses.length!==3||
      !responses.every(a=>answers.includes(a)))throw Error('Responda as três perguntas.');
  if(note.length>250)throw Error('Limite de 250 caracteres na observação.');
  const count=responses.filter(a=>a==='Sim').length;
  const unknown=responses.filter(a=>a==='Não sei/não verifiquei').length;
  const summary=['VISTORIA ORIENTADA DA CIPA — OBSERVAÇÃO VISUAL','Setor/local: '+safePlace,'Tema: '+category,
    'Situações informadas para conferência: '+count+'. Respostas não verificadas: '+unknown+'.',
    ...questions[category].map((q,i)=>q+' Resposta: '+responses[i]+'.'),
    ...(note?['Observação do membro: '+note]:[]),
    'Registro encaminhado para conferência técnica; respostas não comprovam conformidade, não constituem laudo e não encerram ações.'].join('\n');
  if(summary.length>1200)throw Error('Registro ultrapassa limite do servidor.');
  return summary;
}
