// Synthetic data only. No network or persistence.
export const THEMES=Object.freeze({
  'Circulação e organização':['Observe corredores e saídas de um local seguro.','Comunique obstruções, piso escorregadio e materiais fora do lugar.','Sugestão de pauta: organização e rotas de circulação.'],
  'Máquinas e equipamentos':['Não toque, opere ou retire proteções de máquinas.','Comunique partes móveis acessíveis e proteções aparentemente ausentes.','Sugestão de pauta: observação segura e comunicação de riscos.'],
  'EPIs':['Observe visualmente sem se aproximar de atividade perigosa.','Comunique uso inadequado aparente; o TST avalia a proteção necessária.','Sugestão de pauta: orientação de uso, conservação e guarda.'],
  'Incêndio e emergência':['Observe acessos, sinalização e rotas sem manusear equipamentos.','Comunique extintores aparentemente obstruídos e saídas bloqueadas.','Sugestão de pauta: rotas de fuga e comunicação de emergência.'],
  'Ergonomia':['Observe dificuldades relatadas e condições visíveis de trabalho.','Não prescreva tratamento nem altere máquinas ou estações por conta própria.','Sugestão de pauta: escuta e encaminhamento das condições de trabalho.'],
  'Prevenção do assédio':['Promova respeito, escuta e orientação sobre os canais oficiais da empresa.','Não registre nomes, denúncias ou detalhes pessoais neste portal de demonstração.','Sugestão de pauta: respeito, prevenção e canais de apoio.']
});
export function validateReport(place,detail,photo){
  const p=typeof place==='string'?place.trim():'';
  const d=typeof detail==='string'?detail.trim():'';
  if(p.length<2||p.length>120||d.length<8||d.length>1200)throw Error('Informe o local e uma descrição de 8 a 1200 caracteres.');
  if(!validPhoto(photo))throw Error('Selecione uma foto de exemplo primeiro.');
  return {place:p,detail:d,photo};
}
export function validPhoto(v){
  return typeof v==='string'&&v.length<=2000000&&/^data:image\/jpeg;base64,[A-Za-z0-9+/]+={0,2}$/.test(v);
}
export function createRecord(data,id,createdAt){
  if(typeof id!=='string'||!id||!Number.isFinite(Date.parse(createdAt)))throw Error('Identificação inválida.');
  return {...validateReport(data.place,data.detail,data.photo),id,createdAt,status:'Registrado na demonstração',after:null};
}
export function attachCorrection(record,photo){
  if(!record||!validPhoto(photo))throw Error('Selecione uma foto válida de exemplo.');
  return {...record,after:photo,status:'Correção simulada — aguardando conferência'};
}
export function filterRecords(records,query='',status='all'){
  const norm=s=>String(s??'').normalize('NFD').replace(/[\u0300-\u036f]/g,'').toLowerCase();
  const q=norm(query).trim();
  return records.filter(r=>(!q||norm(r.place+' '+r.detail).includes(q))&&
    (status==='all'||(status==='before'&&!r.after)||(status==='after'&&!!r.after)));
}
export function minuteDraft(theme,discussion,actions){
  if(!Object.hasOwn(THEMES,theme))throw Error('Selecione um tema.');
  const d=String(discussion??'').trim(),a=String(actions??'').trim();
  if(d.length<8||d.length>1200||a.length<8||a.length>1200)throw Error('Preencha discussão e encaminhamentos (8 a 1200 caracteres cada).');
  return ['RASCUNHO DE DEMONSTRAÇÃO — NÃO É ATA OFICIAL','Tema: '+theme,'Discussão: '+d,'Encaminhamentos propostos: '+a,
    'Responsáveis e prazos: a definir na reunião.','Presenças e assinaturas: devem ser conferidas e formalizadas.'].join('\n\n');
}
export function demoCalendar(){
  return ['BEGIN:VCALENDAR','VERSION:2.0','PRODID:-//Minha CIPA//Demonstracao//PT-BR','CALSCALE:GREGORIAN',
    'BEGIN:VEVENT','UID:minha-cipa-demonstracao-20261210','DTSTAMP:20261130T180000Z','DTSTART:20261210T120000Z','DTEND:20261210T130000Z',
    'SUMMARY:EXEMPLO - Reuniao CIPA','DESCRIPTION:Evento ficticio de demonstracao. Nao representa convocacao real.',
    'BEGIN:VALARM','TRIGGER:-PT15M','ACTION:DISPLAY','DESCRIPTION:Lembrete de exemplo','END:VALARM','END:VEVENT','END:VCALENDAR',''].join('\r\n');
}
