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
 return rows.filter(r=>(priority==='all'||ncPriority(r.priority)===priority)&&(status==='all'||(status==='active'?['open','doing','awaiting'].includes(ncStatus(r.status)):status==='overdue'?nc24Overdue(r):ncStatus(r.status)===status))&&(!q||normalized([r.title,r.description,r.recommendation,r.sector,r.site,r.responsible].join(' ')).includes(q))).sort((a,b)=>order.indexOf(ncPriority(a.priority))-order.indexOf(ncPriority(b.priority))||String(a.dueDate||'9999').localeCompare(String(b.dueDate||'9999')));
}
function nc24GroupNav(){
 const nav=document.querySelector('.portal-nav nav');if(!nav)return;
 nav.querySelectorAll('.nc24-nav-label').forEach(n=>n.remove());
 if(portalMode!=='individual')return;
 const buttons=[...nav.querySelectorAll('[data-portal-nav]')];
 const sections=[['Visão geral',['overview']],['Gestão de segurança',['safety','actions','corrections','photoEvidence','incidents']],['Acompanhamento',['activities','training','reports','documents','agenda','history']],['Comunicação',['requests']],['Organização',['units','groups','cipa']]];
 const used=new Set();
 for(const [label,keys] of sections){
  const items=buttons.filter(b=>keys.includes(b.dataset.portalNav));
  if(!items.length)continue;
  const heading=vNode('div','nc24-nav-label',label);heading.setAttribute('aria-hidden','true');
  heading.dataset.nc24Group=keys[0];
  nav.append(heading,...items);items.forEach(b=>used.add(b));
 }
 buttons.filter(b=>!used.has(b)).forEach(b=>nav.append(b));
}
function nc24Overdue(r,now=Date.now()){
 const due=Date.parse(r.dueDate||'');
 return ['open','doing'].includes(ncStatus(r.status))&&Number.isFinite(due)&&due<now;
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
 const status=makeSelect('Situação',[['all','Todas'],['active','Em acompanhamento'],['overdue','Prazo vencido'],...Object.entries(statusLabels)]);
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
 const counts={open:0,doing:0,awaiting:0,resolved:0,unknown:0};
 rows.forEach(r=>counts[ncStatus(r.status)]++);
 const known=rows.length-counts.unknown;
 const rate=known?Math.round(100*counts.resolved/known):null;
 const hero=vNode('div','nc23-hero'),heroCopy=vNode('div','nc23-hero-copy');
 heroCopy.append(vNode('span','nc23-eyebrow','AUDITAR SST • GESTÃO DE SEGURANÇA'),vNode('h2','',company.name||'Sua empresa'),vNode('p','','Acompanhe as adequações, prioridades e próximos passos em um só lugar.'));
 const date=vNode('small','nc23-updated',company.updatedAt?'Última publicação: '+formatPortalDate(company.updatedAt):'Data da publicação não informada');
 heroCopy.append(date);
 const resolution=vNode('div','nc23-resolution');
 resolution.append(vNode('span','','Taxa de resolução'),vNode('strong','',rate===null?'—':rate+'%'),vNode('small','','Dos registros carregados com situação conhecida'));
 const progress=vNode('progress','nc23-progress');progress.max=100;progress.value=rate===null?0:rate;progress.setAttribute('aria-label','Taxa de resolução dos registros carregados');
 if(rate!==null)resolution.append(progress);
 hero.append(heroCopy,resolution);
 const openFilter=(p,s)=>{priority.value=p;status.value=s;search.value='';reset();vSectionJump('safety');};
 const stats=vNode('div','nc23-stats');
 [['Todas as ocorrências',rows.length,'all','all','total'],['Em acompanhamento',counts.open+counts.doing+counts.awaiting,'all','active','pending'],['Aguardando validação',counts.awaiting,'all','awaiting','waiting'],['Resolvidas',counts.resolved,'all','resolved','done']].forEach(([label,n,p,s,kind])=>{
  const card=vButton('',()=>openFilter(p,s),'nc23-stat nc23-'+kind);
  card.append(vNode('span','',label),vNode('strong','',n),vNode('small','','Consultar registros'));stats.append(card);
 });
 const quick=vNode('div','nc23-quick'),quickTitle=vNode('h3','','Acessos rápidos');quick.append(quickTitle);
 const quickGrid=vNode('div','nc23-quick-grid');
 [['safety','Não conformidades','Consultar prioridades','safetyObservations','naoConformidades','!'],['actions','Plano de melhorias','Acompanhar adequações','actions','naoConformidades','✓'],['corrections','Correções','Ver evidências e validações','corrections','acoesCorretivas','↗'],['reports','Relatórios','Consultar publicações','reports','relatorios','▤']].forEach(([view,label,hint,module,permission,symbol])=>{
  if(company.permissions[permission]!==true||!v5On(company,module))return;
  const button=vButton('',()=>vSectionJump(view),'nc23-quick-button');const copy=vNode('span','nc23-quick-copy');
  copy.append(vNode('b','',label),vNode('small','',hint));button.append(vNode('span','nc23-quick-icon',symbol),copy,vNode('span','nc23-arrow','›'));quickGrid.append(button);
 });
 quick.append(quickGrid);
 const attention=vNode('div','nc23-attention');attention.append(vNode('h3','','Prioridades que exigem acompanhamento'));
 const urgent=ncFiltered(rows,'all','active').filter(r=>['critical','high'].includes(ncPriority(r.priority))).slice(0,4);
 if(!urgent.length)attention.append(vNode('p','nc20-meta','Nenhuma ocorrência imediata ou alta em acompanhamento nos registros carregados.'));
 urgent.forEach(r=>{const k=ncPriority(r.priority);const item=vButton('',()=>openFilter(k,'active'),'nc23-attention-item');item.append(vNode('span','nc20-priority nc20-'+k,k==='critical'?'Imediata':'Alta'),vNode('strong','',r.title||'Ocorrência sem título'),vNode('span','nc23-arrow','›'));attention.append(item);});
 const note=vNode('p','nc20-meta','Indicadores dos registros carregados (até 200). A taxa de resolução não representa conformidade legal.');
 const analysis=vNode('div','nc24-analysis');
 const chart=vNode('section','nc24-chart');chart.append(vNode('h3','','Distribuição das pendências'),vNode('p','nc20-meta','Por classificação, nos registros carregados'));
 const active=ncFiltered(rows,'all','active'),chartTotal=active.length;
 categories.forEach(([key,label])=>{
  const n=active.filter(r=>ncPriority(r.priority)===key).length;if(key==='unknown'&&!n)return;
  const line=vButton('',()=>openFilter(key,'active'),'nc24-bar-row nc20-'+key);
  const track=vNode('progress','nc24-bar');track.max=Math.max(chartTotal,1);track.value=n;track.setAttribute('aria-label',label+': '+n);
  line.append(vNode('span','',label),track,vNode('b','',n));chart.append(line);
 });
 const alerts=vNode('section','nc24-alerts');alerts.append(vNode('h3','','Central de alertas'),vNode('p','nc20-meta','Situação atual • calculada a partir dos registros carregados'));
 const alertRows=[['critical','active','Imediatas em acompanhamento',active.filter(r=>ncPriority(r.priority)==='critical').length,'critical'],['all','overdue','Prazos vencidos',rows.filter(r=>nc24Overdue(r)).length,'overdue'],['all','awaiting','Aguardando validação',counts.awaiting,'waiting']];
 alertRows.forEach(([p,s,label,n,k])=>{const b=vButton('',()=>openFilter(p,s),'nc24-alert nc24-alert-'+k);b.append(vNode('span','',label),vNode('strong','',n),vNode('span','nc23-arrow','›'));alerts.append(b);});
 alerts.append(vNode('small','nc20-meta','Alertas informativos no painel; não são notificações enviadas por e-mail ou celular.'));
 analysis.append(chart,alerts);
 home.replaceChildren(hero,stats,overview,cards,analysis,quick,attention,note);
 wrap.append(controls,vButton('Limpar filtros',()=>{priority.value='all';status.value='all';search.value='';reset();},'secondary'),count,list,more);
 if(rows.length>=200)wrap.append(vNode('p','nc20-meta','Limite de 200 registros atingido. A consulta paginada completa ainda não está disponível neste painel.'));
 shell.append(home,wrap);draw();
}
// Literal browser code is not rewritten by the server bundler; do not serialize minified functions.
const browserPrioritySource="function ncPriority(value){\n const p=String(value??'').trim().normalize('NFD').replace(/[\\u0300-\\u036f]/g,'').toLowerCase();\n if(['critical','imediata','imediato','critica','critico','grave'].includes(p))return 'critical';\n if(['high','alta','alto'].includes(p))return 'high';\n if(['medium','media','medio'].includes(p))return 'medium';\n if(['low','baixa','baixo'].includes(p))return 'low';\n return 'unknown';\n}\nfunction ncStatus(value){\n const p=String(value??'').trim().normalize('NFD').replace(/[\\u0300-\\u036f]/g,'').toLowerCase().replace(/[_-]/g,' ');\n if(/resolvid|concluid|^resolved$/.test(p))return 'resolved';\n if(/aguard|validacao|awaiting validation/.test(p))return 'awaiting';\n if(/andamento|em tratamento/.test(p))return 'doing';\n if(/pendente|abert|^open$/.test(p))return 'open';\n return 'unknown';\n}\nfunction ncFiltered(rows,priority='all',status='all',search=''){\n const normalized=s=>String(s??'').normalize('NFD').replace(/[\\u0300-\\u036f]/g,'').toLowerCase();\n const q=normalized(search).trim();\n const order=['critical','high','medium','low','unknown'];\n return rows.filter(r=>(priority==='all'||ncPriority(r.priority)===priority)&&(status==='all'||(status==='active'?['open','doing','awaiting'].includes(ncStatus(r.status)):status==='overdue'?nc24Overdue(r):ncStatus(r.status)===status))&&(!q||normalized([r.title,r.description,r.recommendation,r.sector,r.site,r.responsible].join(' ')).includes(q))).sort((a,b)=>order.indexOf(ncPriority(a.priority))-order.indexOf(ncPriority(b.priority))||String(a.dueDate||'9999').localeCompare(String(b.dueDate||'9999')));\n}\nfunction nc24GroupNav(){\n const nav=document.querySelector('.portal-nav nav');if(!nav)return;\n nav.querySelectorAll('.nc24-nav-label').forEach(n=>n.remove());\n if(portalMode!=='individual')return;\n const buttons=[...nav.querySelectorAll('[data-portal-nav]')];\n const sections=[['Visão geral',['overview']],['Gestão de segurança',['safety','actions','corrections','photoEvidence','incidents']],['Acompanhamento',['activities','training','reports','documents','agenda','history']],['Comunicação',['requests']],['Organização',['units','groups','cipa']]];\n const used=new Set();\n for(const [label,keys] of sections){\n  const items=buttons.filter(b=>keys.includes(b.dataset.portalNav));\n  if(!items.length)continue;\n  const heading=vNode('div','nc24-nav-label',label);heading.setAttribute('aria-hidden','true');\n  heading.dataset.nc24Group=keys[0];\n  nav.append(heading,...items);items.forEach(b=>used.add(b));\n }\n buttons.filter(b=>!used.has(b)).forEach(b=>nav.append(b));\n}\nfunction nc24Overdue(r,now=Date.now()){\n const due=Date.parse(r.dueDate||'');\n return ['open','doing'].includes(ncStatus(r.status))&&Number.isFinite(due)&&due<now;\n}\nfunction renderNcCenter(company,shell){\n if(!company.permissions||company.permissions.naoConformidades!==true||!v5On(company,'safetyObservations'))return;\n const categories=[['critical','Imediata'],['high','Alta'],['medium','Média'],['low','Baixa'],['unknown','Sem classificação']];\n const statusLabels={open:'Pendente',doing:'Em andamento',awaiting:'Aguardando validação',resolved:'Resolvida',unknown:'Situação não informada'};\n const loaded=Array.isArray(company.nonConformities)&&company.dataLevel!=='summary';\n const rows=loaded?company.nonConformities:[];\n const wrap=vMark(vNode('section','nc20-center'),'safety'),home=vMark(vNode('section','nc20-home'),'overview');\n const title=vNode('div','nc20-heading');title.append(vNode('h2','','Não conformidades'),vNode('p','','Classificação, recomendações e situação de cada ocorrência.'));wrap.append(title);\n const overview=vNode('div','nc20-heading');overview.append(vNode('h2','','Prioridades de SST'),vNode('p','','Pendências abertas e em acompanhamento nos registros carregados.'));home.append(overview);\n if(!loaded){wrap.append(vNode('p','muted','Dados detalhados ainda não carregados. Atualize o painel para consultar.'));home.append(vNode('p','muted','Classificações ainda não carregadas.'));shell.append(home,wrap);return;}\n const cards=vNode('div','nc20-grid'),controls=vNode('div','nc20-controls');\n const makeSelect=(label,options)=>{const box=vNode('label','nc20-field',label),select=document.createElement('select');options.forEach(([value,label])=>select.append(new Option(label,value)));box.append(select);controls.append(box);return select;};\n const priority=makeSelect('Classificação',[['all','Todas'],...categories]);\n const status=makeSelect('Situação',[['all','Todas'],['active','Em acompanhamento'],['overdue','Prazo vencido'],...Object.entries(statusLabels)]);\n const field=vNode('label','nc20-field','Buscar ocorrência ou setor'),search=document.createElement('input');search.type='search';search.placeholder='Digite para pesquisar';field.append(search);controls.append(field);\n const list=vNode('div','nc20-list'),count=vNode('p','nc20-count');count.setAttribute('aria-live','polite');\n const more=vButton('Mostrar mais',()=>{limit+=20;draw();},'secondary');let limit=20;\n const draw=()=>{const matches=ncFiltered(rows,priority.value,status.value,search.value);list.replaceChildren();count.textContent=matches.length+' de '+rows.length+' registros carregados';matches.slice(0,limit).forEach(r=>{\n const item=vNode('article','nc20-item'),top=vNode('div','nc20-item-top'),key=ncPriority(r.priority),st=ncStatus(r.status);\n top.append(vNode('span','nc20-priority nc20-'+key,categories.find(x=>x[0]===key)[1]),vNode('span','nc20-status',statusLabels[st]));\n item.append(top,vNode('h3','',r.title||'Ocorrência sem título'));\n const meta=[r.sector||r.site,r.responsible&&'Responsável: '+r.responsible,r.dueDate&&'Prazo: '+formatPortalDate(r.dueDate)].filter(Boolean).join(' • ');\n if(meta)item.append(vNode('p','nc20-meta',meta));\n const detail=vNode('details','nc20-details');detail.append(vNode('summary','','Ver detalhes e recomendação'),vNode('p','',r.description||'Descrição não publicada.'),vNode('b','','Recomendação'),vNode('p','',r.recommendation||r.action||'Recomendação não publicada.'));item.append(detail);list.append(item);\n });if(!matches.length)list.append(vNode('p','nc20-empty','Nenhum registro corresponde aos filtros.'));more.hidden=matches.length<=limit;};\n const reset=()=>{limit=20;draw();};priority.onchange=reset;status.onchange=reset;search.oninput=reset;\n categories.forEach(([key,label])=>{const n=ncFiltered(rows,key,'active').length;if(key==='unknown'&&!n)return;const b=vButton('',()=>{priority.value=key;status.value='active';search.value='';reset();vSectionJump('safety');},'nc20-card nc20-'+key);b.append(vNode('span','',label),vNode('strong','',n),vNode('small','','Ver pendências'));cards.append(b);});\n const counts={open:0,doing:0,awaiting:0,resolved:0,unknown:0};\n rows.forEach(r=>counts[ncStatus(r.status)]++);\n const known=rows.length-counts.unknown;\n const rate=known?Math.round(100*counts.resolved/known):null;\n const hero=vNode('div','nc23-hero'),heroCopy=vNode('div','nc23-hero-copy');\n heroCopy.append(vNode('span','nc23-eyebrow','AUDITAR SST • GESTÃO DE SEGURANÇA'),vNode('h2','',company.name||'Sua empresa'),vNode('p','','Acompanhe as adequações, prioridades e próximos passos em um só lugar.'));\n const date=vNode('small','nc23-updated',company.updatedAt?'Última publicação: '+formatPortalDate(company.updatedAt):'Data da publicação não informada');\n heroCopy.append(date);\n const resolution=vNode('div','nc23-resolution');\n resolution.append(vNode('span','','Taxa de resolução'),vNode('strong','',rate===null?'—':rate+'%'),vNode('small','','Dos registros carregados com situação conhecida'));\n const progress=vNode('progress','nc23-progress');progress.max=100;progress.value=rate===null?0:rate;progress.setAttribute('aria-label','Taxa de resolução dos registros carregados');\n if(rate!==null)resolution.append(progress);\n hero.append(heroCopy,resolution);\n const openFilter=(p,s)=>{priority.value=p;status.value=s;search.value='';reset();vSectionJump('safety');};\n const stats=vNode('div','nc23-stats');\n [['Todas as ocorrências',rows.length,'all','all','total'],['Em acompanhamento',counts.open+counts.doing+counts.awaiting,'all','active','pending'],['Aguardando validação',counts.awaiting,'all','awaiting','waiting'],['Resolvidas',counts.resolved,'all','resolved','done']].forEach(([label,n,p,s,kind])=>{\n  const card=vButton('',()=>openFilter(p,s),'nc23-stat nc23-'+kind);\n  card.append(vNode('span','',label),vNode('strong','',n),vNode('small','','Consultar registros'));stats.append(card);\n });\n const quick=vNode('div','nc23-quick'),quickTitle=vNode('h3','','Acessos rápidos');quick.append(quickTitle);\n const quickGrid=vNode('div','nc23-quick-grid');\n [['safety','Não conformidades','Consultar prioridades','safetyObservations','naoConformidades','!'],['actions','Plano de melhorias','Acompanhar adequações','actions','naoConformidades','✓'],['corrections','Correções','Ver evidências e validações','corrections','acoesCorretivas','↗'],['reports','Relatórios','Consultar publicações','reports','relatorios','▤']].forEach(([view,label,hint,module,permission,symbol])=>{\n  if(company.permissions[permission]!==true||!v5On(company,module))return;\n  const button=vButton('',()=>vSectionJump(view),'nc23-quick-button');const copy=vNode('span','nc23-quick-copy');\n  copy.append(vNode('b','',label),vNode('small','',hint));button.append(vNode('span','nc23-quick-icon',symbol),copy,vNode('span','nc23-arrow','›'));quickGrid.append(button);\n });\n quick.append(quickGrid);\n const attention=vNode('div','nc23-attention');attention.append(vNode('h3','','Prioridades que exigem acompanhamento'));\n const urgent=ncFiltered(rows,'all','active').filter(r=>['critical','high'].includes(ncPriority(r.priority))).slice(0,4);\n if(!urgent.length)attention.append(vNode('p','nc20-meta','Nenhuma ocorrência imediata ou alta em acompanhamento nos registros carregados.'));\n urgent.forEach(r=>{const k=ncPriority(r.priority);const item=vButton('',()=>openFilter(k,'active'),'nc23-attention-item');item.append(vNode('span','nc20-priority nc20-'+k,k==='critical'?'Imediata':'Alta'),vNode('strong','',r.title||'Ocorrência sem título'),vNode('span','nc23-arrow','›'));attention.append(item);});\n const note=vNode('p','nc20-meta','Indicadores dos registros carregados (até 200). A taxa de resolução não representa conformidade legal.');\n const analysis=vNode('div','nc24-analysis');\n const chart=vNode('section','nc24-chart');chart.append(vNode('h3','','Distribuição das pendências'),vNode('p','nc20-meta','Por classificação, nos registros carregados'));\n const active=ncFiltered(rows,'all','active'),chartTotal=active.length;\n categories.forEach(([key,label])=>{\n  const n=active.filter(r=>ncPriority(r.priority)===key).length;if(key==='unknown'&&!n)return;\n  const line=vButton('',()=>openFilter(key,'active'),'nc24-bar-row nc20-'+key);\n  const track=vNode('progress','nc24-bar');track.max=Math.max(chartTotal,1);track.value=n;track.setAttribute('aria-label',label+': '+n);\n  line.append(vNode('span','',label),track,vNode('b','',n));chart.append(line);\n });\n const alerts=vNode('section','nc24-alerts');alerts.append(vNode('h3','','Central de alertas'),vNode('p','nc20-meta','Situação atual • calculada a partir dos registros carregados'));\n const alertRows=[['critical','active','Imediatas em acompanhamento',active.filter(r=>ncPriority(r.priority)==='critical').length,'critical'],['all','overdue','Prazos vencidos',rows.filter(r=>nc24Overdue(r)).length,'overdue'],['all','awaiting','Aguardando validação',counts.awaiting,'waiting']];\n alertRows.forEach(([p,s,label,n,k])=>{const b=vButton('',()=>openFilter(p,s),'nc24-alert nc24-alert-'+k);b.append(vNode('span','',label),vNode('strong','',n),vNode('span','nc23-arrow','›'));alerts.append(b);});\n alerts.append(vNode('small','nc20-meta','Alertas informativos no painel; não são notificações enviadas por e-mail ou celular.'));\n analysis.append(chart,alerts);\n home.replaceChildren(hero,stats,overview,cards,analysis,quick,attention,note);\n wrap.append(controls,vButton('Limpar filtros',()=>{priority.value='all';status.value='all';search.value='';reset();},'secondary'),count,list,more);\n if(rows.length>=200)wrap.append(vNode('p','nc20-meta','Limite de 200 registros atingido. A consulta paginada completa ainda não está disponível neste painel.'));\n shell.append(home,wrap);draw();\n}";
export function patchOriginalPriority(source){
 const crlf=source.includes('\r\n');const eol=s=>crlf?s.replace(/\n/g,'\r\n'):s;
 const patch=(a,b)=>{a=eol(a);if(source.split(a).length!==2)throw Error('original_priority_anchor_mismatch');source=source.replace(a,()=>eol(b));};
 patch('function renderCompany(company){',browserPrioritySource+'\nfunction renderCompany(company){');
 patch(" const order=v54Order(c),buttons=[...document.querySelectorAll('.portal-nav nav [data-portal-nav]')],nav=buttons[0]&&buttons[0].parentElement;"," const safetyLabel=document.querySelector('#navSafety span');if(safetyLabel)safetyLabel.textContent=c.permissions&&c.permissions.naoConformidades===true?'Não conformidades':'Segurança observada';\n const order=v54Order(c),buttons=[...document.querySelectorAll('.portal-nav nav [data-portal-nav]')],nav=buttons[0]&&buttons[0].parentElement;");
 patch(" if(nav)order.forEach(m=>{const view=map[m];if(!view)return;const b=nav.querySelector('[data-portal-nav=\"'+view+'\"]');if(b)nav.append(b);});"," if(nav)order.forEach(m=>{const view=map[m];if(!view)return;const b=nav.querySelector('[data-portal-nav=\"'+view+'\"]');if(b)nav.append(b);});\n nc24GroupNav();");
 patch(" nav.querySelectorAll('.v57-admin-side').forEach(n=>n.remove());"," nav.querySelectorAll('.v57-admin-side').forEach(n=>n.remove());\n nav.querySelectorAll('.nc24-nav-label').forEach(n=>n.remove());");
 patch("function v54ApplyGroupNav(g){","function v54ApplyGroupNav(g){\n const nav=document.querySelector('.portal-nav nav');if(nav)nav.querySelectorAll('.nc24-nav-label').forEach(n=>n.remove());");
 patch(' shell.append(v56HomeDashboard(company));',' renderNcCenter(company,shell);\n shell.append(v56HomeDashboard(company));');
 patch(" const priority=v=>/cr[ií]tic|imediat/.test(v)?0:/alta/.test(v)?1:/m[eé]dia/.test(v)?2:3;"," const priority=v=>['critical','high','medium','low','unknown'].indexOf(ncPriority(v));");
 patch("row.append(vNode('span','severity '+(high?'high':''),high?'ALTA':'ATENÇÃO'));","row.append(vNode('span','severity nc20-'+ncPriority(r.priority),({critical:'IMEDIATA',high:'ALTA',medium:'MÉDIA',low:'BAIXA',unknown:'NÃO CLASSIFICADA'})[ncPriority(r.priority)]));");
 return source;
}
