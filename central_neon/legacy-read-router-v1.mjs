// Compatibility reads observed in the deployed original transport/backend prefix.
 // This is not a replacement for the unrecovered original legacy.mjs or its login.
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const routes=Object.freeze({
 clientPortalTechnicianRoutine:{sql:'SELECT auditar_sst.original_technician_routine_v1() AS result',argc:0,techOnly:true},
 clientPortalEmailQueueStatus:{sql:'SELECT auditar_sst.panel_update_email_admin_v1(NULL,NULL) AS result',argc:0,auditarAdmin:true},
 clientPortalGlobalAgenda:{sql:'SELECT auditar_sst.original_global_agenda_v1($1::date,$2::date) AS result',argc:2,dateRange:true,auditarAdmin:true},
 clientPortalStartData:{sql:'SELECT auditar_sst.original_visible_catalog_v1(NULL,false) AS result',argc:0},
 clientPortalData:{sql:'SELECT auditar_sst.original_visible_catalog_v1(NULL,true) AS result',argc:0},
 clientPortalPublishedPdfList:{sql:'SELECT auditar_sst.original_client_pdfs_v1($1::uuid,NULL,NULL) AS result',argc:1,clientOnly:true},
 clientPortalPublishedPdfFile:{sql:'SELECT auditar_sst.original_client_pdfs_v1($1::uuid,$2::uuid,$3::uuid) AS result',argc:3,uuidOnly:true,clientOnly:true},
 clientPortalAdminAlerts:{sql:'SELECT auditar_sst.original_alert_center_v1(NULL) AS result',argc:0,auditarAdmin:true},
 clientPortalCompanyAlerts:{sql:'SELECT auditar_sst.original_alert_center_v1($1::uuid) AS result',argc:1},
 clientPortalMonthlyServices:{sql:'SELECT auditar_sst.original_monthly_services_v1($1::uuid,$2::text) AS result',argc:2,month:true},
 clientPortalCompanyManagement:{sql:'SELECT auditar_sst.original_company_management_v1($1::uuid) AS result',argc:1,auditarAdmin:true},
 clientPortalCompanyData:{sql:'SELECT auditar_sst.original_visible_catalog_v1($1::uuid,true) AS result',argc:1},
 clientPortalAdminUsers:{sql:'SELECT auditar_sst.legacy_client_users() AS result',argc:0,admin:true,array:true},
 clientPortalAdminArchivedPanels:{sql:'SELECT auditar_sst.original_panel_archived_v1() AS result',argc:0,admin:true},
 clientPortalAdminPendingValidations:{sql:'SELECT auditar_sst.original_admin_pending_v1() AS result',argc:0,admin:true},
 clientPortalEvidencePhoto:{sql:'SELECT auditar_sst.original_evidence_photo_v1($1::uuid) AS result',argc:1},
 clientPortalFindingCorrections:{sql:"SELECT auditar_sst.finding_correction_evidence_v1($1::uuid,$2::uuid,'list',NULL::jsonb) AS result",argc:2,uuidOnly:true},
 clientPortalFindingPhotoBefore:{sql:"SELECT auditar_sst.finding_correction_evidence_v1($1::uuid,$2::uuid,'photo',jsonb_build_object('correctionId',$3::uuid,'kind','before')) AS result",argc:3,uuidOnly:true},
 clientPortalFindingPhotoAfter:{sql:"SELECT auditar_sst.finding_correction_evidence_v1($1::uuid,$2::uuid,'photo',jsonb_build_object('correctionId',$3::uuid,'kind','after')) AS result",argc:3,uuidOnly:true},
 clientPortalEvidenceQueue:{sql:'SELECT auditar_sst.original_evidence_queue_v1($1::uuid) AS result',argc:1},
 clientPortalAdminStats:{sql:'SELECT auditar_sst.legacy_portal_admin_stats() AS result',argc:0,admin:true},
 agBootstrap:{sql:'SELECT auditar_sst.business_catalog() AS result',argc:0,admin:true},
 agAvailablePanels:{sql:`WITH catalogs AS (
 SELECT auditar_sst.original_visible_catalog_v1(NULL,false) AS companies, auditar_sst.business_catalog() AS groups
 ), panels AS (
 SELECT jsonb_build_object('id',c->>'id','name',c->>'name','cnpj',c->>'cnpj','linkedUnitId',
 coalesce((SELECT min(u->>'id') FROM jsonb_array_elements(groups->'units') u WHERE u->>'companyId'=c->>'id'),''))
 AS panel FROM catalogs CROSS JOIN LATERAL jsonb_array_elements(companies->'companies') c
 WHERE companies->>'ok'='true' AND groups->>'ok'='true'
 AND (SELECT count(*) FROM jsonb_array_elements(groups->'units') u WHERE u->>'companyId'=c->>'id')<=1
 )
 SELECT jsonb_build_object('ok',true,'panels',coalesce(jsonb_agg(panel ORDER BY panel->>'name',panel->>'id'),'[]'::jsonb)) AS result FROM panels`,argc:0,admin:true},
 clientPortalTreatmentTopics:{sql:'SELECT auditar_sst.treatment_topics($1::uuid) AS result',argc:1},
 clientPortalTreatmentList:{sql:'SELECT auditar_sst.treatment_list($1::uuid,$2::text) AS result',argc:2},
 clientTreatmentEmailPrefsGet:{sql:'SELECT auditar_sst.treatment_email_preferences($1::uuid,NULL::jsonb) AS result',argc:1}
});
const headers={'Cache-Control':'private, no-store','X-Content-Type-Options':'nosniff','X-Robots-Tag':'noindex, nofollow'};
const json=(status,data)=>Response.json(data,{status,headers});
const fail=(status,message)=>json(status,{ok:false,message});
async function body(req){
 if(req.headers.get('content-type')?.split(';')[0].trim()!=='application/json'||!req.body||(req.headers.has('content-encoding')&&req.headers.get('content-encoding')!=='identity'))return null;
 const reader=req.body.getReader();let size=0;const chunks=[];
 try{while(true){const {done,value}=await reader.read();if(done)break;size+=value.byteLength;if(size>4096){await reader.cancel();return null;}chunks.push(Buffer.from(value));}
 const p=JSON.parse(new TextDecoder('utf-8',{fatal:true}).decode(Buffer.concat(chunks,size)));
 return p&&typeof p==='object'&&!Array.isArray(p)&&Object.keys(p).length===2&&typeof p.method==='string'&&Array.isArray(p.args)?p:null;
 }catch{return null;}finally{reader.releaseLock();}
}
export function createLegacyReadRouter({verify,transaction,enabled=false,tokenFormat='jwt'}){
 if(typeof verify!=='function'||typeof transaction!=='function'||!['jwt','opaque'].includes(tokenFormat))throw TypeError('legacy read configuration required');
 return async request=>{
  const u=new URL(request.url);if(u.pathname!=='/api/legacy')return null;
  if(enabled!==true)return fail(503,'Integração em homologação.');
  if(u.search||request.method!=='POST')return fail(405,'Solicitação inválida.');
  if(request.headers.get('origin')!==u.origin)return fail(403,'Acesso não autorizado.');
  const p=await body(request);if(!p)return fail(400,'Solicitação inválida.');
  if(!Object.hasOwn(routes,p.method))return fail(404,'Função ainda não habilitada.');
  const route=routes[p.method];
  if(p.args.length!==route.argc||p.args.some((arg,i)=>typeof arg!=='string'||(route.dateRange?!/^20[0-9]{2}-(0[1-9]|1[0-2])-(0[1-9]|[12][0-9]|3[01])$/.test(arg):route.month&&i===1?!/^20[0-9]{2}-(0[1-9]|1[0-2])$/.test(arg):(!uuid.test(arg)&&!(i===1&&!route.month&&!route.uuidOnly&&route.argc===2&&arg==='GERAL')))))return fail(400,'Parâmetros inválidos.');
  const tokenPattern=tokenFormat==='opaque'?/^Bearer ([0-9a-f]{64})$/:/^Bearer ([A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+)$/;
  const token=tokenPattern.exec(request.headers.get('authorization')??'')?.[1];
  if(!token||token.length>8192)return fail(401,'Sessão inválida.');
  let subject;try{subject=await verify(token);}catch{return fail(401,'Sessão inválida.');}
  if(typeof subject!=='string'||!subject.trim()||subject.length>512)return fail(401,'Sessão inválida.');
  try{return await transaction(subject,async q=>{
   // Read-only transaction prevents a mapped legacy function from writing accidentally.
   await q('SET TRANSACTION READ ONLY',[]);
   const profile=(await q('SELECT auditar_sst.panel_session_v1() AS result',[])).rows[0]?.result;
   if(profile?.ok!==true||!['admin','tecnico','cliente'].includes(profile.role)||(route.admin&&(profile.role!=='admin'||profile.globalAdmin!==true))||(route.auditarAdmin&&profile.role!=='admin')||(route.clientOnly&&profile.role!=='cliente')||(route.techOnly&&profile.role!=='tecnico'))return fail(403,'Acesso não autorizado.');
   const data=(await q(route.sql,p.args)).rows[0]?.result;
   if(route.array?!Array.isArray(data):(!data||typeof data!=='object'||Array.isArray(data)))return fail(503,'Central indisponível.');
   const encoded=JSON.stringify(data);if(Buffer.byteLength(encoded)>8*1024*1024)return fail(503,'Resposta excede limite de homologação.');
   // Exact recovered UI expects {ok,users}, not the bare SQL array.
   return json(200,route.array?{ok:true,users:data}:data);
  });}catch(e){return fail(e?.code==='42501'?403:e?.code==='P0002'?404:e?.code==='22023'?400:e?.code==='54000'?409:503,e?.code==='42501'?'Acesso não autorizado.':e?.code==='P0002'?'Registro ou fotografia indisponível.':e?.code==='22023'?'Parâmetros inválidos.':e?.code==='54000'?'Limite de consulta atingido.':'Central indisponível.');}
 };
}
