// Targeted navigation fix for recovered original panel. No database or API changes.
// Only apply after verifying original asset hash; fail closed if anchors differ.
const changes = [
  // The recovered script calls this display helper in ADM/company lists,
  // but omits its definition. Do not change document identifiers or validation.
  [
    "function formatPortalDate(value){",
    String.raw`function formatCpfCnpj(value){
 const raw=String(value??'').trim();
 if(/^\d{11}$/.test(raw))return raw.replace(/^(\d{3})(\d{3})(\d{3})(\d{2})$/,'$1.$2.$3-$4');
 if(/^\d{14}$/.test(raw))return raw.replace(/^(\d{2})(\d{3})(\d{3})(\d{4})(\d{2})$/,'$1.$2.$3/$4-$5');
 return raw;
}
function formatPortalDate(value){`
  ],
  [
    " v53AdminView=view||'overview';portalMode='individual';sessionStorage.setItem('auditar_portal_mode','individual');",
    " v53AdminView=view||'overview';portalMode='individual';sessionStorage.setItem('auditar_portal_mode','individual');\n activePortalView='overview';sessionStorage.setItem('auditar_portal_view','overview');"
  ],
  [
    " const company=v53AdminCompanies.find(c=>c.id===id);if(!company)return setMessage('Empresa não encontrada no painel publicado.',true);",
    " const company=v53AdminCompanies.find(c=>c.id===id);if(!company)return setMessage('Empresa não encontrada no painel publicado.',true);\n if(v53AdminView!=='company'||v53AdminSelectedCompanyId!==id||['groups','units'].includes(activePortalView)){activePortalView='overview';sessionStorage.setItem('auditar_portal_view','overview');}\n portalMode='individual';sessionStorage.setItem('auditar_portal_mode','individual');$('groupWorkspace').classList.add('hidden');"
  ],
  [
    "  call('clientPortalCompanyData',[token,id],res=>{if(!res||!res.ok)",
    "  const requested=token;const stillSelected=()=>requested===token&&v53AdminView==='company'&&v53AdminSelectedCompanyId===id;\n  call('clientPortalCompanyData',[token,id],res=>{if(!stillSelected())return;if(!res||!res.ok)"
  ],
  [
    "v53OpenCompany(id);},err=>{setMessage(err,true);v53AdminOpen('companies');});return;",
    "v53OpenCompany(id);},err=>{if(!stillSelected())return;setMessage(err,true);v53AdminOpen('companies');});return;"
  ],
  [
    "  if(requested!==token)return;host.replaceChildren();",
    "  if(requested!==token||v53AdminView!=='groups')return;host.replaceChildren();"
  ],
  [
    " },err=>{clearTimeout(slowTimer);host.replaceChildren();",
    " },err=>{clearTimeout(slowTimer);if(requested!==token||v53AdminView!=='groups')return;host.replaceChildren();"
  ],
  [
    "function vSectionJump(key){\n if(key==='groups'){",
    "function vSectionJump(key){\n if(current&&current.user&&current.user.role==='admin'){\n  if(!v53AdminUser||portalMode!=='individual'){\n   portalMode='individual';sessionStorage.setItem('auditar_portal_mode','individual');\n   activePortalView='overview';sessionStorage.setItem('auditar_portal_view','overview');\n   v53AdminView=key==='groups'?'groups':key==='overview'?'overview':'companies';\n   $('groupWorkspace').classList.add('hidden');load();return;\n  }\n  if(key==='groups'){v53AdminOpen('groups');return;}\n  if(v53AdminView!=='company'){\n   if(key==='overview'){v53AdminOpen('overview');return;}\n   v53AdminOpen('companies');setMessage('Selecione uma empresa para consultar este módulo.');return;\n  }\n }\n if(key==='groups'){"
  ],
  [
    "document.querySelectorAll('[data-v53-admin-tab]').forEach(b=>b.classList.toggle('v53-active',b.dataset.v53AdminTab===v53AdminView));",
    "document.querySelectorAll('[data-v53-admin-tab]').forEach(b=>b.classList.toggle('v53-active',b.dataset.v53AdminTab===v53AdminView));\n  bar.style.display=v53AdminView==='company'?'none':'';"
  ],
  [
    "const requested=token;call('agBootstrap',[token],res=>{groupBusy=false;if(requested!==token)return;",
    "const requested=token;call('agBootstrap',[token],res=>{groupBusy=false;if(requested!==token||portalMode!=='group')return;"
  ],
  [
    " $('navGroups').classList.toggle('hidden',!isAdmin);$('navUnits').classList.toggle('hidden',!group);",
    " $('navGroups').classList.toggle('hidden',!isAdmin||(portalMode==='individual'&&v53AdminView==='company'));$('navUnits').classList.toggle('hidden',!group);"
  ],
  [
    " const select=$('contextPicker');select.replaceChildren();v53AdminCompanies.forEach(c=>{const o=vNode('option','',c.name+' • '+(c.cnpj?formatCpfCnpj(c.cnpj):c.city||''));o.value=c.id;select.append(o);});select.value=id;select.onchange=()=>v53OpenCompany(select.value);vRememberOverviewCopy();vApplyView(activePortalView);",
    " const select=$('contextPicker');select.replaceChildren();v53AdminCompanies.forEach(c=>{const o=vNode('option','',c.name+' • '+(c.cnpj?formatCpfCnpj(c.cnpj):c.city||''));o.value=c.id;select.append(o);});select.value=id;select.onchange=()=>v53OpenCompany(select.value);vSetNavigation(false,false);vRememberOverviewCopy();vApplyView(activePortalView);"
  ]
];
export function patchOriginalNavigation(source) {
  if(typeof source!=='string')throw Error('original_navigation_invalid_source');
  const crlf=source.includes('\r\n');
  let code=source;
  const eol=s=>crlf?s.replace(/\n/g,'\r\n'):s;
  for(const [before,after] of changes){
    const anchor=eol(before);
    if(code.split(anchor).length!==2)throw Error('original_navigation_anchor_mismatch');
    code=code.replace(anchor,()=>eol(after));
  }
  return code;
}
