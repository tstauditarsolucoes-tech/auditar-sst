import test from 'node:test';
import assert from 'node:assert/strict';
import http from 'node:http';
import {createHash} from 'node:crypto';
import {readFileSync} from 'node:fs';
import {Script} from 'node:vm';
import {fullPanelEnabled,createFullPanelPage,createFullPanelApi,createLegacyHttp} from './original-panel-runtime.mjs';

const origin='https://auditar-sst-qa.fly.dev';
const qaEnv={FLY_APP_NAME:'auditar-sst-qa',SST_ENVIRONMENT:'homologacao',SST_ORIGINAL_FULL_PANEL_QA:'true'};
const ref=new URL('../reference_sources/vercel-auditar-sst-dpl_3ZmYC3wMNGjcLDsnspAgyp94ksqa/src/public/',import.meta.url);
const source={
 'src/public/index.html':readFileSync(new URL('index.html',ref)).toString('base64'),
 'src/public/cliente-original.js':readFileSync(new URL('cliente-original.js',ref)).toString('base64'),
 'src/public/auditar-transport.js':readFileSync(new URL('auditar-transport.js',ref)).toString('base64'),
 professionalCss:readFileSync(new URL('../feature_sources/panel-professional-v15.css',import.meta.url)).toString('base64')
};
const subject='00d07c3a-13b2-4228-bbbe-c5dac34336f3',admin='54925d6f-287b-49ac-90de-2b522fe6769d';
const company='edc46cd9-3b25-4b80-9a01-21218d7def89';

test('full panel flag is off by default and only allowed in the QA app',()=>{
 assert.equal(fullPanelEnabled({},'auditar-sst-qa'),false);
 assert.equal(fullPanelEnabled(qaEnv,'auditar-sst-qa'),true);
 for(const [env,app] of [[qaEnv,'auditar-sst-prod'],[{...qaEnv,FLY_APP_NAME:'auditar-sst-prod'},'auditar-sst-qa'],[{...qaEnv,SST_ENVIRONMENT:'producao'},'auditar-sst-qa'],[{...qaEnv,SST_ORIGINAL_FULL_PANEL_QA:'1'},'auditar-sst-qa']])
  assert.throws(()=>fullPanelEnabled(env,app),/full_panel_not_allowed/);
});

async function serve(handler,fn){
 const server=http.createServer(handler);await new Promise(r=>server.listen(0,'127.0.0.1',r));
 try{return await fn('http://127.0.0.1:'+server.address().port);}finally{await new Promise(r=>server.close(r));}
}

test('page serves the verified original panel with theme, navigation fix and first-access link',async()=>{
 const page=await createFullPanelPage({source,firstAccess:true});
 await serve(async(req,res)=>{if(!await page(req,res,req.url.split('?')[0])){res.statusCode=404;res.end();}},async b=>{
  for(const path of ['/cliente','/cliente/','/cliente?from=app']){
   const r=await fetch(b+path);assert.equal(r.status,200);assert.match(r.headers.get('content-type'),/text\/html/);
   const html=await r.text();
   assert.ok(html.includes('<link rel="stylesheet" href="/panel-professional-v15.css">'));
   assert.ok(html.includes('<a href="/primeiro-acesso">Primeiro acesso de homologação</a>'));
   assert.ok(html.includes('<label for="clientEmail">E-mail de acesso do cliente</label><input id="clientEmail" type="email"'));
   assert.ok(html.includes('<input id="clientPassword" type="hidden">')&&!html.includes('Senha inicial (mínimo 8 caracteres')&&html.includes('<div class="hidden"><label for="clientContactEmail">'));
   assert.ok(html.includes('<script src="/auditar-transport.js"></script>'));
   assert.match(r.headers.get('content-security-policy'),/script-src 'self'/);
  }
  const js=await (await fetch(b+'/cliente-original.js')).text();
  assert.ok(js.includes('Selecione uma empresa para consultar este módulo.'));
  assert.ok(js.includes('function auditarFlyJpeg(')&&js.includes('reviewedForPrivacy:true'));
  // Client access by e-mail: no password field, invitation states in the list.
  assert.ok(js.includes("username:username")===false&&js.includes("value.trim(),email:username,")&&js.includes("companyId:companyId,active:$('clientActive').checked")&&!js.includes('password:password')&&!js.includes('Defina uma senha de pelo menos 8'));
  assert.ok(js.includes("Informe um e-mail válido para o acesso do cliente.")&&js.includes('Convite pendente: aguardando o primeiro acesso')&&js.includes("text('div','E-mail: '+(user.email||'—'),'muted'),"));
  assert.ok(js.includes("$('clientEmail').readOnly=!!user&&!user.pending;"));
  assert.doesNotThrow(()=>new Script(js));
  for(const m of ['clientPortalAdminCancelClientInvite','clientPortalAdminDeleteManagementRecord','agUnitPublishedPdfList','agUnitPublishedPdfFile','clientPortalAdminPublishedPdfList','clientPortalAdminPublishedPdfFile','clientPortalAdminReportPdf','agPhotoEvidenceList','agPhotoEvidenceFile','clientPortalAdminPhotoEvidenceList','clientPortalAdminPhotoEvidenceFile','agGroupRollup','agSaveVisit','agSaveAction','agUploadFile','agPublishVisit','agVerifyEvidence','vGroupDraftList'])assert.ok(js.includes(m),m);
  const transport=Buffer.from(await (await fetch(b+'/auditar-transport.js')).arrayBuffer());
  assert.equal(createHash('sha1').update(transport).digest('hex'),'fc3d1ada58669e570a930956246eb38b5071d9e9');
  const css=await (await fetch(b+'/panel-professional-v15.css')).text();assert.ok(css.includes('--sst-navy'));
  assert.equal((await fetch(b+'/cliente',{method:'HEAD'})).status,200);
  for(const path of ['/index.html','/cliente/extra','/manifest.json'])assert.equal((await fetch(b+path)).status,404);
 });
 const invitePage=await createFullPanelPage({source,firstAccess:true,firstAccessLabel:'Primeiro acesso do cliente'});
 await serve(async(req,res)=>{if(!await invitePage(req,res,req.url.split('?')[0])){res.statusCode=404;res.end();}},async b=>{
  assert.ok((await (await fetch(b+'/cliente')).text()).includes('<a href="/primeiro-acesso">Primeiro acesso do cliente</a>'));
 });
 const noLink=await createFullPanelPage({source,firstAccess:false});
 await serve(async(req,res)=>{if(!await noLink(req,res,req.url.split('?')[0])){res.statusCode=404;res.end();}},async b=>{
  assert.equal((await (await fetch(b+'/cliente')).text()).includes('/primeiro-acesso'),false);
 });
 await assert.rejects(createFullPanelPage({source:{...source,'src/public/index.html':Buffer.from('<html></html>').toString('base64')},firstAccess:true}),/original_ui_hash_mismatch/);
});

const jwtFor=exp=>'h.'+Buffer.from(JSON.stringify({exp})).toString('base64url')+'.s';
const jose={decodeJwt:t=>JSON.parse(Buffer.from(t.split('.')[1],'base64url').toString())};
function harness({clientProfile,device,limit=true,loginSubject=subject,configMissing=false,createMedia=null,legacySessions=false,groupManualBinding=null,manualMissing=false}={}){
 const log=[];const sessions=new Map();
 const transaction=async(sub,cb)=>cb(async(sql,args=[])=>{
  log.push({sub,sql,args});
  if(sql.includes('original_client_login_profile_v1')){if(clientProfile instanceof Error)throw clientProfile;return {rows:[{result:clientProfile}]};}
  if(sql.includes('device_session()')){if(device instanceof Error)throw device;return {rows:[{result:device}]};}
  if(sql.includes('original_panel_session_v1')){
   const [mode,h,ttl]=args;
   if(mode==='issue'){if(legacySessions&&ttl>600)throw Object.assign(Error('invalid lifetime'),{code:'22023'});sessions.set(h,sub);return {rows:[{result:{ok:true}}]};}
   if(mode==='revoke'){sessions.delete(h);return {rows:[{result:{ok:true}}]};}
   if(!sessions.has(h))throw Object.assign(Error('forbidden'),{code:'42501'});
   return {rows:[{result:{ok:true,subject:sessions.get(h)}}]};
  }
  if(sql==='SET TRANSACTION READ ONLY')return {rows:[]};
  if(sql.includes('panel_session_v1()'))return {rows:[{result:{ok:true,role:sub===admin?'admin':'cliente',globalAdmin:sub===admin}}]};
  if(sql.includes('business_catalog()'))return {rows:[{result:{ok:true,user:{role:'admin'},groups:[],units:[],visits:[],actions:[]}}]};
  if(sql.includes('original_group_manual_v1')){
   if(manualMissing)throw Object.assign(Error('missing'),{code:'42883'});
   assert.equal(sub,admin);assert.deepEqual(args,['list','{}']);
   return {rows:[{result:{ok:true,visits:[{id:company,status:'draft'}],actions:[]}}]};
  }
  if(sql.includes('original_alert_center_v1'))return {rows:[{result:{ok:true,alerts:[],companyId:args[0]}}]};
  if(sql.includes('original_client_pdfs_v1($1::uuid,NULL,NULL)'))return {rows:[{result:{ok:true,items:[{inspectionId:company,fileId:company,source:'app'}]}}]};
  if(sql.includes('original_global_agenda_v1'))return {rows:[{result:{ok:true,items:[]}}]};
  if(sql.includes('original_panel_archive_change_v1'))return {rows:[{result:{ok:true,archived:args[1],changed:true}}]};
  if(sql.includes('original_visible_catalog_v1(NULL,false)'))return {rows:[{result:{ok:true,companies:[{id:company,name:'B'},{id:'not-a-uuid'}]}}]};
  if(sql.includes('original_management_record_v1(')){if(configMissing)throw Object.assign(Error('missing'),{code:'42883'});return {rows:[{result:{ok:true,records:{[company]:{agenda:[{id:company,title:'Reunião CIPA'}],documents:[],incidents:[],requests:[]}}}}]};}
  if(sql.includes('original_panel_config_v1(')){if(configMissing)throw Object.assign(Error('missing'),{code:'42883'});return {rows:[{result:{ok:true,configs:{[company]:{audience:'diretoria',modules:{cipa:false},home:{},highlights:[],order:[]}}}}]};}
  throw Error('unexpected sql '+sql);
 });
 const auth={login:async(email,password)=>password==='correct-password'?{subject:loginSubject,token:jwtFor(Math.floor(Date.now()/1000)+900)}:null,verify:async()=>loginSubject};
 const limits=[];
 const api=createFullPanelApi({origin,transaction,auth,jose,createMedia,groupManualBinding,limitLogin:async({request,email})=>{limits.push(email);return limit;}});
 return {api,log,limits,sessions};
}
const call=(api,body,{token,origin:o=origin,method='POST',path='/api/legacy'}={})=>api(new Request(origin+path,{method,headers:{'Content-Type':'application/json',...(o?{Origin:o}:{}),...(token?{Authorization:'Bearer '+token}:{})},...(method==='POST'?{body:JSON.stringify(body)}:{})}));

test('original PDF download resolves the opaque client session before the R2 media stage',async()=>{
 const received=[],bytes=Buffer.from('%PDF-1.4 synthetic test file');
 const h=harness({clientProfile:{ok:true,role:'cliente',account:subject,name:'Fixture'},createMedia:options=>async req=>{
  const token=req.headers.get('authorization').slice(7);
  received.push({subject:await options.verify(token),path:new URL(req.url).pathname});
  return new Response(bytes,{headers:{'content-type':'application/pdf','content-length':String(bytes.length),'x-content-sha256':createHash('sha256').update(bytes).digest('hex')}});
 }});
 const body={method:'clientPortalPublishedPdfFile',args:[company,company,company]};
 assert.equal((await call(h.api,body)).status,401);
 assert.equal(received.length,0);
 const response=await call(h.api,{method:'agUnifiedLogin',args:['fixture@example.invalid','correct-password']});
 const {token}=await response.json();
 assert.match(token,/^[0-9a-f]{64}$/);
 const download=await call(h.api,body,{token});
 assert.equal(download.status,200);
 assert.equal((await download.json()).base64,bytes.toString('base64'));
 assert.deepEqual(received,[{subject,path:'/api/v1/companies/'+company+'/published-inspections/'+company+'/media/pdf/'+company}]);
 assert.equal(h.log.some(x=>x.sql.includes('original_client_pdfs_v1($1::uuid,$2::uuid,$3::uuid)')),false);
 await call(h.api,{method:'agLogout',args:[]},{token});
 assert.equal((await call(h.api,body,{token})).status,401);
 assert.equal(received.length,1);
});

test('client login issues an opaque session and reads only through the legacy read router',async()=>{
 const h=harness({clientProfile:{ok:true,role:'cliente',account:subject,name:'QA Cliente B'}});
 const login=await call(h.api,{method:'agUnifiedLogin',args:['  TSTAUDITARSOLUCOES+sstqa-20261223-cliente-b@gmail.com ','correct-password']});
 assert.equal(login.status,200);
 const d=await login.json();
 assert.equal(d.ok,true);assert.match(d.token,/^[0-9a-f]{64}$/);assert.deepEqual(d.user,{name:'QA Cliente B',role:'cliente'});assert.equal(d.portalMode,'individual');
 assert.deepEqual(h.limits,['tstauditarsolucoes+sstqa-20261223-cliente-b@gmail.com']);
 const issue=h.log.find(x=>x.sql.includes('original_panel_session_v1')&&x.args[0]==='issue');
 assert.equal(issue.sub,subject);assert.notEqual(issue.args[1],d.token);assert.equal(issue.args[2],1800);
 const alerts=await call(h.api,{method:'clientPortalCompanyAlerts',args:[company]},{token:d.token});
 assert.equal(alerts.status,200);assert.deepEqual(await alerts.json(),{ok:true,alerts:[],companyId:company});
 assert.ok(h.log.some(x=>x.sql==='SET TRANSACTION READ ONLY'&&x.sub===subject));
 // A client cannot use an Auditar-admin read.
 assert.equal((await call(h.api,{method:'clientPortalGlobalAgenda',args:['2026-12-01','2026-12-31']},{token:d.token})).status,403);
 // Functions without a mapping stay closed.
 assert.equal((await call(h.api,{method:'agGroupRollup',args:[]},{token:d.token})).status,400);
 assert.equal((await call(h.api,{method:'agGroupRollup',args:[company]},{token:d.token})).status,403);
 assert.equal((await call(h.api,{method:'agUnknown',args:[]},{token:d.token})).status,404);
 assert.equal((await call(h.api,{method:'clientPortalAdminSaveClient',args:[]},{token:d.token})).status,400);
 const out=await call(h.api,{method:'clientPortalLogout',args:[]},{token:d.token});assert.equal(out.status,200);
 assert.equal(h.sessions.size,0);
 assert.equal((await call(h.api,{method:'clientPortalCompanyAlerts',args:[company]},{token:d.token})).status,401);
});

test('Auditar global admin may log in; technicians and wrong passwords may not',async()=>{
 const denied=Object.assign(Error('not a client'),{code:'42501'});
 const a=harness({clientProfile:denied,device:{ok:true,role:'admin',account:admin,name:'QA ADM',globalLegacyAccess:true},loginSubject:admin});
 const r=await call(a.api,{method:'agUnifiedLogin',args:['tstauditarsolucoes+sstqa-20261223-admin@gmail.com','correct-password']});
 assert.equal(r.status,200);const d=await r.json();assert.deepEqual(d.user,{name:'QA ADM',role:'admin'});
 assert.equal((await call(a.api,{method:'clientPortalGlobalAgenda',args:['2026-12-01','2026-12-31']},{token:d.token})).status,200);
 const t=harness({clientProfile:{ok:false},device:{ok:true,role:'tecnico',account:subject,name:'QA Técnico',globalLegacyAccess:false}});
 assert.equal((await call(t.api,{method:'agUnifiedLogin',args:['tecnico@example.com','correct-password']})).status,403);
 assert.equal(t.sessions.size,0);
 const scoped=harness({clientProfile:{ok:false},device:{ok:true,role:'admin',account:subject,name:'Admin de empresa',globalLegacyAccess:false}});
 assert.equal((await call(scoped.api,{method:'agUnifiedLogin',args:['admin@example.com','correct-password']})).status,403);
 const wrong=harness({clientProfile:{ok:true,role:'cliente',account:subject,name:'x'}});
 assert.equal((await call(wrong.api,{method:'agUnifiedLogin',args:['cliente@example.com','wrong']})).status,401);
 const mismatch=harness({clientProfile:{ok:true,role:'cliente',account:admin,name:'x'}});
 assert.equal((await call(mismatch.api,{method:'agUnifiedLogin',args:['cliente@example.com','correct-password']})).status,403);
});

test('login is rate limited and requests are bound to the QA origin and method',async()=>{
 const h=harness({clientProfile:{ok:true,role:'cliente',account:subject,name:'x'},limit:false});
 assert.equal((await call(h.api,{method:'agUnifiedLogin',args:['cliente@example.com','correct-password']})).status,429);
 assert.equal(h.log.some(x=>x.sql.includes('original_panel_session_v1')),false);
 assert.equal((await call(h.api,{method:'agUnifiedLogin',args:['a@b.co','x']},{origin:'https://evil.example'})).status,403);
 assert.equal((await call(h.api,{method:'agUnifiedLogin',args:['a@b.co','x']},{origin:null})).status,403);
 assert.equal((await call(h.api,null,{method:'GET'})).status,405);
 assert.equal((await call(h.api,{method:'agUnifiedLogin',args:['a@b.co','x']},{path:'/api/legacy?x=1'})).status,405);
 assert.equal(await call(h.api,{method:'x',args:[]},{path:'/api/other'}),null);
 assert.equal((await call(h.api,{method:'clientPortalCompanyAlerts',args:[company]})).status,401);
 assert.equal((await call(h.api,{method:'agUnifiedLogin',args:['a@b.co']})).status,400);
 assert.equal((await call(h.api,{method:'agUnifiedLogin',args:['a@b.co','x'],extra:1})).status,400);
});

test('HTTP adapter forwards only same-origin JSON posts from the Fly proxy',async()=>{
 const seen=[];const clientIps=new WeakMap();
 const handle=async request=>{seen.push({auth:request.headers.get('authorization'),origin:request.headers.get('origin'),ip:clientIps.get(request),body:await request.text()});return Response.json({ok:true},{headers:{'Cache-Control':'private, no-store'}});};
 const adapter=createLegacyHttp(handle,{origin,clientIps,maxBytes:64});
 await serve((req,res)=>adapter(req,res),async b=>{
  const host='auditar-sst-qa.fly.dev';
  const post=(headers,body='{"method":"x","args":[]}')=>new Promise((resolve,reject)=>{
   const req=http.request(b+'/api/legacy',{method:'POST',headers:{host,...headers}},res=>{let d='';res.on('data',c=>d+=c);res.on('end',()=>resolve({status:res.statusCode,body:d}));});
   req.on('error',reject);req.end(body);
  });
  const good={origin,'content-type':'application/json','fly-client-ip':'203.0.113.9',authorization:'Bearer '+'a'.repeat(64)};
  const ok=await post(good);assert.equal(ok.status,200);assert.equal(JSON.parse(ok.body).ok,true);
  assert.deepEqual(seen[0],{auth:'Bearer '+'a'.repeat(64),origin,ip:'203.0.113.9',body:'{"method":"x","args":[]}'});
  assert.equal((await post({...good,origin:'https://evil.example'})).status,403);
  assert.equal((await post({...good,'fly-client-ip':'not-an-ip'})).status,403);
  assert.equal((await post({...good,host:'evil.example'})).status,403);
  assert.equal((await post({...good,'content-type':'text/plain'})).status,415);
  assert.equal((await post({...good,'content-encoding':'gzip'})).status,415);
  assert.equal((await post(good,'x'.repeat(65))).status,413);
  assert.equal(seen.length,1);
 });
});

test('write actions run with the session subject; only the evidence upload may be large',async()=>{
 const denied=Object.assign(Error('not a client'),{code:'42501'});
 const a=harness({clientProfile:denied,device:{ok:true,role:'admin',account:admin,name:'QA ADM',globalLegacyAccess:true},loginSubject:admin});
 const {token}=await (await call(a.api,{method:'agUnifiedLogin',args:['adm@example.com','correct-password']})).json();
 const r=await call(a.api,{method:'clientPortalAdminArchivePanel',args:[company,'Encerrado']},{token});
 assert.equal(r.status,200);assert.equal((await r.json()).ok,true);
 const archive=a.log.find(x=>x.sql.includes('original_panel_archive_change_v1'));
 assert.equal(archive.sub,admin);assert.deepEqual(archive.args,[company,true,'Encerrado']);
 assert.equal((await call(a.api,{method:'clientPortalAdminArchivePanel',args:[company,'x']})).status,401);
 const logo=await call(a.api,{method:'clientPortalCompanyLogo',args:[company]},{token});assert.equal(logo.status,200);assert.deepEqual(await logo.json(),{ok:true,available:false});
 const photo={mimeType:'image/png',base64:'A'.repeat(600000),reviewedForPrivacy:true};
 const big=await call(a.api,{method:'clientPortalSubmitEvidence',args:[company,company,'nota',photo]},{token});
 assert.equal(big.status,400);assert.match((await big.json()).message,/JPG/);
 const tooBig=await call(a.api,{method:'clientPortalSubmitEvidence',args:[company,company,'nota',{...photo,base64:'A'.repeat(1100000)}]},{token});
 assert.equal(tooBig.status,400);assert.equal((await tooBig.json()).message,'Solicitação inválida.');
 const smallOnly=await call(a.api,{method:'clientPortalTreatmentPost',args:[company,'GERAL',{message:'x'.repeat(5000)}]},{token});
 assert.equal(smallOnly.status,400);assert.equal((await smallOnly.json()).message,'Solicitação inválida.');
});

test('catalog reads carry the saved panel configuration and management records when they exist',async()=>{
 for(const configMissing of [false,true]){
  const h=harness({clientProfile:{ok:true,role:'cliente',account:subject,name:'QA Cliente B'},configMissing});
  const {token}=await (await call(h.api,{method:'agUnifiedLogin',args:['cliente@example.com','correct-password']})).json();
  const r=await call(h.api,{method:'clientPortalStartData',args:[]},{token});
  assert.equal(r.status,200);
  const d=await r.json();
  assert.equal(d.ok,true);assert.equal(d.companies.length,2);
  if(configMissing)assert.equal(d.companies[0].panelConfig,undefined);
  else assert.deepEqual(d.companies[0].panelConfig,{audience:'diretoria',modules:{cipa:false},home:{},highlights:[],order:[]});
  if(configMissing)assert.equal(d.companies[0].managementRecords,undefined);
  else assert.deepEqual(d.companies[0].managementRecords,{agenda:[{id:company,title:'Reunião CIPA'}],documents:[],incidents:[],requests:[]});
  const records=h.log.find(x=>x.sql.includes('original_management_record_v1('));
  assert.deepEqual(records.args,['read_many',null,JSON.stringify([company])]);assert.equal(records.sub,subject);
  const many=h.log.find(x=>x.sql.includes('original_panel_config_v1('));
  assert.deepEqual(many.args,['read_many',JSON.stringify([company])]);assert.equal(many.sub,subject);
 }
});

test('panel sessions last 30 minutes, with the 10-minute lifetime kept for a database not yet migrated',async()=>{
 const h=harness({clientProfile:{ok:true,role:'cliente',account:subject,name:'QA Cliente B'},legacySessions:true});
 const r=await call(h.api,{method:'agUnifiedLogin',args:['cliente@example.com','correct-password']});
 assert.equal(r.status,200);
 const issues=h.log.filter(x=>x.sql.includes('original_panel_session_v1')&&x.args[0]==='issue');
 assert.equal(issues.length,2);assert.equal(issues[0].args[2],1800);assert.ok(issues[1].args[2]>=1&&issues[1].args[2]<=600);
 assert.equal(issues[0].args[1],issues[1].args[1]);
});

test('group manual catalog uses opaque ADM session, feature stays closed before migration and for clients',async()=>{
 const binding={get:async()=>{throw Error('unexpected R2');},put:async()=>{throw Error('unexpected R2');}};
 const device={ok:true,account:admin,role:'admin',globalLegacyAccess:true,name:'QA ADM'};
 for(const state of [{groupManualBinding:binding},{groupManualBinding:binding,manualMissing:true},{groupManualBinding:null}]){
  const h=harness({loginSubject:admin,device,...state});
  const login=await call(h.api,{method:'agUnifiedLogin',args:['fixture@example.invalid','correct-password']});assert.equal(login.status,200);
  const {token}=await login.json(),r=await call(h.api,{method:'agBootstrap',args:[]},{token});
  assert.equal(r.status,200);const data=await r.json();
  assert.equal(data.manualAvailable,!!state.groupManualBinding&&!state.manualMissing);
  assert.equal(data.visits.length,data.manualAvailable?1:0);
  assert.ok(h.log.filter(x=>x.sql.includes('original_group_manual_v1')).every(x=>x.sub===admin));
 }
 const c=harness({clientProfile:{ok:true,role:'cliente',account:subject,name:'QA Cliente'},groupManualBinding:binding});
 const l=await call(c.api,{method:'agUnifiedLogin',args:['fixture@example.invalid','correct-password']});const {token}=await l.json();
 assert.equal((await call(c.api,{method:'agBootstrap',args:[]},{token})).status,403);
 assert.equal((await call(c.api,{method:'agSaveVisit',args:[{id:company,unitId:company,date:'2026-12-28',type:'QA',technician:'',summary:'',publish:'no'}]},{token})).status,403);
 assert.equal(c.log.some(x=>x.sql.includes('original_group_manual_v1')),false);
});

test('director opaque session: only scoped group read endpoints, never an original client/ADM action, logout and revocation',async()=>{
 const director='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',g='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',u='cccccccc-cccc-4ccc-8ccc-cccccccccccc';
 const calls=[],sessions=new Set();let enabled=true;
 const transaction=async(s,fn)=>fn(async(sql,args=[])=>{
  calls.push({s,sql,args});const r=result=>({rows:[{result}]});
  if(sql.includes('original_client_login_profile_v1'))throw Object.assign(Error('denied'),{code:'42501'});
  if(sql.includes('device_session()'))throw Object.assign(Error('denied'),{code:'42501'});
  if(sql.includes('original_director_v1')){
   const [mode,json]=args,p=JSON.parse(json);
   if(mode==='profile')return r({ok:true,role:'grupo',name:'Diretoria QA',account:director});
   if(mode==='issue'){assert.equal(s,director);sessions.add(p.hash);return r({ok:true});}
   if(mode==='resolve')return r(enabled&&sessions.has(p.hash)?{ok:true,subject:director}:{ok:false});
   if(mode==='revoke'){sessions.delete(p.hash);return r({ok:true});}
   if(mode==='catalog'){assert.equal(s,director);assert.ok(sessions.has(p.sessionHash));return r({ok:true,user:{role:'grupo'},groups:[{id:g}],units:[{id:u}]});}
   if(mode==='unit'||mode==='rollup'){assert.equal(s,director);assert.ok(sessions.has(p.sessionHash));if(p.id!==(mode==='unit'?u:g))throw Object.assign(Error('not found'),{code:'P0002'});return r({ok:true,linked:true,companies:[{id:company,agUnitId:u}]});}
   throw Error('unexpected director '+mode);
  }
  if(sql.includes('original_panel_session_v1')){
   if(args[0]==='revoke')return r({ok:true});
   throw Object.assign(Error('denied'),{code:'42501'});
  }
  throw Error('unexpected legacy route: '+sql);
 });
 const api=createFullPanelApi({origin,transaction,auth:{login:async()=>({subject:director,token:jwtFor(Date.now()/1000+3600)}),verify:async()=>director},jose,limitLogin:async()=>true,directorEnabled:true});
 const post=(method,args=[],bearer)=>api(new Request(origin+'/api/legacy',{method:'POST',headers:{origin,'Content-Type':'application/json',...(bearer?{Authorization:'Bearer '+bearer}:{})},body:JSON.stringify({method,args})}));
 const login=await (await post('agUnifiedLogin',['diretoria@example.invalid','fixture-password'])).json();
 assert.equal(login.portalMode,'group');assert.equal(login.user.role,'grupo');assert.match(login.token,/^[0-9a-f]{64}$/);
 assert.equal((await post('agBootstrap',[],login.token)).status,200);
 assert.equal((await post('agUnitPortalData',[u],login.token)).status,200);
 assert.equal((await post('agGroupRollup',[g],login.token)).status,200);
 assert.equal((await post('agUnitPortalData',[g],login.token)).status,404);
 for(const m of ['clientPortalData','clientPortalReportPdf','clientPortalAdminUsers','agSaveGroup','agDirectorList','agDirectorSave','clientPortalSubmitEvidence'])assert.equal((await post(m,[],login.token)).status,403,m);
 assert.equal((await post('agGetFile',[],login.token)).status,400);
 assert.equal(calls.some(x=>x.sql.includes('original_panel_session_v1')),false);
 enabled=false;assert.equal((await post('agBootstrap',[],login.token)).status,401);
 enabled=true;assert.equal((await post('agLogout',[],login.token)).status,200);
 assert.equal((await post('agBootstrap',[],login.token)).status,401);
});
test('director R2 scoped list and file: exact unit, verified bytes, no storage key, recheck after read',async()=>{
 const {createDirectorRuntime}=await import('./original-director-runtime.mjs');
 const d='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',u='cccccccc-cccc-4ccc-8ccc-cccccccccccc',asset='dddddddd-dddd-4ddd-8ddd-dddddddddddd',i='eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee';
 const raw=Buffer.from('%PDF-1.4 director test'),sha=createHash('sha256').update(raw).digest('hex'),key='companies/'+company+'/inspections/fixture/pdf/'+asset+'/'+sha;
 const sessionHash='a'.repeat(64);
 let revoke=false,withdraw=false,reads=0;
 const tx=async(s,fn)=>fn(async(sql,args)=>{assert.equal(s,d);const [mode,json]=args,p=JSON.parse(json);
  assert.equal(p.sessionHash,sessionHash);
  if(p.id!==u||revoke)throw Object.assign(Error('not found'),{code:'P0002'});
  const r=mode==='unit'?{ok:true,linked:true,companies:[{id:company,agUnitId:u}]}:{ok:true,companyId:company,limited:false,items:withdraw||mode==='media_file'&&(p.inspectionId!==i||p.fileId!==asset)?[]:[{inspectionId:i,fileId:asset,kind:'pdf',mime:'application/pdf',size:raw.length,sha256:sha,objectKey:key}]};
  return {rows:[{result:r}]};
 });
 const binding={async get(k){assert.equal(k,key);reads++;return {key,size:raw.length,httpMetadata:{contentType:'application/pdf'},arrayBuffer:async()=>Uint8Array.from(raw).buffer};}};
 const rt=createDirectorRuntime(tx,binding);
 const l=await rt.read(d,'agUnitPublishedPdfList',[u],sessionHash);assert.equal(l.items[0].fileId,asset);assert.ok(!JSON.stringify(l).includes('objectKey'));
 assert.equal((await rt.read(d,'agUnitPublishedPdfFile',[u,i,asset],sessionHash)).base64,raw.toString('base64'));
 await assert.rejects(rt.read(d,'agUnitPublishedPdfFile',[i,i,asset],sessionHash),/not found/);
 assert.equal(reads,1);
 const race=createDirectorRuntime(tx,{async get(k){const b=await binding.get(k);withdraw=true;return b;}});
 await assert.rejects(race.read(d,'agUnitPublishedPdfFile',[u,i,asset],sessionHash),e=>e.status===404);
 withdraw=false;const relink=createDirectorRuntime(tx,{async get(k){const b=await binding.get(k);revoke=true;return b;}});
 await assert.rejects(relink.read(d,'agUnitPublishedPdfFile',[u,i,asset],sessionHash),/not found/);
});

test('director manual file requires its own session, exact manifest, and rechecks after private read',async()=>{
 const {createDirectorRuntime}=await import('./original-director-runtime.mjs');
 const d='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',u='cccccccc-cccc-4ccc-8ccc-cccccccccccc',id='dddddddd-dddd-4ddd-8ddd-dddddddddddd',g='eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee',m='ffffffff-ffff-4fff-8fff-ffffffffffff',h='b'.repeat(64);
 const raw=Buffer.from('%PDF-1.4 synthetic file\n%%EOF'),sha=createHash('sha256').update(raw).digest('hex'),key='groups/'+g+'/units/'+u+'/manual/'+id+'/report/'+sha+'.pdf';
 let valid=true,reads=0,wrong=false;
 const tx=async(sub,fn)=>fn(async(sql,args)=>{
  assert.equal(sub,d);assert.equal(args[0],'manual_file');const p=JSON.parse(args[1]);
  if(!valid||p.sessionHash!==h)throw Object.assign(Error('revoked'),{code:'42501'});
  if(p.id!==u||p.kind!=='report'||p.recordId!==id)throw Object.assign(Error('hidden'),{code:'P0002'});
  return {rows:[{result:{ok:true,id,unitId:u,groupId:g,mediaId:m,kind:'report',filename:'qa.pdf',mime:'application/pdf',size:raw.length,sha256:sha,objectKey:wrong?'wrong':key}}]};
 });
 const obj=()=>({key,size:raw.length,httpMetadata:{contentType:'application/pdf'},arrayBuffer:async()=>Uint8Array.from(raw).buffer});
 const rt=createDirectorRuntime(tx,{get:async k=>{assert.equal(k,key);reads++;return obj();}});
 await assert.rejects(rt.read(d,'agGetFile',['report',u,id]),e=>e.status===403);
 await assert.rejects(rt.read(d,'agGetFile',['evidence',u,id],h),/hidden/);
 await assert.rejects(rt.read(d,'agGetFile',['report',g,id],h),/hidden/);
 assert.deepEqual(await rt.read(d,'agGetFile',['report',u,id],h),{ok:true,fileName:'qa.pdf',mimeType:'application/pdf',base64:raw.toString('base64')});
 wrong=true;await assert.rejects(rt.read(d,'agGetFile',['report',u,id],h),e=>e.status===503);assert.equal(reads,1);
 wrong=false;
 const race=createDirectorRuntime(tx,{get:async()=>{valid=false;return obj();}});
 await assert.rejects(race.read(d,'agGetFile',['report',u,id],h),/revoked/);
});
