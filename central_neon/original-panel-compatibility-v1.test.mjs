import test from 'node:test';
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {runReportExtension} from './original-report-extension-v1.mjs';
import {createOriginalPanelCompatibility} from './original-panel-compatibility-v1.mjs';
const origin='https://br-noisy-mode-bess53yc-auditarsst.compute.c-9.us-east-2.aws.neon.tech',email='admin@example.test';
const env={NEON_BRANCH_ID:'br-noisy-mode-bess53yc',SST_ENVIRONMENT:'homologacao',SST_ORIGINAL_PANEL_QA:'true',SST_ADMIN_QA_EMAIL:email,SST_LOGIN_LIMIT_SECRET:'x'.repeat(32),SST_DATABASE_URL:'postgresql://auditar_sst_native_login:qa@ep-divine-butterfly-bea0o7k0.c-9.us-east-2.aws.neon.tech/neondb'};
const req=(method,args=[],token='',site=origin)=>new Request(origin+'/api/legacy',{method:'POST',headers:{Origin:site,'Content-Type':'application/json',...(token?{Authorization:'Bearer '+token}:{})},body:JSON.stringify({method,args})});
function fixture({allowed=true,role='admin',authOK=true,clientEligible=false}={}){
 let calls=[],authCalls=0,closed=0;const sessions=new Map();
 const transaction=async(subject,fn)=>fn(async(sql,args=[])=>{
 calls.push([subject,sql,args]);let result;
 if(sql.includes('native_login_allow_v1'))return {rows:[{allowed}]};
 if(sql.includes('device_session'))result={ok:true,role,globalLegacyAccess:true,account:'qa-subject',name:'Administrador QA'};
 else if(sql.includes('original_client_login_profile_v1'))result=clientEligible?{ok:true,role:'cliente',name:'Cliente QA',account:'qa-subject'}:{ok:false};
 else if(sql.includes('original_panel_session_v1')){
 const [mode,h,ttl]=args;
 if(mode==='issue'){assert.equal(subject,'qa-subject');assert.ok(ttl<=600&&ttl>0);sessions.set(h,subject);result={ok:true};}
 else if(mode==='resolve'){assert.equal(subject,'');if(!sessions.has(h))throw Object.assign(Error('not found'),{code:'42501'});result={ok:true,subject:sessions.get(h)};}
 else{sessions.delete(h);result={ok:true};}
 }else if(sql.includes('panel_session_v1'))result={ok:true,role:'admin',globalAdmin:true};
 else if(sql.includes('original_visible_catalog_v1'))result={ok:true,user:{role:'admin'},companies:[]};
 else if(sql==='SET TRANSACTION READ ONLY')return {};
 else throw Error('unexpected SQL');
 return {rows:[{result}]};
 });
 const h=createOriginalPanelCompatibility({env,Pool:class{async end(){closed++;}},jose:{decodeJwt:()=>({exp:Math.floor(Date.now()/1000)+900})},preflight:async()=>({ok:true}),makeDatabase:()=>({transaction}),makeAuth:()=>({login:async()=>{authCalls++;return authOK?{subject:'qa-subject',token:'provider.jwt.secret'}:null;},verify:async()=> 'qa-subject'})});
 return {h,calls,sessions,counts:()=>[authCalls,closed]};
}
test('original login contract, hashed session, authenticated read and actual logout revocation',async()=>{
 const f=fixture(),r=await f.h(req('agUnifiedLogin',[email,'qa-password']));
 assert.equal(r.status,200);const d=await r.json();assert.equal(d.portalMode,'individual');assert.equal(d.user.role,'admin');assert.match(d.token,/^[a-f0-9]{64}$/);assert.ok(!JSON.stringify(d).includes('provider.jwt.secret'));
 assert.ok(f.sessions.has(createHash('sha256').update(d.token).digest('hex')));assert.ok(!f.sessions.has(d.token));
 const s=await f.h(req('clientPortalStartData',[],d.token));assert.equal(s.status,200);assert.equal((await s.json()).ok,true);
 assert.equal((await f.h(req('clientPortalLogout',[],d.token))).status,200);
 assert.equal((await f.h(req('clientPortalStartData',[],d.token))).status,401);assert.equal(f.sessions.size,0);assert.deepEqual(f.counts(),[1,4]);
});
test('bad origin and unknown account rejected without auth; no session on denied or invalid login',async()=>{
 const f=fixture();assert.equal((await f.h(req('agUnifiedLogin',[email,'qa-password'],'','https://other.test'))).status,403);
 assert.equal((await f.h(req('agUnifiedLogin',['other@example.test','qa-password']))).status,403);assert.equal(f.sessions.size,0);
 for(const opts of [{allowed:false},{role:'tecnico'},{authOK:false}]){
 const x=fixture(opts);assert.notEqual((await x.h(req('agUnifiedLogin',[email,'qa-password']))).status,200);assert.equal(x.sessions.size,0);
 }
});
test('external report import and publication require staff, scoped company and fixed SQL modes',async()=>{
 const company='00000000-0000-4000-8000-000000000001',report='00000000-0000-4000-8000-000000000002';
 const fixture=(role,scope=true)=>{const calls=[];return {calls,transaction:async(subject,fn)=>fn(async(sql,args)=>{calls.push([sql,args]);if(sql==='SET TRANSACTION READ ONLY')return {};if(sql.includes('panel_session_v1'))return {rows:[{result:{ok:true,role}}]};if(sql.includes('original_visible_catalog_v1'))return {rows:[{result:{ok:scope,company:{id:scope?company:report}}}]};return {rows:[{result:{ok:true,status:'draft'}}]};})};};
 for(const method of ['clientPortalExternalReportUpload','clientPortalExternalReportPublish']){
 const payload={method,args:[company,report,{filename:'test.pdf',base64:'x'}]};
 const denied=fixture('cliente');assert.equal((await runReportExtension({payload,subject:'qa',transaction:denied.transaction})).status,403);assert.equal(denied.calls.length,1);
 const outside=fixture('tecnico',false);assert.equal((await runReportExtension({payload,subject:'qa',transaction:outside.transaction})).status,403);assert.equal(outside.calls.length,2);
 const staff=fixture('admin');assert.equal((await runReportExtension({payload,subject:'qa',transaction:staff.transaction})).status,200);
 assert.equal(staff.calls[2][1][2],method.endsWith('Upload')?'upload':'publish');assert.ok(staff.calls[2][0].includes('external_report_v1'));assert.ok(!staff.calls.some(x=>x[0]==='SET TRANSACTION READ ONLY'));
 }
 const client=fixture('cliente');assert.equal((await runReportExtension({payload:{method:'clientPortalExternalReportList',args:[company]},subject:'qa',transaction:client.transaction})).status,403);
 const followup=fixture('cliente');assert.equal((await runReportExtension({payload:{method:'clientPortalFollowupOverview',args:[company]},subject:'qa',transaction:followup.transaction})).status,200);assert.equal(followup.calls[0][0],'SET TRANSACTION READ ONLY');assert.match(followup.calls.at(-1)[0],/company_followup_v1/);
 const bad=fixture('admin');assert.equal((await runReportExtension({payload:{method:'clientPortalExternalReportUpload',args:[company,'invalid',{}]},subject:'qa',transaction:bad.transaction})).status,400);assert.equal(bad.calls.length,0);
});

test('access record requires client identity, valid company scope and no client-supplied timestamp',async()=>{
 const company='00000000-0000-4000-8000-000000000001';
 const calls=[];
 const make=role=>async(subject,fn)=>fn(async(sql,args)=>{calls.push([sql,args]);if(sql.includes('panel_session_v1'))return {rows:[{result:{ok:true,role}}]};if(sql.includes('original_visible_catalog_v1'))return {rows:[{result:{ok:true,company:{id:company}}}]};if(sql.includes('original_record_client_access_v1'))return {rows:[{result:{ok:true}}]};throw Error('unexpected SQL');});
 const payload={method:'clientPortalRecordAccess',args:[company]};
 for(const role of ['admin','tecnico']){calls.length=0;assert.equal((await runReportExtension({payload,subject:'qa',transaction:make(role)})).status,403);assert.equal(calls.length,1);}
 calls.length=0;assert.equal((await runReportExtension({payload,subject:'qa',transaction:make('cliente')})).status,200);assert.deepEqual(calls.at(-1),['SELECT auditar_sst.original_record_client_access_v1($1::uuid) AS result',[company]]);
 calls.length=0;assert.equal((await runReportExtension({payload:{...payload,args:[company,'2026-01-01']},subject:'qa',transaction:make('cliente')})).status,400);assert.equal(calls.length,0);
});

test('live plan mutations enforce client/staff roles and company scope',async()=>{
 const c='00000000-0000-4000-8000-000000000001',f='00000000-0000-4000-8000-000000000002',calls=[];
 const make=(role,scope=true)=>async(subject,fn)=>fn(async(sql,args)=>{calls.push([sql,args]);if(sql==='SET TRANSACTION READ ONLY')return {};if(sql.includes('panel_session_v1'))return {rows:[{result:{ok:true,role}}]};if(sql.includes('original_visible_catalog_v1'))return {rows:[{result:{ok:scope,company:{id:c}}}]};if(sql.includes('original_live_plan_v1'))return {rows:[{result:{ok:true}}]};throw Error('unexpected SQL');});
 for(const [suffix,allowed,denied,mode] of [['Progress','cliente','tecnico','progress'],['Submit','cliente','admin','submit'],['Extension','cliente','admin','extension'],['Save','admin','cliente','save'],['Review','tecnico','cliente','review']]){
 const payload={method:'clientPortalLivePlan'+suffix,args:[c,f,{operationId:f}]};
 calls.length=0;assert.equal((await runReportExtension({payload,subject:'qa',transaction:make(denied)})).status,403);
 assert.equal(calls.length,1);
 calls.length=0;assert.equal((await runReportExtension({payload,subject:'qa',transaction:make(allowed,false)})).status,403);
 assert.equal(calls.length,2);
 calls.length=0;assert.equal((await runReportExtension({payload,subject:'qa',transaction:make(allowed)})).status,200);
 assert.equal(calls.at(-1)[1][2],mode);assert.match(calls.at(-1)[0],/original_live_plan_v1/);
 }
 calls.length=0;assert.equal((await runReportExtension({payload:{method:'clientPortalLivePlanRead',args:[c,f]},subject:'qa',transaction:make('cliente')})).status,200);assert.equal(calls[0][0],'SET TRANSACTION READ ONLY');
});

test('verified assigned client can authenticate; other accounts receive no session',async()=>{
 const f=fixture({clientEligible:true}),r=await f.h(req('agUnifiedLogin',['client@example.test','qa-password']));assert.equal(r.status,200);const d=await r.json();assert.equal(d.user.role,'cliente');assert.equal(f.sessions.size,1);
 const denied=fixture(),x=await denied.h(req('agUnifiedLogin',['unknown@example.test','qa-password']));assert.equal(x.status,403);assert.equal(denied.sessions.size,0);
 const invalid=fixture({clientEligible:true,authOK:false});assert.equal((await invalid.h(req('agUnifiedLogin',['client@example.test','wrong']))).status,401);assert.equal(invalid.sessions.size,0);
});

test('conversation routes use fixed modes and scope; inbox is read only, reads mark seen',async()=>{
 const company='00000000-0000-4000-8000-000000000001',calls=[];
 const make=scope=>async(subject,fn)=>fn(async(sql,args)=>{calls.push([sql,args]);if(sql==='SET TRANSACTION READ ONLY')return {};if(sql.includes('panel_session_v1'))return {rows:[{result:{ok:true,role:'cliente'}}]};if(sql.includes('original_visible_catalog_v1'))return {rows:[{result:{ok:scope,company:{id:company}}}]};if(sql.includes('original_conversation_v1'))return {rows:[{result:{ok:true}}]};throw Error('unexpected SQL');});
 for(const [suffix,args,mode] of [['Inbox',[company],'inbox'],['Read',[company,'GERAL'],'read'],['Post',[company,'GERAL',{requestId:'qa-message',message:'Teste'}],'post']]){
 calls.length=0;const payload={method:'clientPortalConversation'+suffix,args};
 assert.equal((await runReportExtension({payload,subject:'qa',transaction:make(true)})).status,200);
 assert.equal(calls.at(-1)[1][2],mode);assert.equal(calls[0][0]==='SET TRANSACTION READ ONLY',mode==='inbox');
 assert.equal((await runReportExtension({payload,subject:'qa',transaction:make(false)})).status,403);
 }
 assert.equal((await runReportExtension({payload:{method:'clientPortalConversationRead',args:[company,'bad']},subject:'qa',transaction:make(true)})).status,400);
});

test('plan draft routes are scoped and use fixed read/write/delete modes',async()=>{
 const c='00000000-0000-4000-8000-000000000001',id='00000000-0000-4000-8000-000000000002',calls=[];
 const tx=scope=>async(subject,fn)=>fn(async(sql,args)=>{calls.push([sql,args]);if(sql==='SET TRANSACTION READ ONLY')return {};if(sql.includes('panel_session_v1'))return {rows:[{result:{ok:true,role:'cliente'}}]};if(sql.includes('original_visible_catalog_v1'))return {rows:[{result:{ok:scope,company:{id:c}}}]};if(sql.includes('original_plan_draft_v1'))return {rows:[{result:{ok:true}}]};throw Error('unexpected SQL');});
 for(const [suffix,mode] of [['Read','read'],['Write','write'],['Delete','delete']]){
 const payload={method:'clientPortalPlanDraft'+suffix,args:[c,id,{kind:'submit'}]};
 calls.length=0;assert.equal((await runReportExtension({payload,subject:'qa',transaction:tx(true)})).status,200);
 assert.equal(calls.at(-1)[1][2],mode);assert.equal(calls[0][0]==='SET TRANSACTION READ ONLY',mode==='read');
 assert.equal((await runReportExtension({payload,subject:'qa',transaction:tx(false)})).status,403);
 }
});

test('visit contracts require admin role and matching company contract scope',async()=>{
 const c='00000000-0000-4000-8000-000000000001',k='00000000-0000-4000-8000-000000000002',calls=[];
 const tx=(role,scope=true)=>async(subject,fn)=>fn(async(sql,args)=>{calls.push([sql,args]);if(sql==='SET TRANSACTION READ ONLY')return {};if(sql.includes('panel_session_v1'))return {rows:[{result:{ok:true,role}}]};if(sql.includes('original_visible_catalog_v1'))return {rows:[{result:{ok:scope,company:{id:c}}}]};if(sql.includes('original_visit_contract_v1'))return {rows:[{result:{ok:true}}]};throw Error('unexpected SQL');});
 for(const [suffix,mode] of [['Read','read'],['Save','save'],['Link','link'],['Unlink','unlink']]){
 const payload={method:'clientPortalVisitContract'+suffix,args:mode==='read'?[c]:[c,k,{contractId:k}]};
 calls.length=0;assert.equal((await runReportExtension({payload,subject:'qa',transaction:tx('admin')})).status,200);
 assert.equal(calls.at(-1)[1][1],mode);assert.equal(calls[0][0]==='SET TRANSACTION READ ONLY',mode==='read');
 assert.equal((await runReportExtension({payload,subject:'qa',transaction:tx('cliente')})).status,403);
 assert.equal((await runReportExtension({payload,subject:'qa',transaction:tx('tecnico')})).status,403);
 assert.equal((await runReportExtension({payload,subject:'qa',transaction:tx('admin',false)})).status,403);
 }
 assert.equal((await runReportExtension({payload:{method:'clientPortalVisitContractSave',args:[c,k,{contractId:c}]},subject:'qa',transaction:tx('admin')})).status,400);
});

test('visit agenda read and save are admin-only and company scoped',async()=>{
 const c='00000000-0000-4000-8000-000000000001',k='00000000-0000-4000-8000-000000000002',calls=[];
 const tx=(role,scope=true)=>async(subject,fn)=>fn(async(sql,args)=>{calls.push([sql,args]);if(sql==='SET TRANSACTION READ ONLY')return {};if(sql.includes('panel_session_v1'))return {rows:[{result:{ok:true,role}}]};if(sql.includes('original_visible_catalog_v1'))return {rows:[{result:{ok:scope,company:{id:c}}}]};if(sql.includes('original_visit_agenda_v1'))return {rows:[{result:{ok:true,events:[]}}]};throw Error('unexpected SQL');});
 for(const [suffix,mode] of [['Read','read'],['Save','save']]){
 const payload={method:'clientPortalVisitAgenda'+suffix,args:mode==='read'?[c]:[c,k,{agendaId:k}]};
 calls.length=0;assert.equal((await runReportExtension({payload,subject:'qa',transaction:tx('admin')})).status,200);
 assert.equal(calls.at(-1)[1][1],mode);assert.equal(calls[0][0]==='SET TRANSACTION READ ONLY',mode==='read');
 assert.equal((await runReportExtension({payload,subject:'qa',transaction:tx('cliente')})).status,403);
 assert.equal((await runReportExtension({payload,subject:'qa',transaction:tx('tecnico')})).status,403);
 assert.equal((await runReportExtension({payload,subject:'qa',transaction:tx('admin',false)})).status,403);
 }
 assert.equal((await runReportExtension({payload:{method:'clientPortalVisitAgendaSave',args:[c,k,{agendaId:c}]},subject:'qa',transaction:tx('admin')})).status,400);
});

test('deadline center is read-only, admin-only, and scoped to one company',async()=>{
 const c='00000000-0000-4000-8000-000000000001',calls=[];
 const tx=(role,scope=true)=>async(subject,fn)=>fn(async(sql,args)=>{calls.push([sql,args]);if(sql==='SET TRANSACTION READ ONLY')return {};if(sql.includes('panel_session_v1'))return {rows:[{result:{ok:true,role}}]};if(sql.includes('original_visible_catalog_v1'))return {rows:[{result:{ok:scope,company:{id:c}}}]};if(sql.includes('original_deadline_center_v1'))return {rows:[{result:{ok:true,items:[]}}]};throw Error('unexpected SQL');});
 const payload={method:'clientPortalDeadlineCenterRead',args:[c]};
 assert.equal((await runReportExtension({payload,subject:'qa',transaction:tx('admin')})).status,200);
 assert.equal(calls[0][0],'SET TRANSACTION READ ONLY');assert.deepEqual(calls.at(-1)[1],[c]);
 for(const role of ['cliente','tecnico']){calls.length=0;assert.equal((await runReportExtension({payload,subject:'qa',transaction:tx(role)})).status,403);assert.ok(!calls.some(x=>x[0].includes('original_deadline_center_v1')));}
 assert.equal((await runReportExtension({payload,subject:'qa',transaction:tx('admin',false)})).status,403);
 assert.equal((await runReportExtension({payload:{...payload,args:['invalid']},subject:'qa',transaction:tx('admin')})).status,400);
});

test('notification read receipt is authenticated, company scoped, and accepts only fixed UUID arguments',async()=>{
 const c='00000000-0000-4000-8000-000000000001',n='00000000-0000-4000-8000-000000000043',calls=[];
 const transaction=async(subject,fn)=>fn(async(sql,args)=>{calls.push([sql,args]);if(sql.includes('panel_session_v1'))return {rows:[{result:{ok:true,role:'cliente'}}]};if(sql.includes('original_visible_catalog_v1'))return {rows:[{result:{ok:true,company:{id:c}}}]};if(sql.includes('original_alert_mark_read_v1'))return {rows:[{result:{ok:true,notificationId:n}}]};throw Error('unexpected SQL');});
 const payload={method:'clientPortalNotificationMarkRead',args:[c,n]};
 assert.equal((await runReportExtension({payload,subject:'qa',transaction})).status,200);
 assert.deepEqual(calls.at(-1)[1],[c,n]);
 assert.equal((await runReportExtension({payload:{...payload,args:[c,'invalid']},subject:'qa',transaction})).status,400);
 assert.equal((await runReportExtension({payload:{...payload,args:[c,n,{}]},subject:'qa',transaction})).status,400);
});

test('validity control and mail preferences have fixed parameters and distinct write permissions',async()=>{
 const c='00000000-0000-4000-8000-000000000001',n='00000000-0000-4000-8000-000000000046';
 for(const role of ['admin','tecnico','cliente']){
 const calls=[],transaction=async(subject,fn)=>fn(async(sql,args)=>{calls.push([sql,args]);if(sql==='SET TRANSACTION READ ONLY')return {rows:[]};if(sql.includes('panel_session_v1'))return {rows:[{result:{ok:true,role}}]};if(sql.includes('original_visible_catalog_v1'))return {rows:[{result:{ok:true,company:{id:c}}}]};if(sql.includes('original_validity_register_v1')||sql.includes('treatment_email_preferences'))return {rows:[{result:{ok:true,companyId:c}}]};throw Error('unexpected SQL');});
 const invoke=(method,args)=>runReportExtension({payload:{method,args},subject:'qa',transaction});
 assert.equal((await invoke('clientPortalValidityRead',[c])).status,role==='cliente'?403:200);
 assert.equal((await invoke('clientPortalValiditySave',[c,n,{recordId:n}])).status,role==='admin'?200:403);
 assert.equal((await invoke('clientPortalValiditySave',[c,n,{recordId:c}])).status,400);
 const pref={enabled:false,correcoes:false,apoio:false,respostas:false,validacoes:false};
 assert.equal((await invoke('clientPortalEmailPrefsSave',[c,pref])).status,200);
 assert.equal((await invoke('clientPortalEmailPrefsSave',[c,{...pref,[role==='cliente'?'apoio':'respostas']:true}])).status,400);
 }
});

test('panel update email settings accept only an administrative company toggle',async()=>{
 const c='00000000-0000-4000-8000-000000000001';
 for(const role of ['admin','tecnico','cliente']){
 const calls=[],transaction=async(subject,fn)=>fn(async(sql,args)=>{calls.push([sql,args]);if(sql.includes('panel_session_v1'))return {rows:[{result:{ok:true,role}}]};if(sql.includes('original_visible_catalog_v1'))return {rows:[{result:{ok:true,company:{id:c}}}]};if(sql.includes('panel_update_email_admin_v1'))return {rows:[{result:{ok:true,deliveryConfigured:false}}]};throw Error('unexpected SQL');});
 const invoke=args=>runReportExtension({payload:{method:'clientPortalPanelEmailSave',args},subject:'qa',transaction});
 assert.equal((await invoke([c,{enabled:true}])).status,role==='admin'?200:403);
 if(role==='admin')assert.deepEqual(calls.at(-1)[1],[c,'{"enabled":true}']);
 for(const value of [{enabled:'true'},{enabled:true,email:'qa@example.test'},null])assert.equal((await invoke([c,value])).status,400);
 }
});
