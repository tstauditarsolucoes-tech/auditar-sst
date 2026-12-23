import {chromium} from 'playwright-core';
import assert from 'node:assert/strict';
import {readFile,writeFile} from 'node:fs/promises';
import path from 'node:path';
import {originalTechnicianWeb} from '../fly_sst_prod/technician-web-page.mjs';
import {createIdentityRoutes} from '../fly_sst_prod/identity-runtime.mjs';

const origin='https://auditar-sst-prod.fly.dev';
const root=path.resolve('approved-static');
const role=process.env.QA_ROLE;
assert.ok(['admin','tecnico'].includes(role));
const email='qa-'+role+'@example.invalid',password='SYNTHETIC-ONLY-123';
const account='qa-browser-'+role;
const profile={ok:true,account,name:'QA '+role,role,globalLegacyAccess:role==='admin',legacyUserId:'qa-'+role,requiresCompanyAssignment:false,companies:[{id:'00000000-0000-4000-8000-000000000001',name:'EMPRESA SINTETICA QA',legacyId:'qa-company',role:role==='admin'?'auditar_admin':'technician',cnpj:null,city:'Teste',uf:'PI'}]};
const token=['e30',Buffer.from(JSON.stringify({sub:account,exp:Math.floor(Date.now()/1000)+3600})).toString('base64url'),'synthetic'].join('.');
const response={ok:true,protocol:'sst-sync-v1',epoch:'sst-producao-limpa-20261222',profile,token};
const manifest=JSON.parse(await readFile('web-package-manifest.json','utf8'));
const serve=originalTechnicianWeb(root,manifest,process.env.SOURCE_SHA);
const fixture=createIdentityRoutes({
 origin,syncEpoch:response.epoch,allowSync:true,
 auth:{login:async(e,p)=>e===email&&p===password?{token,subject:account}:null,
 verify:async t=>t===token?account:null},
 limitLogin:async()=>true,
 transaction:async(subject,fn)=>{
  assert.equal(subject,account);
  return fn(async(sql,args)=>{
   if(sql.includes('device_session'))return {rows:[{result:profile}]};
   if(sql.includes('account_status'))return {rows:[{result:{registered:true,active:true,role}}]};
   if(sql.includes('device_sync_pull'))return {rows:[{result:{ok:true,changes:[],version:0,nextSinceVersion:0,hasMore:false}}]};
   throw Error('Unexpected synthetic SQL: '+sql);
  });
 }
});
const types={'.html':'text/html; charset=utf-8','.js':'application/javascript','.wasm':'application/wasm','.json':'application/json','.png':'image/png','.jpg':'image/jpeg','.otf':'font/otf','.bin':'application/octet-stream'};
const events=[],errors=[],assets=[],stages=[];
const {createServer}=await import('node:https');
const server=createServer({key:await readFile('qa-key.pem'),cert:await readFile('qa-cert.pem')},async(req,res)=>{
  const url=new URL(req.url,origin);
  if(url.origin!==origin){res.writeHead(403);return res.end();}
  if(url.pathname.startsWith('/api/')){
    const routePath=url.pathname,method=req.method;
    const event={method,path:routePath};events.push(event);
    const chunks=[];let size=0;
    for await(const c of req){size+=c.length;if(size>8192){res.writeHead(413);return res.end();}chunks.push(c);}
    const body=Buffer.concat(chunks);
    if(routePath==='/api/v1/auth/device-login'&&method==='POST'){
      try{const parsed=JSON.parse(body);event.emailMatched=parsed.email===email;event.passwordMatched=parsed.password===password;}catch{}
    }else if(method!=='GET'){res.writeHead(403);return res.end();}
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
await new Promise((resolve,reject)=>{server.once('error',reject);server.listen(443,'127.0.0.1',resolve);});
const browser=await chromium.launch({executablePath:'/usr/bin/google-chrome',headless:true,args:['--no-sandbox','--ignore-certificate-errors','--host-resolver-rules=MAP auditar-sst-prod.fly.dev 127.0.0.1, MAP * ~NOTFOUND','--disable-background-networking','--no-proxy-server']});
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
    if(events.some(e=>e.path==='/api/v1/auth/device-login'&&e.status===200)&&!/Entrar no Auditar SST/i.test(joined)&&!/Bem-vindo ao Auditar SST/i.test(joined)&&/Vistorias/i.test(joined)&&/Biblioteca de checklists/i.test(joined))break;
    await page.waitForTimeout(1000);
  }
  const words=(report.semantics||[]).join(' ');
  assert.ok(events.some(e=>e.path==='/api/v1/auth/device-login'&&e.emailMatched&&e.passwordMatched&&e.status===200),'Original login did not complete via synthetic original router');
  assert.doesNotMatch(words,/Entrar no Auditar SST/i,'Original login screen remained visible');
  assert.doesNotMatch(words,/Bem-vindo ao Auditar SST/i,'Welcome modal remained visible');
  assert.match(words,/Vistorias/i,'Original inspection module not visible');
  assert.match(words,/Biblioteca de checklists/i,'Original checklist module not visible');
  await page.screenshot({path:'role-evidence/home.png'});
  report.navigation=[];
  // Desktop sidebar uses original Flutter ListTiles. Click the actual
  // accessible widget; require a real navigation change and a back control.
  async function openModule(label,screenPattern){
    const before=(await collect()).join(' ');
    const locator=page.getByText(label,{exact:true}).first();
    const aria=page.getByLabel(label,{exact:true}).first();
    if(await locator.count())await locator.click({timeout:10000});
    else if(await aria.count())await aria.click({timeout:10000});
    else await page.getByRole('button',{name:label,exact:true}).first().click({timeout:10000});
    let after=[];
    for(let i=0;i<15;i++){after=await collect();if(after.join(' ')!==before&&screenPattern.test(after.join(' '))&&!/Mais opções e indicadores/i.test(after.join(' ')))break;await page.waitForTimeout(1000);}
    const joined=after.join(' ');
    assert.notEqual(joined,before,'Navigation did not change');
    assert.match(joined,screenPattern,'Requested original module did not open');
    assert.doesNotMatch(joined,/Mais opções e indicadores/i,'Original home still visible');
    report.navigation.push({label,semantics:after});
    await page.screenshot({path:'role-evidence/'+(label==='Vistorias'?'vistorias':'checklists')+'.png'});
    const back=page.getByRole('button',{name:/Voltar|Back/i}).first();
    await back.click({timeout:10000});
    await page.waitForTimeout(1000);
    assert.match((await collect()).join(' '),/Biblioteca de checklists/i,'Could not return to original home');
  }
  await openModule('Vistorias',/vistoria|hist.rico/i);
  await openModule('Biblioteca de checklists',/checklist|modelos/i);
  assert.equal(errors.length,0);
  console.log('SYNTHETIC_ORIGINAL_ROLE_NAVIGATION_OK',role);
}finally{
  if(page){
    await page.screenshot({path:'role-evidence/final-screen.png'}).catch(()=>{});
    // Do not record typed input values, JWTs, or response bodies.
    await writeFile('role-evidence/report.json',JSON.stringify({role,events,assets,stages,errors,...report},null,2));
  }
  console.log('SYNTHETIC_ROLE_DIAGNOSTIC',JSON.stringify({role,events,assets,stages,errors}));
  await browser.close();
  await new Promise(resolve=>server.close(resolve));
}
