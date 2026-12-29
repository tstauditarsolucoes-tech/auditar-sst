// Only exact patches of the existing original group view. No new SPA.
const configured=[
 ["shell.append(extra);if(groupState.manualAvailable&&groupState.user.role==='admin'){const published=", "shell.append(extra);if(groupState.directorReadOnly||groupState.manualAvailable&&groupState.user.role==='admin'){const published="],
 ["shell.append(published,vGroupDraftList(u.groupId,u.id));", "shell.append(published);if(!groupState.directorReadOnly)shell.append(vGroupDraftList(u.groupId,u.id));"],
 ["host.append(toolbar);}", "if(groupState.directorAvailable&&gs.length)toolbar.append(vButton('Acessos da diretoria',()=>vDirectorAdmin(),'secondary'));host.append(toolbar);}"],
 ["const g=gs.find(v=>v.id===selectedGroupId);if(!g)return;v51GroupBrand(g);","const g=gs.find(v=>v.id===selectedGroupId);if(!g)return;v51GroupBrand(g);if(groupState.directorReadOnly)host.append(vNode('p','small-note','Acesso de consulta: somente estabelecimentos autorizados. Consulte vistorias publicadas, registros manuais e evidências aprovadas das unidades liberadas. PDFs externos e outros indicadores ainda dependem de integração.'));"],
 ["'GRUPO: '+g.name+' — Todas as unidades'","'GRUPO: '+g.name+(groupState.directorReadOnly?' — Unidades autorizadas':' — Todas as unidades')"],
 ["vHeaderContext(g.name+' — Todas as unidades',groupState.serverDate)","vHeaderContext(g.name+(groupState.directorReadOnly?' — Unidades autorizadas':' — Todas as unidades'),groupState.serverDate)"],
 ["if(!res||!res.ok){if(res&&res.code==='SESSION_INVALID')showLogin(res.message);","if(!res||!res.ok){if(groupState?.directorReadOnly||res&&res.code==='SESSION_INVALID')showLogin(res?.message||'Acesso indisponível.');"],
 ["},err=>{groupBusy=false;setMessage(err,true);});}","},err=>{groupBusy=false;if(requested!==token)return;if(groupState?.directorReadOnly)return showLogin(err);setMessage(err,true);});}"],
 ["if(!res||!res.ok){setMessage(res&&res.message||'Não foi possível consultar esta unidade.',true);return;}","if(!res||!res.ok){if(groupState?.directorReadOnly){$('companies').replaceChildren();selectedUnitId='';portalMode='group';loadGroup();}setMessage(res&&res.message||'Não foi possível consultar esta unidade.',true);return;}"],
 ["renderGroup();setMessage('Dados consultados • '","if(res.directorReadOnly&&portalMode==='group-unit'&&selectedUnitId)return loadGroupUnit(selectedUnitId);if(res.directorReadOnly&&portalMode==='group-unit')portalMode='group';renderGroup();setMessage('Dados consultados • '"],
 ["if(portalMode==='group')loadGroup(true);","if(portalMode==='group'||portalMode==='group-unit'&&groupState?.directorReadOnly)loadGroup(true);"],
];
// Three refresh hooks use the same anchor. All others must match exactly once.
export function patchDirectorUi(source){
 for(const [from,to] of configured){
  const parts=source.split(from),expected=from==="if(portalMode==='group')loadGroup(true);"?4:2;
  if(parts.length!==expected)throw Error('director_ui_patch_failed: '+from.slice(0,80));
  source=parts.join(to);
 }
 return source+`
function vDirectorAdmin(){
 if(!groupState?.directorAvailable||groupState.user.role!=='admin')return;
 const {form,body,save}=vModal('director','Acessos da diretoria'),session=token;
 const valid=()=>session===token&&form.isConnected&&groupState?.user?.role==='admin';
 const name=vInput(body,'Nome','name','text','',true),email=vInput(body,'E-mail','email','email','',true);
 const scope=vNode('div','group-form'),list=vNode('div','v54-list'),checks=[];
 scope.append(vNode('h4','','Unidades autorizadas'),vNode('p','small-note','Marque cada unidade que a pessoa poderá consultar. Novas unidades não entram automaticamente.'));
 groupState.groups.forEach(g=>{
  const field=vNode('div','record-line'),all=vNode('input');all.type='checkbox';
  const heading=vNode('label');heading.append(all,document.createTextNode(' '+g.name+' (selecionar unidades atuais)'));field.append(heading);
  const own=[];
  groupState.units.filter(u=>u.groupId===g.id).forEach(u=>{const label=vNode('label','record-line'),i=vNode('input');i.type='checkbox';i.value=u.id;label.append(i,document.createTextNode(' '+u.name+' • '+u.cnpj));checks.push(i);own.push(i);field.append(label);i.onchange=()=>{all.checked=own.every(c=>c.checked);};});
  all.onchange=()=>own.forEach(i=>i.checked=all.checked);scope.append(field);
 });
 body.append(scope,list);save.textContent='Salvar acesso';
 const status=msg=>{if(valid())setMessage(msg,true);};
 const refresh=()=>call('agDirectorList',[session],r=>{
  if(!valid())return;list.replaceChildren();if(!r?.ok||!Array.isArray(r.items))return status('Não foi possível consultar os acessos.');
  list.append(vNode('h4','','Acessos cadastrados'));
  if(!r.items.length)list.append(vNode('p','small-note','Nenhum acesso criado.'));
  r.items.forEach(x=>{const row=vNode('div','record-line');row.append(vNode('strong','',x.name),vNode('small','',x.email+' • '+(x.status==='pending'?'Convite pendente':'Acesso ativo')));
   row.append(vButton('Editar unidades',()=>{name.value=x.name;email.value=x.email;const ids=new Set(x.scope.map(s=>s.unitId));checks.forEach(c=>c.checked=ids.has(c.value));form.scrollIntoView({block:'start'});},'secondary'));
   const button=vButton(x.status==='pending'?'Cancelar convite':'Revogar acesso',()=>{if(!valid()||!confirm('Retirar este acesso à diretoria?'))return;button.disabled=true;call('agDirectorCancel',[session,x.id],z=>{if(!valid())return;button.disabled=false;if(!z?.ok)return status(z?.message||'Não foi possível retirar o acesso.');refresh();},err=>{if(valid()){button.disabled=false;status(err);}});},'secondary');row.append(button);list.append(row);
  });
 },status);
 form.onsubmit=e=>{e.preventDefault();if(!valid()||save.disabled)return;const units=checks.filter(c=>c.checked).map(c=>c.value);if(!units.length||units.length>100)return status('Selecione de 1 a 100 unidades.');
  save.disabled=true;call('agDirectorSave',[session,{name:name.value.trim(),email:email.value.trim().toLowerCase(),unitIds:units}],r=>{if(!valid())return;save.disabled=false;if(!r?.ok)return status(r?.message||'Não foi possível salvar.');setMessage(r.status==='pending'?'Convite registrado. Oriente a pessoa a abrir /primeiro-acesso e confirmar o código enviado ao e-mail.':'Acesso atualizado. A pessoa precisa entrar novamente.');refresh();},err=>{if(valid()){save.disabled=false;status(err);}});
 };
 refresh();
}
`;
}
