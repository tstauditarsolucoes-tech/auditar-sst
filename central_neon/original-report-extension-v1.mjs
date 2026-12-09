// Restricted original panel extensions. Fixed statements; no arbitrary SQL or modes.
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const methods=Object.freeze({
 clientPortalPanelEmailSave:{mode:'save',argc:2,panelEmail:true,write:true},
 clientPortalValidityRead:{mode:'read',argc:1,validity:true},
 clientPortalValiditySave:{mode:'save',argc:3,validity:true,write:true},
 clientPortalEmailPrefsSave:{mode:'save',argc:2,email:true,write:true},
 clientPortalNotificationMarkRead:{mode:'read',argc:2,notification:true,write:true},
 clientPortalDeadlineCenterRead:{mode:'read',argc:1,deadline:true},
 clientPortalVisitAgendaRead:{mode:'read',argc:1,agenda:true},
 clientPortalVisitAgendaSave:{mode:'save',argc:3,agenda:true,write:true},
 clientPortalVisitContractRead:{mode:'read',argc:1,contract:true},
 clientPortalVisitContractSave:{mode:'save',argc:3,contract:true,write:true},
 clientPortalVisitContractLink:{mode:'link',argc:3,contract:true,write:true},
 clientPortalVisitContractUnlink:{mode:'unlink',argc:3,contract:true,write:true},
 clientPortalPlanDraftRead:{mode:'read',argc:3,draft:true},
 clientPortalPlanDraftWrite:{mode:'write',argc:3,draft:true,write:true},
 clientPortalPlanDraftDelete:{mode:'delete',argc:3,draft:true,write:true},
 clientPortalConversationInbox:{mode:'inbox',argc:1,conversation:true},
 clientPortalConversationRead:{mode:'read',argc:2,conversation:true,write:true},
 clientPortalConversationPost:{mode:'post',argc:3,conversation:true,write:true},
 clientPortalExternalReportList:{mode:'list',argc:1},
 clientPortalExternalReportRead:{mode:'read',argc:2},
 clientPortalExternalReportFile:{mode:'file',argc:2},
 clientPortalExternalReportUpload:{mode:'upload',argc:3,write:true},
 clientPortalExternalReportPublish:{mode:'publish',argc:3,write:true},
 clientPortalFollowupOverview:{mode:'followup',argc:1},
 clientPortalRecordAccess:{mode:'access',argc:1,write:true},
 clientPortalLivePlanRead:{mode:'read',argc:2,plan:true},
 clientPortalLivePlanProgress:{mode:'progress',argc:3,plan:true,write:true},
 clientPortalLivePlanSubmit:{mode:'submit',argc:3,plan:true,write:true},
 clientPortalLivePlanReview:{mode:'review',argc:3,plan:true,write:true},
 clientPortalLivePlanSave:{mode:'save',argc:3,plan:true,write:true},
 clientPortalLivePlanExtension:{mode:'extension',argc:3,plan:true,write:true}
});
const headers={'Cache-Control':'private, no-store','X-Content-Type-Options':'nosniff','X-Robots-Tag':'noindex, nofollow'};
const reply=(status,data)=>Response.json(data,{status,headers});
const fail=(status,message)=>reply(status,{ok:false,message});
export const isReportExtension=method=>Object.hasOwn(methods,method);
export async function runReportExtension({payload,subject,transaction}){
 const route=methods[payload.method];if(!route)return fail(404,'Função não habilitada.');
 const args=payload.args;
 if(args.length!==route.argc||typeof args[0]!=='string'||!uuid.test(args[0])||(route.argc>=2&&!route.email&&!route.panelEmail&&(typeof args[1]!=='string'||(!uuid.test(args[1])&&!(route.conversation&&args[1]==='GERAL')))))return fail(400,'Parâmetros inválidos.');
 if(route.write&&!route.panelEmail&&!route.email&&!route.notification&&route.mode!=='access'&&!(route.conversation&&route.mode==='read')&&(!args[2]||typeof args[2]!=='object'||Array.isArray(args[2])))return fail(400,'Dados inválidos.');
 if(route.panelEmail&&(!args[1]||typeof args[1]!=='object'||Array.isArray(args[1])||Object.keys(args[1]).length!==1||typeof args[1].enabled!=='boolean'))return fail(400,'Configuração inválida.');
 if(route.email&&(!args[1]||typeof args[1]!=='object'||Array.isArray(args[1])||Object.keys(args[1]).length!==5||!['enabled','correcoes','apoio','respostas','validacoes'].every(k=>typeof args[1][k]==='boolean')))return fail(400,'Preferências inválidas.');
 if(route.validity&&route.write&&(args[1]!==args[2]?.recordId||Buffer.byteLength(JSON.stringify(args[2]))>8000))return fail(400,'Registro inválido.');
 if(route.conversation&&route.mode==='post'&&Buffer.byteLength(JSON.stringify(args[2]))>12000)return fail(400,'Mensagem acima do limite.');
 if(route.agenda&&route.write&&(args[1]!==args[2]?.agendaId||Buffer.byteLength(JSON.stringify(args[2]))>12000))return fail(400,'Agendamento inválido.');
 if(route.contract&&route.write&&(args[1]!==args[2]?.contractId||Buffer.byteLength(JSON.stringify(args[2]))>12000))return fail(400,'Contrato inválido.');
 if(route.draft&&(!args[2]||typeof args[2]!=='object'||Array.isArray(args[2])||Buffer.byteLength(JSON.stringify(args[2]))>24000))return fail(400,'Rascunho inválido.');
 if(route.plan&&route.write&&Buffer.byteLength(JSON.stringify(args[2]))>1410000)return fail(400,'Dados acima do limite.');
 if(route.mode==='upload'&&JSON.stringify(args[2]).length>2800000)return fail(400,'PDF acima do limite de 2 MiB.');
 if(route.mode==='publish'&&Buffer.byteLength(JSON.stringify(args[2]))>400000)return fail(400,'Revisão acima do limite.');
 try{return await transaction(subject,async q=>{
  if(!route.write)await q('SET TRANSACTION READ ONLY',[]);
  const profile=(await q('SELECT auditar_sst.panel_session_v1() AS result',[])).rows[0]?.result;
  if(profile?.ok!==true||!['admin','tecnico','cliente'].includes(profile.role)||(route.panelEmail?profile.role!=='admin':route.validity?(route.write?profile.role!=='admin':!['admin','tecnico'].includes(profile.role)):route.email?false:(route.contract||route.agenda||route.deadline)?profile.role!=='admin':route.conversation||route.draft||route.notification?false:route.plan?(['save','review'].includes(route.mode)?!['admin','tecnico'].includes(profile.role):['progress','submit','extension'].includes(route.mode)?profile.role!=='cliente':false):route.mode==='access'?profile.role!=='cliente':route.mode!=='followup'&&!['admin','tecnico'].includes(profile.role)))return fail(403,'Acesso não autorizado.');
  if(route.email&&(profile.role==='cliente'?(args[1].correcoes||args[1].apoio):(args[1].respostas||args[1].validacoes)))return fail(400,'Preferências incompatíveis com o perfil.');
  const scope=(await q('SELECT auditar_sst.original_visible_catalog_v1($1::uuid,false) AS result',[args[0]])).rows[0]?.result;
  if(scope?.ok!==true||scope.company?.id!==args[0])return fail(403,'Empresa indisponível.');
  const sql=route.panelEmail?'SELECT auditar_sst.panel_update_email_admin_v1($1::uuid,$2::jsonb) AS result':route.validity?'SELECT auditar_sst.original_validity_register_v1($1::uuid,$2::text,$3::jsonb) AS result':route.email?'SELECT auditar_sst.treatment_email_preferences($1::uuid,$2::jsonb) AS result':route.notification?'SELECT auditar_sst.original_alert_mark_read_v1($1::uuid,$2::uuid) AS result':route.deadline?'SELECT auditar_sst.original_deadline_center_v1($1::uuid) AS result':route.agenda?'SELECT auditar_sst.original_visit_agenda_v1($1::uuid,$2::text,$3::jsonb) AS result':route.contract?'SELECT auditar_sst.original_visit_contract_v1($1::uuid,$2::text,$3::jsonb) AS result':route.draft?'SELECT auditar_sst.original_plan_draft_v1($1::uuid,$2::uuid,$3::text,$4::jsonb) AS result':route.conversation?'SELECT auditar_sst.original_conversation_v1($1::uuid,$2::text,$3::text,$4::jsonb) AS result':route.plan?'SELECT auditar_sst.original_live_plan_v1($1::uuid,$2::uuid,$3::text,$4::jsonb) AS result':route.mode==='access'?'SELECT auditar_sst.original_record_client_access_v1($1::uuid) AS result':route.mode==='followup'?'SELECT auditar_sst.company_followup_v1($1::uuid,jsonb_build_object(\'limit\',200)) AS result':'SELECT auditar_sst.external_report_v1($1::uuid,$2::uuid,$3::text,$4::jsonb) AS result';
  const params=route.panelEmail?[args[0],JSON.stringify(args[1])]:route.validity?[args[0],route.mode,route.write?JSON.stringify(args[2]):null]:route.email?[args[0],JSON.stringify(args[1])]:route.notification?[args[0],args[1]]:route.deadline?[args[0]]:(route.contract||route.agenda)?[args[0],route.mode,route.write?JSON.stringify(args[2]):null]:route.draft?[args[0],args[1],route.mode,JSON.stringify(args[2])]:route.conversation?[args[0],args[1]??'GERAL',route.mode,route.mode==='post'?JSON.stringify(args[2]):null]:['access','followup'].includes(route.mode)?[args[0]]:[args[0],args[1]??null,route.mode,route.write?JSON.stringify(args[2]):null];
  const data=(await q(sql,params)).rows[0]?.result;
  if(!data||typeof data!=='object'||Array.isArray(data)||Buffer.byteLength(JSON.stringify(data))>8*1024*1024)return fail(503,'Consulta indisponível.');
  return reply(200,data);
 });}catch(e){const status=({'42501':403,'P0002':404,'22023':400,'22007':400,'22008':400,'22P02':400,'23505':409,'23514':409,'54000':409})[e?.code]||503;return fail(status,({403:'Acesso não autorizado.',404:'Registro indisponível.',400:'Confira os dados e os campos obrigatórios.',409:'Registro duplicado, conflito ou limite atingido.',503:'Central indisponível.'})[status]);}
}
