// Exact anchors against the original group forms; apply after the prior group patch.
const pairs=[
 [
  "if(!['central','group','editGroup','unit'].includes(kind))return setMessage('Esta função de cadastro manual, importação ou configuração de grupo ainda não está integrada à central.',true);",
  "if(!['central','group','editGroup','unit'].includes(kind)&&!(groupState.manualAvailable&&['visit','action'].includes(kind)))return setMessage('Esta função ainda não está integrada à central.',true);"
 ],
 [
  "Registros manuais do grupo ainda não têm armazenamento nesta central.",
  "Registros manuais ficam separados dos registros do aplicativo."
 ],
 [
  "host.append(unitsBox);",
  "host.append(unitsBox);if(admin&&groupState.manualAvailable)host.append(vGroupDraftList(g.id));"
 ],
 [
  "args=[token,'report',r.id];",
  "args=[token,'report',company.agUnitId,r.id];"
 ],
 [
  "function vDownloadReportFile(visitId,button){button.disabled=true;button.textContent='Preparando…';call('agGetFile',[token,'report',visitId],",
  "function vDownloadReportFile(visitId,button){const v=groupState&&groupState.visits.find(x=>x.id===visitId&&x.groupId===selectedGroupId);if(!v)return setMessage('Visita indisponível.',true);button.disabled=true;button.textContent='Preparando…';call('agGetFile',[token,'report',v.unitId,visitId],"
 ],
 [
  "call('agGetFile',[token,'evidence',a.id],",
  "call('agGetFile',[token,'evidence',unitId,a.id],"
 ],
 [
  "if(a.status!=='concluida'&&groupState.user.role!=='admin')d.append(vButton('Enviar foto da correção',()=>vUpload('evidence',a.id)));",
  "if(groupState.manualAvailable&&a.status==='em_aberto'&&groupState.user.role==='admin')d.append(vButton('Anexar foto da correção',()=>vUpload('evidence',a.id,null,false,vGroupManualRefresh,unitId)));"
 ],
 [
  "if(a.evidenceStatus==='pending'&&groupState.user.role==='admin'){d.append(vButton('Conferir correção',()=>vRequest('agVerifyEvidence',[token,a.id,'approved'],()=>loadGroupUnit(unitId))),vButton('Solicitar ajuste',()=>vRequest('agVerifyEvidence',[token,a.id,'rejected'],()=>loadGroupUnit(unitId))));}",
  "if(groupState.manualAvailable&&a.evidenceStatus==='pending'&&a.evidenceRevision&&groupState.user.role==='admin'){const review=(verdict,button)=>{if(!confirm(verdict==='approved'?'Confirmar a eficácia da correção?':'Solicitar ajuste da correção?'))return;button.disabled=true;vGroupManualCall('agVerifyEvidence',[unitId,a.id,a.evidenceRevision,verdict],()=>{setMessage('Correção avaliada.');vGroupManualRefresh();},()=>{button.disabled=false;});};const approve=vButton('Conferir correção',()=>review('approved',approve)),reject=vButton('Solicitar ajuste',()=>review('rejected',reject));d.append(approve,reject);}"
 ],
 [
  "shell.append(extra);setMessage(res.linked?",
  "shell.append(extra);if(groupState.manualAvailable&&groupState.user.role==='admin'){const published=vMark(vBox('PDFs manuais publicados','▧'),'reports overview');manualVisits.forEach(v=>{const row=vNode('div','record-line');row.append(vNode('strong','',v.type+' • '+v.date));if(v.hasPdf){const btn=vButton('Baixar PDF',()=>vDownloadReportFile(v.id,btn),'secondary');row.append(btn);}published.append(row);});if(!manualVisits.length)published.append(vEmpty('Nenhum PDF manual publicado nesta unidade.'));shell.append(published,vGroupDraftList(u.groupId,u.id));}setMessage(res.linked?"
 ],
 [
  "Relatório em PDF (até 4 MB)",
  "Relatório em PDF (até 2 MiB)"
 ],
 [
  "Publicar para a diretoria",
  "Publicar no módulo de grupos"
 ],
 [
  "form.onsubmit=e=>{e.preventDefault();save.disabled=true;const vals=vFormValues(form);delete vals.pdf;const f=file.files&&file.files[0];if(publish.value==='yes'&&!f){save.disabled=false;return setMessage('Selecione o PDF para publicar a visita.',true);}vRequest('agSaveVisit',[token,vals],res=>{if(f)vUpload('report',res.id,f,publish.value==='yes',()=>loadGroup());else loadGroup();});};",
  "const requestId=crypto.randomUUID();form.onsubmit=e=>{e.preventDefault();if(save.disabled)return;const vals=vFormValues(form),f=file.files&&file.files[0];delete vals.pdf;if(!groupState.manualAvailable)return setMessage('Registros manuais indisponíveis.',true);if(vals.publish==='yes'&&!f)return setMessage('Selecione o PDF para publicar a visita.',true);if(f&&(f.size<=0||f.size>2097152||!/\\.pdf$/i.test(f.name)||(f.type&&f.type!=='application/pdf')))return setMessage('Selecione um PDF válido de até 2 MiB.',true);save.disabled=true;vals.id=requestId;const bad=()=>{if(form.isConnected)save.disabled=false;};vGroupManualCall('agSaveVisit',[vals],res=>{if(!form.isConnected)return;if(f)vUpload('report',res.id,f,vals.publish==='yes',vGroupManualRefresh,vals.unitId,bad);else{setMessage('Visita em rascunho.');vGroupManualRefresh();}},bad);};"
 ],
 [
  "form.onsubmit=e=>{e.preventDefault();save.disabled=true;vRequest('agSaveAction',[token,vFormValues(form)],()=>loadGroup());};",
  "const requestId=crypto.randomUUID();form.onsubmit=e=>{e.preventDefault();if(save.disabled)return;if(!groupState.manualAvailable)return setMessage('Registros manuais indisponíveis.',true);save.disabled=true;vGroupManualCall('agSaveAction',[{...vFormValues(form),id:requestId}],()=>{if(form.isConnected){setMessage('Pendência registrada.');vGroupManualRefresh();}},()=>{if(form.isConnected)save.disabled=false;});};"
 ],
 [
  "function vUpload(kind,id,selectedFile,autoPublish=false,onComplete){const upload=(file)=>{if(!file)return;const max=4*1024*1024;if(file.size>max){setMessage('Arquivo maior que 4 MB.',true);return;}\r\n const reader=new FileReader();reader.onerror=()=>setMessage('Não foi possível ler o arquivo.',true);reader.onload=()=>{\r\n const base64=String(reader.result||'').split(',')[1]||'';vRequest('agUploadFile',[token,{kind:kind,entityId:id,fileName:file.name,mimeType:file.type,base64}],()=>{\r\n if(kind==='report'&&autoPublish)vRequest('agPublishVisit',[token,id,true],()=>onComplete&&onComplete());else if(onComplete)onComplete();else if(selectedUnitId)loadGroupUnit(selectedUnitId);else loadGroup();});\r\n };reader.readAsDataURL(file);};\r\n if(selectedFile)return upload(selectedFile);\r\n const input=document.createElement('input');input.type='file';input.accept=kind==='report'?'application/pdf':'image/jpeg,image/png,image/webp';input.onchange=()=>upload(input.files&&input.files[0]);input.click();}",
  "function vGroupManualCall(method,args,success,failure){\n const session=token;\n const bad=err=>{if(session!==token)return;setMessage(err||'Não foi possível concluir a operação.',true);if(failure)failure();};\n call(method,[session,...args],res=>{if(session!==token)return;if(!res||!res.ok)return bad(res&&res.message);success(res);},bad);\n}\nfunction vGroupManualRefresh(){\n const session=token,gid=selectedGroupId,uid=selectedUnitId,mode=portalMode,view=v53AdminView;\n call('agBootstrap',[session],res=>{\n  if(session!==token||gid!==selectedGroupId||uid!==selectedUnitId||mode!==portalMode||(mode==='individual'&&view!==v53AdminView))return;\n  if(!res||!res.ok)return setMessage(res&&res.message||'Atualize a lista para continuar.',true);\n  groupState=res;\n  if(uid&&mode==='group-unit')loadGroupUnit(uid);\n  else if(mode==='group'||(mode==='individual'&&view==='groups'))renderGroup();\n },err=>{if(session===token)setMessage(err,true);});\n}\nfunction vGroupPublish(unitId,id,revision,button){\n if(!revision||!confirm('Publicar esta visita e seu PDF no módulo de grupos?'))return;\n if(button)button.disabled=true;\n vGroupManualCall('agPublishVisit',[unitId,id,revision,true],()=>{setMessage('Visita publicada.');vGroupManualRefresh();},()=>{if(button)button.disabled=false;});\n}\nfunction vGroupDraftList(gid,unitId){\n const box=vMark(vBox('Visitas manuais em rascunho','▧'),'groups reports overview');\n if(!groupState.manualAvailable)return box;\n const drafts=groupState.visits.filter(v=>v.groupId===gid&&(!unitId||v.unitId===unitId)&&v.status==='draft');\n if(!drafts.length)box.append(vEmpty('Nenhuma visita manual em rascunho.'));\n drafts.forEach(v=>{\n  const row=vNode('div','record-line'),u=groupState.units.find(x=>x.id===v.unitId),title=vNode('strong','',(v.type||'Visita')+' • '+(u&&u.name||'Unidade'));\n  row.append(title,vNode('small','',v.date+' • '+(v.hasPdf?'PDF verificado':'Aguardando PDF')));\n  if(v.hasPdf&&v.pdfRevision){const btn=vButton('Publicar PDF',()=>vGroupPublish(v.unitId,v.id,v.pdfRevision,btn),'secondary');row.append(btn);}\n  else row.append(vButton('Anexar / tentar novamente o PDF',()=>vUpload('report',v.id,null,false,vGroupManualRefresh,v.unitId),'secondary'));\n  box.append(row);\n });\n return box;\n}\nfunction vUpload(kind,id,selectedFile,autoPublish=false,onComplete,unitId,onFailure){\n const session=token,groupId=selectedGroupId,selected=selectedUnitId,mode=portalMode,view=v53AdminView;\n const active=()=>session===token&&groupId===selectedGroupId&&selected===selectedUnitId&&mode===portalMode&&(mode!=='individual'||view===v53AdminView);\n const bad=msg=>{if(!active())return;if(msg)setMessage(msg,true);if(onFailure)onFailure();};\n const done=()=>{if(!active())return;if(onComplete)onComplete();else vGroupManualRefresh();};\n if(!groupState||!groupState.manualAvailable||groupState.user.role!=='admin'||!groupState.units.some(u=>u.id===unitId&&u.groupId===groupId))return bad('Unidade indisponível para anexar arquivo.');\n const upload=file=>{\n  if(!file||!active())return;\n  if(file.size<=0||file.size>(kind==='report'?2097152:10485760))return bad(kind==='report'?'O limite de PDF é 2 MiB.':'A fotografia original deve ter até 10 MiB.');\n  if(kind==='report'&&(!/\\.pdf$/i.test(file.name)||file.type&&file.type!=='application/pdf'))return bad('Selecione um PDF válido.');\n  if(kind==='evidence'&&!['image/jpeg','image/png','image/webp'].includes(file.type))return bad('Selecione uma fotografia JPG, PNG ou WebP.');\n  const reader=new FileReader();reader.onerror=()=>bad('Não foi possível ler o arquivo.');\n  reader.onload=()=>{\n   if(!active())return;\n   const raw=String(reader.result||'');\n   const send=(base64,name,mime,privacy)=>{\n    if(!active())return;\n    setMessage('Enviando e verificando arquivo privado…');\n    vGroupManualCall('agUploadFile',[{kind,entityId:id,unitId,fileName:name,mimeType:mime,base64,reviewedForPrivacy:privacy}],r=>{\n     if(!active())return;\n     if(kind==='report'&&autoPublish){\n      vGroupManualCall('agPublishVisit',[unitId,id,r.mediaId,true],()=>{setMessage('PDF verificado e visita publicada.');done();},()=>{bad();});\n     }else{setMessage('Arquivo verificado.');done();}\n    },()=>bad());\n   };\n   if(kind==='report')send(raw.split(',')[1]||'',file.name,'application/pdf',false);\n   else auditarFlyJpeg(raw,image=>{\n    if(!active())return;\n    if(!image)return bad('Não foi possível preparar a fotografia.');\n    if(!confirm('Antes de enviar: a fotografia não mostra rostos, documentos ou outros dados pessoais?'))return bad('Envio cancelado.');\n    send(image,'evidencia.jpg','image/jpeg',true);\n   });\n  };\n  reader.readAsDataURL(file);\n };\n if(selectedFile)return upload(selectedFile);\n const input=document.createElement('input');input.type='file';input.accept=kind==='report'?'application/pdf':'image/jpeg,image/png,image/webp';input.onchange=()=>upload(input.files&&input.files[0]);input.click();\n}"
 ]
];
export function patchGroupManualUi(source){return pairs.reduce((out,[from,to])=>{const parts=out.split(from);if(parts.length!==2)throw Error('group_manual_ui_patch_failed: '+from.slice(0,90));return parts.join(to);},source);}
