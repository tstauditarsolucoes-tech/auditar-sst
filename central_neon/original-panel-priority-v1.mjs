// UI-only priority dashboard on the existing original company panel.
export function ncPriority(value){
 const p=String(value??'').trim().normalize('NFD').replace(/[\u0300-\u036f]/g,'').toLowerCase();
 if(['critical','imediata','imediato','critica','critico','grave'].includes(p))return 'critical';
 if(['high','alta','alto'].includes(p))return 'high';
 if(['medium','media','medio'].includes(p))return 'medium';
 if(['low','baixa','baixo'].includes(p))return 'low';
 return 'unknown';
}
export function ncStatus(value){
 const p=String(value??'').trim().normalize('NFD').replace(/[\u0300-\u036f]/g,'').toLowerCase().replace(/[_-]/g,' ');
 if(/resolvid|concluid|^resolved$/.test(p))return 'resolved';
 if(/aguard|validacao|awaiting validation/.test(p))return 'awaiting';
 if(/andamento|em tratamento/.test(p))return 'doing';
 if(/pendente|abert|^open$/.test(p))return 'open';
 return 'unknown';
}
export function ncFiltered(rows,priority='all',status='all',search=''){
 const normalized=s=>String(s??'').normalize('NFD').replace(/[\u0300-\u036f]/g,'').toLowerCase();
 const q=normalized(search).trim();
 const order=['critical','high','medium','low','unknown'];
 return rows.filter(r=>(priority==='all'||ncPriority(r.priority)===priority)&&(status==='all'||(status==='active'?['open','doing','awaiting'].includes(ncStatus(r.status)):ncStatus(r.status)===status))&&(!q||normalized([r.title,r.description,r.recommendation,r.sector,r.site,r.responsible].join(' ')).includes(q))).sort((a,b)=>order.indexOf(ncPriority(a.priority))-order.indexOf(ncPriority(b.priority))||String(a.dueDate||'9999').localeCompare(String(b.dueDate||'9999')));
}
function renderNcCenter(company,shell){
 if(!company.permissions||company.permissions.naoConformidades!==true||!v5On(company,'safetyObservations'))return;
 const categories=[['critical','Imediata'],['high','Alta'],['medium','Média'],['low','Baixa'],['unknown','Sem classificação']];
 const statusLabels={open:'Pendente',doing:'Em andamento',awaiting:'Aguardando validação',resolved:'Resolvida',unknown:'Situação não informada'};
 const loaded=Array.isArray(company.nonConformities)&&company.dataLevel!=='summary';
 const rows=loaded?company.nonConformities:[];
 const wrap=vMark(vNode('section','nc20-center'),'safety'),home=vMark(vNode('section','nc20-home'),'overview');
 const title=vNode('div','nc20-heading');title.append(vNode('h2','','Não conformidades'),vNode('p','','Classificação, recomendações e situação de cada ocorrência.'));wrap.append(title);
 const overview=vNode('div','nc20-heading');overview.append(vNode('h2','','Prioridades de SST'),vNode('p','','Pendências abertas e em acompanhamento nos registros carregados.'));home.append(overview);
 if(!loaded){wrap.append(vNode('p','muted','Dados detalhados ainda não carregados. Atualize o painel para consultar.'));home.append(vNode('p','muted','Classificações ainda não carregadas.'));shell.append(home,wrap);return;}
 const cards=vNode('div','nc20-grid'),controls=vNode('div','nc20-controls');
 const makeSelect=(label,options)=>{const box=vNode('label','nc20-field',label),select=document.createElement('select');options.forEach(([value,label])=>select.append(new Option(label,value)));box.append(select);controls.append(box);return select;};
 const priority=makeSelect('Classificação',[['all','Todas'],...categories]);
 const status=makeSelect('Situação',[['all','Todas'],['active','Em acompanhamento'],...Object.entries(statusLabels)]);
 const field=vNode('label','nc20-field','Buscar ocorrência ou setor'),search=document.createElement('input');search.type='search';search.placeholder='Digite para pesquisar';field.append(search);controls.append(field);
 const list=vNode('div','nc20-list'),count=vNode('p','nc20-count');count.setAttribute('aria-live','polite');
 const more=vButton('Mostrar mais',()=>{limit+=20;draw();},'secondary');let limit=20;
 const draw=()=>{const matches=ncFiltered(rows,priority.value,status.value,search.value);list.replaceChildren();count.textContent=matches.length+' de '+rows.length+' registros carregados';matches.slice(0,limit).forEach(r=>{
 const item=vNode('article','nc20-item'),top=vNode('div','nc20-item-top'),key=ncPriority(r.priority),st=ncStatus(r.status);
 top.append(vNode('span','nc20-priority nc20-'+key,categories.find(x=>x[0]===key)[1]),vNode('span','nc20-status',statusLabels[st]));
 item.append(top,vNode('h3','',r.title||'Ocorrência sem título'));
 const meta=[r.sector||r.site,r.responsible&&'Responsável: '+r.responsible,r.dueDate&&'Prazo: '+formatPortalDate(r.dueDate)].filter(Boolean).join(' • ');
 if(meta)item.append(vNode('p','nc20-meta',meta));
 const detail=vNode('details','nc20-details');detail.append(vNode('summary','','Ver detalhes e recomendação'),vNode('p','',r.description||'Descrição não publicada.'),vNode('b','','Recomendação'),vNode('p','',r.recommendation||r.action||'Recomendação não publicada.'));item.append(detail);list.append(item);
 });if(!matches.length)list.append(vNode('p','nc20-empty','Nenhum registro corresponde aos filtros.'));more.hidden=matches.length<=limit;};
 const reset=()=>{limit=20;draw();};priority.onchange=reset;status.onchange=reset;search.oninput=reset;
 categories.forEach(([key,label])=>{const n=ncFiltered(rows,key,'active').length;if(key==='unknown'&&!n)return;const b=vButton('',()=>{priority.value=key;status.value='active';search.value='';reset();vSectionJump('safety');},'nc20-card nc20-'+key);b.append(vNode('span','',label),vNode('strong','',n),vNode('small','','Ver pendências'));cards.append(b);});
 home.append(cards,vNode('p','nc20-meta','Contagem do conjunto carregado (até 200 registros na API atual); não é o total histórico nem um índice de conformidade.'));
 wrap.append(controls,vButton('Limpar filtros',()=>{priority.value='all';status.value='all';search.value='';reset();},'secondary'),count,list,more);
 if(rows.length>=200)wrap.append(vNode('p','nc20-meta','Limite de 200 registros atingido. A consulta paginada completa ainda não está disponível neste painel.'));
 shell.append(home,wrap);draw();
}
export function patchOriginalPriority(source){
 const crlf=source.includes('\r\n');const eol=s=>crlf?s.replace(/\n/g,'\r\n'):s;
 const patch=(a,b)=>{a=eol(a);if(source.split(a).length!==2)throw Error('original_priority_anchor_mismatch');source=source.replace(a,()=>eol(b));};
 patch('function renderCompany(company){',[ncPriority,ncStatus,ncFiltered,renderNcCenter].map(f=>f.toString()).join('\n')+'\nfunction renderCompany(company){');
 patch(" const order=v54Order(c),buttons=[...document.querySelectorAll('.portal-nav nav [data-portal-nav]')],nav=buttons[0]&&buttons[0].parentElement;"," const safetyLabel=document.querySelector('#navSafety span');if(safetyLabel)safetyLabel.textContent=c.permissions&&c.permissions.naoConformidades===true?'Não conformidades':'Segurança observada';\n const order=v54Order(c),buttons=[...document.querySelectorAll('.portal-nav nav [data-portal-nav]')],nav=buttons[0]&&buttons[0].parentElement;");
 patch(' shell.append(v56HomeDashboard(company));',' renderNcCenter(company,shell);\n shell.append(v56HomeDashboard(company));');
 patch(" const priority=v=>/cr[ií]tic|imediat/.test(v)?0:/alta/.test(v)?1:/m[eé]dia/.test(v)?2:3;"," const priority=v=>['critical','high','medium','low','unknown'].indexOf(ncPriority(v));");
 patch("row.append(vNode('span','severity '+(high?'high':''),high?'ALTA':'ATENÇÃO'));","row.append(vNode('span','severity nc20-'+ncPriority(r.priority),({critical:'IMEDIATA',high:'ALTA',medium:'MÉDIA',low:'BAIXA',unknown:'NÃO CLASSIFICADA'})[ncPriority(r.priority)]));");
 return source;
}
