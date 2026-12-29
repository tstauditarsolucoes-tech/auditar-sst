import {chromium} from 'playwright-core';
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {readFile,writeFile} from 'node:fs/promises';
import path from 'node:path';
import {originalTechnicianWeb} from '../fly_sst_prod/technician-web-page.mjs';
import {createIdentityRoutes} from '../fly_sst_prod/identity-runtime.mjs';
import {createPrivateMediaRoute} from '../central_neon/private-media-route.mjs';
import {privateMediaService} from '../central_neon/private-media.mjs';

const isHomologation=process.env.QA_TARGET==='homologacao';
const origin=isHomologation?'https://auditar-sst-qa.fly.dev':'https://auditar-sst-prod.fly.dev';
const host=new URL(origin).hostname;
const root=path.resolve('approved-static');
const role=process.env.QA_ROLE;
assert.ok(['admin','tecnico'].includes(role));
const email='qa-'+role+'@example.invalid',password='SYNTHETIC-ONLY-123';
const account='qa-browser-'+role;
const profile={ok:true,account,name:'QA '+role,role,globalLegacyAccess:role==='admin',legacyUserId:'qa-'+role,requiresCompanyAssignment:false,companies:[{id:'00000000-0000-4000-8000-000000000001',name:'EMPRESA SINTETICA QA',legacyId:'qa-company',role:role==='admin'?'auditar_admin':'technician',cnpj:null,city:'Teste',uf:'PI'}]};
const token=['e30',Buffer.from(JSON.stringify({sub:account,exp:Math.floor(Date.now()/1000)+3600})).toString('base64url'),'synthetic'].join('.');
const response={ok:true,protocol:'sst-sync-v1',epoch:isHomologation?'sst-homologacao-fly-20261223':'sst-producao-limpa-20261222',profile,token};
const manifest=JSON.parse(await readFile('web-package-manifest.json','utf8'));
const serve=originalTechnicianWeb(root,manifest,process.env.SOURCE_SHA);
const company=profile.companies[0].id,sector='qa-sector-01';
let version=1;
const stored=[{table:'sectors',id:sector,companyId:company,serverVersion:1,deleted:false,
 payload:{id:sector,company_id:company,name:'SETOR SINTETICO QA',description:'Fixture isolada',active:1}}];
const pushes=[];
let previewCalls=0,publishedCalls=0,previewResult=null;
const shares=[];
let mediaLists=0;const revoked=[],replaced=[];
const mediaRows=new Map();
const mediaService=privateMediaService({
 authorize:async({subject,companyId,recordId,kind,assetId})=>{
  if(subject!==account||companyId!==company||!['photo','signature','pdf'].includes(kind))return false;
  const published=stored.findLast(x=>x.table==='inspections'&&x.id===recordId);
  if(!published)return false;
  if(kind==='photo')return stored.filter(x=>x.table==='answers'&&x.payload.inspection_id===recordId).some(x=>JSON.parse(x.payload.photo_assets_v1??'[]').some(a=>a.assetId===assetId));
  if(published.payload.status!=='Finalizada')return false;
  if(kind==='pdf')return true;
  return JSON.parse(published.payload.signature_assets_v1??'[]').some(x=>x.assetId===assetId);
 },
 storage:{putIfAbsent:async(key,row)=>{if(mediaRows.has(key))return 'exists';mediaRows.set(key,row);return 'created';},get:async key=>mediaRows.get(key)??null}
});
const media=createPrivateMediaRoute({verify:async t=>t===token?account:null,syncEpoch:response.epoch,service:mediaService});
const fixture=createIdentityRoutes({
 media,
 origin,syncEpoch:response.epoch,allowSync:true,allowPublication:true,allowPublicationMedia:true,allowClientMedia:true,clientPanel:async()=>new Response(null,{status:403}),
 auth:{login:async(e,p)=>e===email&&p===password?{token,subject:account}:null,
 verify:async t=>t===token?account:null},
 limitLogin:async()=>true,
 transaction:async(subject,fn)=>{
  assert.equal(subject,account);
  return fn(async(sql,args)=>{
   if(sql.includes('device_session'))return {rows:[{result:profile}]};
   if(sql.includes('account_status'))return {rows:[{result:{registered:true,active:true,role}}]};
   if(sql.includes('device_sync_pull')){
     assert.equal(args[0],company);
     const changes=stored.filter(x=>x.serverVersion>args[1]).slice(0,args[2]);
     const next=changes.at(-1)?.serverVersion??args[1];
     return {rows:[{result:{ok:true,changes,version,nextSinceVersion:next,hasMore:next<version}}]};
   }
   if(sql.includes('device_sync_push')){
     assert.equal(args[0],company); assert.equal(args[2],'web');
     const input=JSON.parse(args[5]); const acceptedChanges=[];
     for(const x of input){
       assert.equal(x.companyId,company);
       const row={table:x.table,id:x.id,companyId:company,serverVersion:++version,deleted:x.deleted,payload:x.payload};
       stored.push(row); pushes.push({table:x.table,id:x.id,companyId:x.companyId,localVersion:x.localVersion,serverVersion:version,payload:x.payload});
       acceptedChanges.push({table:x.table,id:x.id,serverVersion:version,localVersion:x.localVersion});
     }
     return {rows:[{result:{ok:true,version,processed:input.length,accepted:input.length,acceptedChanges,conflicts:[]}}]};
   }
   if(sql.includes('original_publication_projection_v1')){
     const final=stored.findLast(x=>x.table==='inspections'&&x.id===args[1]);
     assert.equal(args[0],company);assert.equal(final?.serverVersion,args[2]);assert.equal(final?.payload.status,'Finalizada');
     previewCalls++;
     previewResult={ok:true,companyId:company,published:false,request:{recordId:final.id,serverVersion:args[2],
       inspection:{title:final.payload.checklist_type||'Vistoria QA',site:final.payload.area||'SETOR SINTETICO QA',inspectedAt:'2026-12-23T12:00:00.000Z'},findings:[]},findingStatuses:{}};
     return {rows:[{result:previewResult}]};
   }
   if(sql.includes('original_publication_media_v1')){
     const [c,i,r,k,a,action,h]=args;
     assert.equal(c,company);assert.equal(r,previewResult.request.recordId);
     assert.ok(publishedCalls===1);
     if(action==='list'){
      assert.equal(i,null);assert.equal(k,null);assert.equal(a,null);assert.equal(h,null);mediaLists++;
      return {rows:[{result:{ok:true,companyId:c,recordId:r,inspectionId:'00000000-0000-4000-8000-000000000099',items:shares.map(x=>({kind:x.kind,assetId:x.asset,size:x.size,mime:x.kind==='pdf'?'application/pdf':'image/jpeg',sharedAt:'2026-12-23T12:00:00.000Z'}))}}]};
     }
     assert.equal(i,'00000000-0000-4000-8000-000000000099');assert.ok(['photo','pdf'].includes(k));
     if(action==='unshare'){
      assert.equal(h,null);
      const idx=shares.findIndex(x=>x.kind===k&&x.asset===a);if(idx>=0){shares.splice(idx,1);revoked.push({kind:k,asset:a});}
      return {rows:[{result:{ok:true,shared:false,changed:idx>=0}}]};
     }
     const replacing=action.startsWith('replace_pdf:');
     assert.ok(action==='share'||replacing);
     const item=[...mediaRows.values()].find(x=>x.meta.assetId===a&&x.meta.kind===k&&x.meta.sha256===h);
     assert.ok(item,'Only existing verified synthetic bytes can be shared');
     if(replacing){
      const previous=action.slice('replace_pdf:'.length);
      assert.equal(k,'pdf');assert.notEqual(previous,a);
      const idx=shares.findIndex(x=>x.kind==='pdf'&&x.asset===previous);
      assert.ok(idx>=0,'Previous pre-existing fixture PDF must still be shared');
      shares.splice(idx,1);
      if(!shares.some(x=>x.asset===a))shares.push({kind:k,asset:a,size:item.meta.size});
      replaced.push({previous,asset:a});
      return {rows:[{result:{ok:true,shared:true,changed:true}}]};
     }
     const changed=!shares.some(x=>x.asset===a);
     if(changed)shares.push({kind:k,asset:a,size:item.meta.size});
     return {rows:[{result:{ok:true,shared:true,changed}}]};
   }
   if(sql.includes('publish_synced_inspection')){
     assert.ok(previewResult);assert.deepEqual(args.slice(0,3),[company,previewResult.request.recordId,previewResult.request.serverVersion]);
     assert.deepEqual(JSON.parse(args[3]),previewResult.request.inspection);assert.deepEqual(JSON.parse(args[4]),previewResult.request.findings);
     publishedCalls++;
     return {rows:[{result:{ok:true,status:'published',inspectionId:'00000000-0000-4000-8000-000000000099',findings:0}}]};
   }
   throw Error('Unexpected synthetic SQL: '+sql);
  });
 }
});
const types={'.html':'text/html; charset=utf-8','.js':'application/javascript','.wasm':'application/wasm','.json':'application/json','.png':'image/png','.jpg':'image/jpeg','.otf':'font/otf','.bin':'application/octet-stream'};
const events=[],errors=[],assets=[],stages=[],pdfRuntime=[];
const {createServer}=await import('node:https');
const server=createServer({key:await readFile('qa-key.pem'),cert:await readFile('qa-cert.pem')},async(req,res)=>{
  const url=new URL(req.url,origin);
  if(url.origin!==origin){res.writeHead(403);return res.end();}
  if(url.pathname.startsWith('/api/')){
    const routePath=url.pathname,method=req.method;
    const event={method,path:routePath};events.push(event);
    const chunks=[];let size=0;
    for await(const c of req){size+=c.length;if(size>3145728){res.writeHead(413);return res.end();}chunks.push(c);}
    const body=Buffer.concat(chunks);
    if(routePath==='/api/v1/auth/device-login'&&method==='POST'){
      try{const parsed=JSON.parse(body);event.emailMatched=parsed.email===email;event.passwordMatched=parsed.password===password;}catch{}
    }else if(method!=='GET' && !(method==='POST'&&['push','publication-preview','publish-inspection','publication-media'].some(x=>routePath==='/api/v1/companies/'+company+'/sync/'+x)) && !(method==='PUT'&&(routePath.startsWith('/api/v1/companies/'+company+'/media/signature/')||routePath.startsWith('/api/v1/companies/'+company+'/media/photo/')||routePath.startsWith('/api/v1/companies/'+company+'/media/pdf/')))){res.writeHead(403);return res.end();}
    try{
      const result=await fixture(new Request(url,{method,headers:req.headers,...(body.length?{body}:{})}));
      event.status=result.status;
      res.writeHead(result.status,Object.fromEntries(result.headers));return res.end(Buffer.from(await result.arrayBuffer()));
    }catch{res.writeHead(500);return res.end();}
  }
  if(/sqlite|sqflite/.test(url.pathname))assets.push({file:url.pathname});
  if(serve(req,res,url.pathname))return;
  res.writeHead(404);res.end();
});
const port=Number(process.env.QA_HTTPS_PORT||443);
assert.ok(Number.isInteger(port)&&port>=443&&port<=65535);
await new Promise((resolve,reject)=>{server.once('error',reject);server.listen(port,'127.0.0.1',resolve);});
const browser=await chromium.launch({executablePath:process.env.QA_CHROMIUM_PATH||'/usr/bin/google-chrome',headless:true,args:['--no-sandbox','--ignore-certificate-errors','--host-resolver-rules=MAP '+host+' 127.0.0.1:'+port+', MAP * ~NOTFOUND','--disable-background-networking','--no-proxy-server']});
const ctx=await browser.newContext({ignoreHTTPSErrors:true,serviceWorkers:'block',viewport:{width:1440,height:900}});
let page;
let report={};
try{
  await ctx.route('**/*',async route=>{
    const req=route.request(),url=new URL(req.url());
    if(url.origin===origin)return route.continue();
    if(req.method()==='GET'&&url.hostname==='www.gstatic.com'){
      const suffix=url.pathname.match(/\/(?:flutter-canvaskit\/[a-f0-9]{40}|canvaskit)\/((?:chromium\/)?canvaskit\.(?:js|wasm))$/)?.[1];
      if(suffix){try{return await route.fulfill({status:200,contentType:types[path.extname(suffix)],body:await readFile(path.resolve(root,'canvaskit',suffix)),headers:{'access-control-allow-origin':origin}});}catch{}}
    }
    return route.abort();
  });
  page=await ctx.newPage();
  page.on('pageerror',e=>errors.push(e.message.slice(0,500)));
  const localFonts=[];
  page.on('response',r=>{
    const u=new URL(r.url());
    if(u.origin===origin&&u.pathname.startsWith('/assets/pdfjs-6.2.108/'))pdfRuntime.push({path:u.pathname,status:r.status()});
    if(u.origin===origin&&/\/assets\/web_fonts\/Roboto-(Regular|Bold)\.ttf$/.test(u.pathname))localFonts.push({name:path.basename(u.pathname),status:r.status()});
  });
  const failedRequests=[];
  page.on('requestfailed',req=>{
    const url=new URL(req.url());
    if(url.origin===origin)failedRequests.push({path:url.pathname,error:req.failure()?.errorText});
  });
  ctx.on('weberror',e=>errors.push(e.error().message.slice(0,500)));
  page.on('console',m=>{
    const stage=m.text().match(/^ORIGINAL_WEB_(?:LOGIN|DB)_STAGE_[A-Z_]+$/)?.[0];
    if(stage){stages.push(stage);console.log('WEB_LOGIN_TRACE',role,stage);}
    if(/sqlite|sqflite|DatabaseException/i.test(m.text()))console.log('SQLITE_BROWSER_MESSAGE',m.type(),m.text().slice(0,300));
  });
  const collect=()=>page.evaluate(()=>{
    const all=[];
    function scan(root){for(const e of root.querySelectorAll('*')){all.push(e);if(e.shadowRoot)scan(e.shadowRoot);}}
    scan(document);
    return all.filter(e=>e.tagName.toLowerCase()==='flt-semantics'||e.hasAttribute('aria-label')).map(e=>[e.getAttribute('aria-label'),e.textContent].filter(Boolean).join(' ').trim()).filter(Boolean).slice(0,150);
  });
  await page.goto(origin+'/',{waitUntil:'domcontentloaded'});
  for(let i=0;i<30;i++){
    const p=page.locator('flt-semantics-placeholder,[aria-label="Enable accessibility"]').first();
    if(await p.count())try{await p.evaluate(e=>e.click());}catch{}
    const sem=await collect();
    if(/senha/i.test(sem.join(' ')))break;
    await page.waitForTimeout(1000);
  }
  const user=page.getByRole('textbox',{name:/usu.rio|e-mail/i}).first();
  const pass=page.locator('[aria-label="Senha"],input[type="password"]').first();
  const submit=page.getByRole('button',{name:'Entrar',exact:true}).first();
  // Flutter creates its editable HTML element on focus. Verify the
  // focused value locally without recording any typed text.
  async function enter(locator,value){
    for(let attempt=0;attempt<3;attempt++){
      await locator.click({timeout:10000});
      await page.waitForTimeout(500);
      await page.keyboard.press('Control+A');
      await page.keyboard.type(value,{delay:50});
      const matched=await page.evaluate(expected=>{
        let el=document.activeElement;
        while(el?.shadowRoot?.activeElement)el=el.shadowRoot.activeElement;
        return el?.value===expected;
      },value);
      if(matched)return true;
    }
    return false;
  }
  const userMatched=await enter(user,email),passMatched=await enter(pass,password);
  console.log('SYNTHETIC_INPUT_MATCH',JSON.stringify({role,userMatched,passMatched}));
  assert.ok(userMatched&&passMatched,'Original text entry did not match synthetic credentials');
  await submit.click({timeout:10000});

  let reportWelcomeDismissed=false;
  for(let i=0;i<120;i++){
    const sem=await collect();
    const joined=sem.join(' ');
    report={semantics:sem,elapsedSeconds:i,failedRequests};
    if(i%15===0){
      const dbState=await page.evaluate(async()=>{
        try{return (await indexedDB.databases()).map(d=>({syntheticNamespace:typeof d.name==='string'&&/sqflite|sst-neon-qa/.test(d.name),version:d.version}));}catch{return [];}
      });
      console.log('ROLE_BOOT_STAGE',JSON.stringify({role,elapsedSeconds:i,requests:events.length,sqliteAssets:assets.length,lastStage:stages.at(-1)||null,entering:/Entrando/i.test(joined),loginVisible:/Entrar no Auditar SST/i.test(joined),dbState}));
    }
    // The original first-run welcome is modal and must be dismissed
    // by an actual UI action before asserting the original home.
    if(/Bem-vindo ao Auditar SST/i.test(joined)&&/Pular tutorial/i.test(joined)){
      if(!reportWelcomeDismissed){
        const skip=page.getByRole('button',{name:'Pular tutorial',exact:true}).first();
        await skip.click({timeout:10000});
        reportWelcomeDismissed=true;
        console.log('ORIGINAL_WELCOME_DISMISSED',role);
      }
      await page.waitForTimeout(1000);
      continue;
    }
    if(events.some(e=>e.path==='/api/v1/auth/device-login'&&e.status===200)&&!/Entrar no Auditar SST/i.test(joined)&&!/Bem-vindo ao Auditar SST/i.test(joined)&&/Vistorias/i.test(joined)&&(!isHomologation||/Central de Relat.rios SST/i.test(joined)))break;
    await page.waitForTimeout(1000);
  }
  const words=(report.semantics||[]).join(' ');
  assert.ok(events.some(e=>e.path==='/api/v1/auth/device-login'&&e.emailMatched&&e.passwordMatched&&e.status===200),'Original login did not complete via synthetic original router');
  assert.doesNotMatch(words,/Entrar no Auditar SST/i,'Original login screen remained visible');
  assert.doesNotMatch(words,/Bem-vindo ao Auditar SST/i,'Welcome modal remained visible');
  assert.match(words,/Vistorias/i,'Original inspection module not visible');
  if(isHomologation)assert.match(words,/Central de Relat.rios SST/i,'Original report centre shortcut missing');
  // Do not pass a visually blank interface just because the accessibility
  // tree is populated. The Web candidate ships its original typography.
  if(isHomologation){
    for(let attempt=0;attempt<10&&!['Roboto-Regular.ttf','Roboto-Bold.ttf'].every(filename=>localFonts.some(f=>f.name===filename&&f.status===200));attempt++)await page.waitForTimeout(500);
    for(const filename of ['Roboto-Regular.ttf','Roboto-Bold.ttf']){
      assert.ok(localFonts.some(f=>f.name===filename&&f.status===200),'Bundled Web font not loaded: '+filename);
    }
    report.localFonts=localFonts;
  }
  await page.screenshot({path:'role-evidence/home.png'});
  report.navigation=[];
  // Flutter virtualises its scrollable sidebar: a module below the fold
  // is not absent. Scroll that pane and click an actually rendered target.
  // A Material ListTile merges its title and subtitle into a single
  // semantic node ("Title Subtitle"). With prefix, accept that node only
  // when it begins with the exact title; an exact node always wins.
  async function renderedPoint(label,xMin=0,xMax=1440,prefix=false){
    return page.evaluate(({label,xMin,xMax,prefix})=>{
      const hits=[];
      const norm=s=>String(s||'').replace(/\s+/g,' ').trim();
      function scan(root){
        for(const e of root.querySelectorAll('*')){
          if(e.shadowRoot)scan(e.shadowRoot);
          if(e.tagName.toLowerCase()!=='flt-semantics')continue;
          const a=norm(e.getAttribute('aria-label')),t=norm(e.textContent);
          const exact=a===label||t===label;
          if(!exact&&!(prefix&&(a.startsWith(label+' ')||t.startsWith(label+' '))))continue;
          const b=e.getBoundingClientRect(),x=b.left+b.width/2,y=b.top+b.height/2;
          if(b.width<5||b.height<5||x<xMin||x>xMax||x<0||x>=innerWidth||y<56||y>=innerHeight-8)continue;
          hits.push({x,y,area:b.width*b.height,exact});
        }
      }
      scan(document);hits.sort((a,b)=>(b.exact-a.exact)||a.area-b.area);return hits[0]??null;
    },{label,xMin,xMax,prefix});
  }
  async function scrollToControl(label,{sidebar=false,max=16,prefix=false}={}){
    const x=sidebar?140:720,y=700;
    for(let i=0;i<=max;i++){
      const point=await renderedPoint(label,sidebar?0:276,sidebar?275:1440,prefix);
      if(point)return point;
      await page.mouse.move(x,y);await page.mouse.wheel(0,300);await page.waitForTimeout(300);
    }
    // Show which semantic nodes mention the label before failing.
    const nearby=await page.evaluate(label=>{
      const out=[];
      function scan(root){for(const e of root.querySelectorAll('*')){if(e.shadowRoot)scan(e.shadowRoot);
        if(e.tagName.toLowerCase()!=='flt-semantics')continue;
        const v=String(e.getAttribute('aria-label')||e.textContent||'').replace(/\s+/g,' ').trim();
        if(!v.includes(label))continue;const b=e.getBoundingClientRect();
        out.push({label:v.slice(0,160),x:Math.round(b.left),y:Math.round(b.top),w:Math.round(b.width),h:Math.round(b.height)});}}
      scan(document);return out.slice(0,6);
    },label);
    console.log('CONTROL_NOT_FOUND_DIAGNOSTIC',JSON.stringify({label,prefix,nearby}));
    throw Error('Original rendered control not found after scrolling: '+label);
  }
  async function clickBack(){
    await page.getByRole('button',{name:/Voltar|Back/i}).first().click({timeout:10000});
  }
  // The published original binary is exercised on an isolated HTTPS origin
  // mapped to the local synthetic server. No production traffic or data.
  async function waitUntil(predicate,seconds,label){
    for(let i=0;i<seconds;i++){if(await predicate())return;await page.waitForTimeout(1000);}
    throw Error(label);
  }
  async function pressLabel(label){
    const variants=[page.getByRole('button',{name:label,exact:true}),page.getByText(label,{exact:true}),page.getByLabel(label,{exact:true})];
    for(const x of variants){if(await x.count()){await x.first().click({timeout:10000});return;}}
    // Flutter's decorator combines a label and hint in one semantic
    // widget. Use its rendered bounding box if no exact locator exists.
    const point=await page.evaluate(label=>{
      const hits=[];
      function scan(root){
        for(const e of root.querySelectorAll('*')){
          if(e.shadowRoot)scan(e.shadowRoot);
          if(e.tagName.toLowerCase()!=='flt-semantics')continue;
          const labelText=[e.getAttribute('aria-label'),e.textContent].filter(Boolean).join(' ').replace(/\s+/g,' ').trim();
          if(!labelText.includes(label))continue;
          const b=e.getBoundingClientRect();
          if(b.width<10||b.height<10||b.bottom<0||b.top>innerHeight||b.right<0||b.left>innerWidth)continue;
          hits.push({x:Math.max(0,Math.min(innerWidth-1,b.left+b.width/2)),y:Math.max(0,Math.min(innerHeight-1,b.top+b.height/2)),size:b.width*b.height,len:labelText.length});
        }
      }
      scan(document);
      hits.sort((a,b)=>a.len-b.len||a.size-b.size);
      return hits[0]??null;
    },label);
    if(point){await page.mouse.click(point.x,point.y);return;}
    throw Error('Original UI control not located: '+label);
  }
  async function capture(step){
    report.inspectionStages??=[];
    report.inspectionStages.push({step,semantics:await collect()});
    await page.screenshot({path:'role-evidence/'+step+'.png'});
    console.log('INSPECTION_STAGE',step);
  }
  const sidebarChecklist=await scrollToControl('Biblioteca de checklists',{sidebar:true});
  await page.mouse.click(sidebarChecklist.x,sidebarChecklist.y);
  await waitUntil(async()=>/Biblioteca de checklists/i.test((await collect()).join(' '))&&await page.getByRole('button',{name:/Voltar|Back/i}).count()>0,20,'Original checklist library did not actually open');
  await capture('original-checklist-library');
  report.navigation.push({label:'Biblioteca de checklists',opened:true});
  await clickBack();
  await waitUntil(async()=>/Gestão Multempresa|Nova vistoria/i.test((await collect()).join(' ')),20,'Original home did not return from checklist library');
  await page.mouse.move(140,700);await page.mouse.wheel(0,-7000);
  await page.waitForTimeout(500);
  if(isHomologation){
    // Prove the independent shortcut, scoped company picker and the original
    // step-by-step accident guide, rather than merely checking compiled text.
    await pressLabel('Central de Relatórios SST');
    await waitUntil(async()=>/Escolha a empresa/i.test((await collect()).join(' '))&&/EMPRESA SINTETICA QA/i.test((await collect()).join(' ')),25,'Report centre company picker did not load the permitted company');
    await pressLabel('EMPRESA SINTETICA QA');
    await waitUntil(async()=>/Escolha o modelo/i.test((await collect()).join(' ')),25,'Original report centre did not open');
    const models=['Máquinas e equipamentos','Obras e canteiros','Inspeção visual elétrica','Trabalho em altura','Investigação guiada de acidente/incidente','APR, PT, AR e PET guiados','Relatório gerencial mensal'];
    let seen=(await collect()).join(' ');
    for(let i=0;i<10&&!models.every(m=>seen.includes(m));i++){
      await page.mouse.move(720,700);await page.mouse.wheel(0,300);await page.waitForTimeout(300);seen+=' '+(await collect()).join(' ');
    }
    for(const model of models)assert.ok(seen.includes(model),'Original model missing from report centre: '+model);
    await capture('field-report-models');
    await page.mouse.move(720,700);await page.mouse.wheel(0,-7000);await page.waitForTimeout(500);
    const incident=await scrollToControl(models[4],{prefix:true});
    await page.mouse.click(incident.x,incident.y);
    await waitUntil(async()=>/Investigação guiada de acidente\/incidente/i.test((await collect()).join(' '))&&/Roteiro de campo orientativo/i.test((await collect()).join(' ')),25,'Original accident form did not load');
    const nextStage='Próxima etapa';
    const stageTitles=['Atendimento e segurança','Dados e sequência do evento','Evidências e entrevistas','Ambiente e organização','Fatores e cinco porquês','Prevenir e acompanhar'];
    for(let i=0;i<stageTitles.length;i++){
      // Every step must expose the real content and progress, and the
      // actual next control must advance the original guide.
      if(i===0)await scrollToControl(nextStage);
      let text=(await collect()).join(' ');
      const stageShown=()=>text.includes('Etapa '+(i+1)+' de 6')&&text.includes(stageTitles[i]);
      // Progress and the next button may not fit together on a short
      // viewport. Scroll toward the heading rather than relaxing the check.
      for(let attempt=0;attempt<4&&!stageShown();attempt++){
        await page.mouse.move(720,700);await page.mouse.wheel(0,-210);
        await page.waitForTimeout(300);text=(await collect()).join(' ');
      }
      assert.ok(stageShown(),'Original accident guide stage '+(i+1)+' missing');
      if(i===0||i===5)await capture('accident-guide-step-'+(i+1));
      if(i<stageTitles.length-1){
        const p=await scrollToControl(nextStage);
        await page.mouse.click(p.x,p.y);await page.waitForTimeout(500);
      }
    }
    // Back to the centre, then open the original guided APR, PT, AR and PET
    // documents. Nothing is saved; no external provider is contacted.
    await clickBack();
    await waitUntil(async()=>/Escolha o modelo/i.test((await collect()).join(' ')),20,'Report centre did not return from the accident guide');
    await page.mouse.move(720,700);await page.mouse.wheel(0,-7000);await page.waitForTimeout(500);
    const operational=await scrollToControl(models[5],{prefix:true});
    await page.mouse.click(operational.x,operational.y);
    await waitUntil(async()=>/Escolha o tipo de documento/i.test((await collect()).join(' ')),25,'Original APR, PT, AR and PET screen did not open');
    const documents=['APR - Análise Preliminar de Riscos','PT - Permissão de Trabalho','AR - Análise de Risco','PET - Permissão de Entrada e Trabalho'];
    let docs=(await collect()).join(' ');
    for(let i=0;i<8&&!documents.every(d=>docs.includes(d));i++){
      await page.mouse.move(720,700);await page.mouse.wheel(0,300);await page.waitForTimeout(300);docs+=' '+(await collect()).join(' ');
    }
    for(const d of documents)assert.ok(docs.includes(d),'Original operational document missing: '+d);
    await capture('operational-documents');
    await clickBack();
    await waitUntil(async()=>/Escolha o modelo/i.test((await collect()).join(' ')),20,'Report centre did not return from operational documents');
    report.navigation.push({label:'Central de Relatórios SST',models,accidentGuideStages:6,operationalDocuments:documents});
    // Report centre, company picker: return to the original home.
    for(let i=0;i<2;i++){await clickBack();await page.waitForTimeout(900);}
    await waitUntil(async()=>/Gestão Multempresa|Nova vistoria/i.test((await collect()).join(' ')),20,'Original home did not return from report centre');
  }
  await waitUntil(()=>events.some(e=>e.path.endsWith('/sync/pull')&&e.status===200),110,'Original foreground Web pull did not reach the synthetic central');
  await capture('central-pull');
  // Web (20261229): field tools live in the collapsed "Ferramentas de campo" card at the end of the home.
  // Builds without that patch keep the original sidebar button.
  if(await renderedPoint('Nova vistoria',0,275)){
    await pressLabel('Nova vistoria');
  }else{
    const fieldTools=await scrollToControl('Ferramentas de campo',{prefix:true});
    await page.mouse.click(fieldTools.x,fieldTools.y);
    await page.waitForTimeout(700);
    const newInspection=await scrollToControl('Iniciar nova vistoria');
    await page.mouse.click(newInspection.x,newInspection.y);
  }
  await waitUntil(async()=>/Pesquisar empresa/.test((await collect()).join(' ')),20,'Original inspection form did not load');
  await capture('new-inspection');
  // Fill using native Flutter semantic text field, as in the validated login.
  const technician=page.getByRole('textbox',{name:/T.cnico respons.vel/i}).first();
  // The existing default technician is populated from the verified profile.
  await page.mouse.click(720,158); // Verified actual company search field in the original 1440x900 form.
  await waitUntil(async()=>/EMPRESA SINTETICA QA/.test((await collect()).join(' ')),15,'Fixture company missing');
  await pressLabel('EMPRESA SINTETICA QA');
  await waitUntil(async()=>/Pesquisar setor/.test((await collect()).join(' ')),20,'Central sector not available in original inspection form');
  await pressLabel('Pesquisar setor');
  await waitUntil(async()=>/SETOR SINTETICO QA/.test((await collect()).join(' ')),15,'Pulled fixture sector missing in selection');
  await pressLabel('SETOR SINTETICO QA');
  await capture('company-sector-selected');
  const search=page.getByRole('textbox',{name:/Pesquisar checklist/i}).first();
  assert.ok(await enter(search,'Abastecimento'));
  await waitUntil(async()=>/Abastecimento e Transfer.ncia de Combust.veis/i.test((await collect()).join(' ')),15,'Library template missing');
  await pressLabel('Abastecimento e Transferência de Combustíveis');
  await capture('checklist-selected');
  await pressLabel('Iniciar checklist');
  await waitUntil(async()=>/Marcar todos como conforme|Continuar para assinaturas/i.test((await collect()).join(' ')),30,'Checklist did not open after actual inspection save');
  await capture('checklist-open');
  await waitUntil(()=>pushes.some(x=>x.table==='inspections'&&x.payload.sector_id===sector),110,'Original Web inspection did not sync to central');
  const inspection=pushes.find(x=>x.table==='inspections');
  assert.equal(inspection.payload.company_id,company);
  assert.equal(inspection.payload.sector_id,sector);
  await capture('inspection-synced');
  // Exercise the real original Gallery control with a generated QA photograph.
  await pressLabel('PARCIAL'); // original first item, via actual semantic control
  await page.waitForTimeout(600);
  for(let i=0;i<8&&!/Galeria/.test((await collect()).join(' '));i++){
    await page.mouse.move(700,700);await page.mouse.wheel(0,300);await page.waitForTimeout(400);
  }
  await capture('photo-picker');
  assert.match((await collect()).join(' '),/Galeria/,'Original Gallery control not visible');
  const [chooser]=await Promise.all([page.waitForEvent('filechooser',{timeout:15000}),pressLabel('Galeria')]);
  await chooser.setFiles({name:'synthetic-evidence.png',mimeType:'image/png',buffer:Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAKAAAAB4CAIAAAD6wG44AAACxklEQVR4nO3awW3bQBBAUTlwL76lgXSTHnLMKcf04G7SgG8GXIBvbsEHAgtB5BKKpeXM/P3/aMkGyeflLCg9vL1/nIzbt+gDsLEJDE9geALDExiewPAEhicwPIHhCQxPYHgCwxMYnsDwBIYnMDyB4QkMT2B4j7f88o9fv+91HHbRv79/7vJ3XMHwBIYnMDyB4QkMT2B4AsMTGJ7A8ASGJzA8geFBgF+en6IPIWm1gc9dNd6sMPAi+vL81Gg1XlcVuGd57m2nusD7adwqCXyNn8ZL9YCvl9P4dON3so5v0+z7z9feq8tP2hsmrN4Kvugcrwc581KuBLx2WotqfFEZ4OuFND6vBvD+6N18afPVCY0LAP+v7v57ZnsSUgB43fW7Ym/X2YGv2VjtN7lxauB7GcxsnBf4y6N3s51tF5s5L/C62x9ITbiUkwLfPnp7zWacEXj0tZ7KOB3wfUdvr3mehOQCPkZ3/y/Dtl25gNeN/qQPf7tOBDxuY7Uf2zgLcOzVBBunAD549G5GfRKSAnhd1JdseEs5Hjhq9PaCGQcD57xqJONI4AyjtxfmSUgYcGbdFmDbFT+DW9l0l6rfrmOAs22s9ittHABc4rpcVNf4aOASo3ezok9C4mdwCd1WuaV8KHCt0durlvFxwDnP/2sVMj4IuO7o7VXlScgRwDzdVv5tV8wmi6G7lPx2PRyYsbHaL7PxWOAMZ3hMaY0HAoNH72Y5n4QcOoPBuq1sS3kU8Ayjt1cq4yHA4YMnvE3jkH/xIcDraTTP8m31RvLBDZzB7QwznGdU7dyjLsLwTdbMukuxVyD+48IZCjQWGJ7A8ASGJzA8geEJDE9geALDExiewPAEhicwvIe394/oY7CBuYLhCQxPYHgCwxMYnsDwBIYnMDyB4QkMT2B4AsMTGJ7A8ASGJzA8geEJDE9geALDExiewPAEhvcJ1mMh/8t/wv0AAAAASUVORK5CYII=','base64')});
  await waitUntil(async()=>/1 foto\(s\).*máximo 10/.test((await collect()).join(' ')),30,'Original photo selection not reflected in evidence list');
  await capture('photo-selected');
  await page.mouse.move(700,300);await page.mouse.wheel(0,-2200);await page.waitForTimeout(700);
  // The original bulk answer selection retains already attached evidence. Synthetic only.

  await pressLabel('Marcar todos como conforme');
  await waitUntil(async()=>/Sim, marcar todos/.test((await collect()).join(' ')),15,'Bulk answer confirmation missing');
  await pressLabel('Sim, marcar todos');
  await waitUntil(async()=>/7 de 7 itens respondidos/.test((await collect()).join(' ')),20,'Original checklist did not mark all seven synthetic answers');
  await capture('answers-selected');
  // Explicit native draft save, independent of final signature workflow.
  await pressLabel('Salvar agora');
  await waitUntil(()=>new Set(pushes.filter(x=>x.table==='answers'&&x.payload.inspection_id===inspection.id).map(x=>x.id)).size===7,110,'Seven answered checklist items did not sync to central');
  await capture('answers-synced');
  const photoAnswer=pushes.findLast(x=>x.table==='answers'&&JSON.parse(x.payload.photo_assets_v1??'[]').length===1);
  assert.ok(photoAnswer,'Original answer did not carry private photo manifest');
  const photo=JSON.parse(photoAnswer.payload.photo_assets_v1)[0];
  assert.equal(photo.mime,'image/jpeg');
  assert.ok(photo.size>100);
  await waitUntil(()=>[...mediaRows.values()].some(x=>x.meta.assetId===photo.assetId&&x.meta.sha256===photo.sha256),110,'Private photograph did not sync');
  assert.ok(events.some(x=>x.method==='PUT'&&x.path.includes('/media/photo/')&&[200,201].includes(x.status)));
  console.log('SYNTHETIC_PRIVATE_PHOTO_OK',JSON.stringify({assetId:photo.assetId,bytes:photo.size}));

  report.pushes=pushes.map(({table,id,companyId,localVersion,serverVersion})=>({table,id,companyId,localVersion,serverVersion}));
  console.log('SYNTHETIC_ORIGINAL_INSPECTION_SYNC_OK',JSON.stringify({inspection:inspection.id,answers:pushes.filter(x=>x.table==='answers').length}));

  // Continue the original workflow, use its existing unsigned report mode
  // and verify the exact final status/narrative through the central router.
  await pressLabel('Continuar para assinaturas');
  await waitUntil(async()=>/Revisar antes de finalizar/.test((await collect()).join(' ')),20,'Original final review did not open');
  await pressLabel('Continuar');
  await waitUntil(async()=>/Finalizar vistoria/.test((await collect()).join(' '))&&/Finalizar e gerar relat.rio/.test((await collect()).join(' ')),30,'Original signature screen did not open');
  if(process.env.QA_AUTO_PUBLICATION==='true'){
    assert.ok(isHomologation,'Automatic publication smoke is QA only');
    await waitUntil(async()=>/Publicar automaticamente no Painel do Cliente/.test((await collect()).join(' ')),20,'Automatic publication option not visible');
    assert.equal(publishedCalls,0,'Draft must not publish');
  }
  await capture('signature-screen');
  // Open the actual full-screen signature surface. Draw a synthetic zigzag,
  // never a real signature or name.
  let found=false;
  for(let i=0;i<12;i++){
    const sem=(await collect()).join(' ');
    if(/ASSINAR EM TELA CHEIA/.test(sem)){found=true;break;}
    await page.mouse.move(700,700);await page.mouse.wheel(0,420);await page.waitForTimeout(450);
  }
  assert.ok(found,'Original full-screen signature control not found');
  await pressLabel('ASSINAR EM TELA CHEIA • ÁREA MAIOR');
  await waitUntil(async()=>/ASSINANDO AGORA/.test((await collect()).join(' ')),20,'Original full-screen signing surface not opened');
  await capture('signature-canvas');
  await page.mouse.move(400,350);
  await page.mouse.down();
  for(const [x,y] of [[450,285],[510,390],[575,310],[630,370],[710,310]])await page.mouse.move(x,y,{steps:9});
  await page.mouse.up();
  await waitUntil(async()=>/Confira a assinatura/.test((await collect()).join(' ')),15,'Synthetic drawn signature not registered in original UI');
  await pressLabel('Concluir');
  await waitUntil(async()=>/Finalizar e gerar relat.rio/.test((await collect()).join(' ')),20,'Original finalization did not resume');
  await pressLabel('Finalizar e gerar relatório');
  await waitUntil(async()=>/Relat.rio da vistoria/.test((await collect()).join(' '))&&/Conformes/.test((await collect()).join(' ')),45,'Original report screen did not open after signed finalization');
  await capture('report-screen');
  await waitUntil(()=>pushes.some(x=>x.table==='inspections'&&x.id===inspection.id&&x.payload.status==='Finalizada'&&x.payload.report_signature_mode==='app'),110,'Signed finalized inspection did not sync');
  const finalRecord=pushes.findLast(x=>x.table==='inspections'&&x.id===inspection.id&&x.payload.status==='Finalizada');
  assert.equal(finalRecord.payload.company_id,company);
  assert.ok(finalRecord.payload.conclusion?.trim());
  assert.equal(finalRecord.payload.technician_signature_path,undefined);
  const signature=JSON.parse(finalRecord.payload.signature_assets_v1);
  assert.equal(signature.length,1);
  assert.equal(signature[0].role,'technician');
  await waitUntil(()=>[...mediaRows.values()].some(x=>x.meta.assetId===signature[0].assetId&&x.meta.sha256===signature[0].sha256),110,'Private signature upload did not sync');
  assert.ok(events.some(x=>x.method==='PUT'&&x.path.includes('/media/signature/')&&[200,201].includes(x.status)));
  console.log('SYNTHETIC_SIGNED_INSPECTION_OK',JSON.stringify({id:inspection.id,status:finalRecord.payload.status,privateSignatures:mediaRows.size}));
  await capture('final-inspection-synced');
  for(let i=0;i<18&&!/Publicar vistoria no Painel do Cliente/.test((await collect()).join(' '));i++){
    await page.mouse.move(700,700);await page.mouse.wheel(0,420);await page.waitForTimeout(450);
  }
  if(process.env.QA_AUTO_PUBLICATION==='true'){
    // No press of the publication button: finalization and the real
    // foreground synchronization coordinator must publish exactly once.
    await waitUntil(()=>publishedCalls===1,115,'Automatic publication did not complete after acknowledged synchronization');
    assert.equal(previewCalls,1,'One version-bound projection expected');
    assert.equal(shares.length,0,'Finalization must not expose private files');
    assert.equal(revoked.length,0);assert.equal(replaced.length,0);
    await pressLabel('Publicar vistoria no Painel do Cliente');
    await waitUntil(async()=>/Publica..o desta vistoria j. confirmada/.test((await collect()).join(' ')),25,'Manual status did not recognize automatic receipt');
    assert.equal(publishedCalls,1,'Manual status must not publish again');
    await capture('publication-confirmed');
    console.log('SYNTHETIC_AUTOMATIC_PUBLICATION_OK',JSON.stringify({previews:previewCalls,publishes:publishedCalls,sharedAssets:shares.length}));
  }else{
    // Allow the existing queue acknowledgment to settle before asking for a read-only preview.
    await page.waitForTimeout(4000);
    await pressLabel('Publicar vistoria no Painel do Cliente');
    await waitUntil(()=>previewCalls===1,30,'Publication preview was not requested');
    await waitUntil(async()=>/Conferir publica..o ao Painel do Cliente/.test((await collect()).join(' ')),25,'Publication review dialog did not open');
    assert.equal(publishedCalls,0);
    await capture('publication-review');
    await pressLabel('Cancelar');
    await page.waitForTimeout(1000);
    assert.equal(publishedCalls,0,'Cancellation must not publish');
    await pressLabel('Publicar vistoria no Painel do Cliente');
    await waitUntil(()=>previewCalls===2,30,'Second publication preview was not requested');
    await waitUntil(async()=>/Revisei os dados/.test((await collect()).join(' ')),25,'Confirmation checkbox not visible');
    const publishButton=page.getByRole('button',{name:'Publicar vistoria',exact:true});
    if(await publishButton.count())assert.equal(await publishButton.first().isEnabled(),false,'Must require confirmation');
    await pressLabel('Revisei os dados e autorizo a publicação para o cliente.');
    await pressLabel('Publicar vistoria');
    await waitUntil(()=>publishedCalls===1,30,'Expected exactly one confirmed publication');
    await waitUntil(async()=>!/Conferir publica..o ao Painel do Cliente/.test((await collect()).join(' ')),25,'Review did not close');
    await capture('publication-confirmed');
    console.log('SYNTHETIC_PUBLICATION_CONFIRMED',JSON.stringify({previews:previewCalls,publishes:publishedCalls}));
  }
  await page.waitForTimeout(2000);
  for(let i=0;i<8&&!/Compartilhar fotografia com cliente/.test((await collect()).join(' '));i++){
    await page.mouse.move(700,700);await page.mouse.wheel(0,300);await page.waitForTimeout(400);
  }
  await pressLabel('Compartilhar fotografia com cliente');
  await waitUntil(async()=>/Escolher fotografia/.test((await collect()).join(' ')),25,'Photo chooser did not open');
  await pressLabel(photoAnswer.payload.question_text+' • Foto 1');
  await waitUntil(async()=>/Confirmar fotografia/.test((await collect()).join(' ')),30,'Photo preview not displayed');
  assert.equal(shares.length,0);
  await capture('photo-share-review');
  await pressLabel('Confirmar fotografia');
  await waitUntil(()=>shares.some(x=>x.kind==='photo'),35,'Explicit photo share did not reach Central');
  await waitUntil(async()=>/Fotografia compartilhada no Painel/.test((await collect()).join(' ')),25,'Photo share confirmation missing');
  await capture('photo-shared');
  // The PDF action is just above the publication action.
  await page.mouse.move(700,300);await page.mouse.wheel(0,-1000);await page.waitForTimeout(700);
  // Use current original full report action; preview is opened only after
  // the app internally validates the bytes and PDF magic signature.
  for(let i=0;i<16&&!/Gerar \/ compartilhar/.test((await collect()).join(' '));i++){
    await page.mouse.move(700,700);await page.mouse.wheel(0,420);await page.waitForTimeout(450);
  }
  await capture('report-actions');
  await pressLabel('Gerar / compartilhar');
  for(let i=0;i<55;i++){
    const joined=(await collect()).join(' ');
    if(/Confer.ncia antes da emiss.o/.test(joined)&&/Continuar ciente/.test(joined))await pressLabel('Continuar ciente');
    if(/Pr.-visualiza..o.*Relat.rio Completo/.test(joined)){await capture('pdf-preview');break;}
    if(/N.o foi poss.vel gerar o PDF/.test(joined)){await capture('pdf-error');throw Error('Original PDF generation reported an error');}
    await page.waitForTimeout(1000);
  }
  assert.ok(report.inspectionStages.some(x=>x.step==='pdf-preview'),'Full original PDF preview not confirmed');
  await waitUntil(()=>pdfRuntime.some(x=>x.path.endsWith('/pdf.min.mjs')&&x.status===200)&&pdfRuntime.some(x=>x.path.endsWith('/pdf.worker.min.mjs')&&x.status===200),30,'Same-origin PDF renderer and worker did not load');
  await page.waitForTimeout(4000);
  await capture('pdf-rendered');
  report.pdfRuntime=pdfRuntime;
  console.log('ORIGINAL_PDF_LOCAL_RUNTIME_OK',JSON.stringify(pdfRuntime));
  await pressLabel('Compartilhar PDF com cliente');
  await waitUntil(async()=>/Confirmar PDF/.test((await collect()).join(' ')),20,'PDF confirmation did not open');
  assert.equal(shares.filter(x=>x.kind==='pdf').length,0);
  await capture('pdf-share-review');
  await pressLabel('Confirmar PDF');
  await waitUntil(()=>shares.some(x=>x.kind==='pdf'),45,'Explicit PDF share did not reach Central');
  await waitUntil(async()=>/PDF compartilhado no Painel/.test((await collect()).join(' ')),25,'PDF share confirmation missing');
  await capture('pdf-shared');
  assert.deepEqual(shares.map(x=>x.kind),['photo','pdf']);
  report.shared=[...shares];
  console.log('ORIGINAL_CLIENT_MEDIA_SHARE_OK',JSON.stringify(shares));
  // Another PDF already exists in the synthetic Central (e.g. generated by
  // another workstation). Seed it with distinct, privately uploaded bytes.
  // Exercise a real Web selection + cancel + atomic replacement request while
  // the first report's exact bytes remain available in its open preview.
  const existingPdf=shares.find(x=>x.kind==='pdf');
  const existingRow=[...mediaRows.values()].find(x=>x.meta.assetId===existingPdf.asset);
  const oldAsset='12345678-0000-4000-8000-000000000011';
  const oldBytes=Buffer.concat([existingRow.bytes,Buffer.from('\n% Previous synthetic report\n')]);
  const oldHash=createHash('sha256').update(oldBytes).digest('hex');
  const oldUpload=await mediaService.upload({subject:account,scope:{companyId:company,recordId:previewResult.request.recordId,kind:'pdf',assetId:oldAsset},mime:'application/pdf',bytes:oldBytes,checksum:oldHash});
  assert.equal(oldUpload.status,201);
  shares.push({kind:'pdf',asset:oldAsset,size:oldBytes.length});
  const replacementLabel='Substituir PDF • '+oldAsset.slice(0,8);
  async function chooseReplacement(){
   await pressLabel('Compartilhar PDF com cliente');
   await waitUntil(async()=>/Como compartilhar este PDF/.test((await collect()).join(' ')),25,'Replacement chooser missing');
   await pressLabel(replacementLabel);
   await waitUntil(async()=>/Substituir o PDF compartilhado/.test((await collect()).join(' ')),25,'Replacement confirmation missing');
  }
  await chooseReplacement();
  await capture('pdf-replacement-review');
  await pressLabel('Cancelar');
  await waitUntil(async()=>!/Substituir o PDF compartilhado/.test((await collect()).join(' ')),25,'Replacement cancel did not close');
  assert.equal(shares.length,3);assert.equal(replaced.length,0);
  await chooseReplacement();
  await pressLabel('Confirmar PDF');
  await waitUntil(()=>replaced.length===1,45,'Replacement request did not reach Central');
  await waitUntil(async()=>/PDF substitu.do no Painel/.test((await collect()).join(' ')),25,'Replacement confirmation missing');
  assert.deepEqual(replaced,[{previous:oldAsset,asset:existingPdf.asset}]);
  assert.deepEqual(shares.map(x=>x.kind),['photo','pdf']);
  assert.ok([...mediaRows.values()].some(x=>x.meta.assetId===oldAsset&&x.meta.sha256===oldHash),'Original replaced bytes must remain');
  await capture('pdf-replaced');
  report.replaced=replaced;
  console.log('ORIGINAL_CLIENT_PDF_REPLACEMENT_OK',JSON.stringify(replaced));
  // Leave preview, manage the authoritative list, cancel once, then withdraw
  // each file. The original private file rows must remain untouched.
  await page.getByRole('button',{name:/Voltar|Back/i}).first().click({timeout:10000});
  await page.waitForTimeout(900);
  for(let i=0;i<16&&!/Gerenciar arquivos compartilhados/.test((await collect()).join(' '));i++){
    await page.mouse.move(700,700);await page.mouse.wheel(0,380);await page.waitForTimeout(400);
  }
  await pressLabel('Gerenciar arquivos compartilhados');
  await waitUntil(async()=>mediaLists>=1&&/Arquivos compartilhados com o cliente/.test((await collect()).join(' ')),25,'Media management list did not open');
  await capture('shared-media-list');
  const photoLabel='Retirar Fotografia • '+shares.find(x=>x.kind==='photo').asset.slice(0,8);
  const pdfLabel='Retirar PDF • '+shares.find(x=>x.kind==='pdf').asset.slice(0,8);
  await pressLabel(pdfLabel);
  await waitUntil(async()=>/Confirmar retirada/.test((await collect()).join(' ')),25,'Withdrawal review missing');
  await capture('withdrawal-review');
  await pressLabel('Cancelar');
  await waitUntil(async()=>mediaLists>=2&&/Arquivos compartilhados com o cliente/.test((await collect()).join(' ')),25,'Cancelled withdrawal did not return to list');
  assert.equal(revoked.length,0);assert.equal(shares.length,2);
  await pressLabel(pdfLabel);await waitUntil(async()=>/Confirmar retirada/.test((await collect()).join(' ')),25,'PDF withdrawal review missing');
  await pressLabel('Confirmar retirada');
  await waitUntil(async()=>revoked.length===1&&mediaLists>=3&&/Arquivos compartilhados com o cliente/.test((await collect()).join(' ')),30,'PDF withdrawal did not refresh list');
  assert.equal(revoked[0].kind,'pdf');assert.equal(shares.length,1);assert.doesNotMatch((await collect()).join(' '),/Retirar PDF/);
  await pressLabel(photoLabel);await waitUntil(async()=>/Confirmar retirada/.test((await collect()).join(' ')),25,'Photo withdrawal review missing');
  await pressLabel('Confirmar retirada');
  await waitUntil(async()=>revoked.length===2&&/Nenhum arquivo est. compartilhado/.test((await collect()).join(' ')),30,'Photo withdrawal did not refresh empty list');
  assert.equal(shares.length,0);assert.deepEqual(revoked.map(x=>x.kind),['pdf','photo']);
  assert.ok(revoked.every(x=>[...mediaRows.values()].some(y=>y.meta.assetId===x.asset)),'Original private files must remain');
  await capture('all-media-withdrawn');
  await pressLabel('Fechar');
  report.revoked=revoked;
  console.log('ORIGINAL_CLIENT_MEDIA_WITHDRAWAL_OK',JSON.stringify({revoked,mediaLists,originalsPreserved:true}));
  assert.equal(errors.length,0);
  console.log('SYNTHETIC_ONLINE_INSPECTION_OK',role);
}finally{
  if(page){
    await page.screenshot({path:'role-evidence/final-screen.png'}).catch(()=>{});
    // Do not record typed input values, JWTs, or response bodies.
    await writeFile('role-evidence/report.json',JSON.stringify({role,events,assets,stages,errors,pushSummary:pushes.map(x=>({table:x.table,id:x.id,serverVersion:x.serverVersion})),...report},null,2));
  }
  console.log('SYNTHETIC_ROLE_DIAGNOSTIC',JSON.stringify({role,events,assets,stages,errors}));
  await browser.close();
  await new Promise(resolve=>server.close(resolve));
}

