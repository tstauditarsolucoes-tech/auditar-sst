// Run the actual Windows-derived Flutter Web artifact in Chrome.
// All network requests are intercepted. No real login, credentials or data.
import {chromium} from 'playwright-core';
import {readFile,stat,mkdir,writeFile} from 'node:fs/promises';
import path from 'node:path';
import assert from 'node:assert/strict';
const root=path.resolve(process.argv[2]||'.qa_web_full'),out=path.resolve('.qa_web_diagnostic');
const origin='https://br-noisy-mode-bess53yc-auditarsst.compute.c-9.us-east-2.aws.neon.tech';
const types={'.html':'text/html; charset=utf-8','.js':'application/javascript','.mjs':'application/javascript','.wasm':'application/wasm','.json':'application/json','.png':'image/png','.svg':'image/svg+xml','.woff2':'font/woff2','.ttf':'font/ttf','.otf':'font/otf','.css':'text/css','.bin':'application/octet-stream'};
await mkdir(out,{recursive:true});
const browser=await chromium.launch({executablePath:'/usr/bin/google-chrome',headless:true,args:['--no-sandbox','--disable-dev-shm-usage']});
const errors=[],blocked=[],api=[],bundled=[];let report={};
try{
 const context=await browser.newContext({viewport:{width:1440,height:900},serviceWorkers:'block'});
 await context.route('**/*',async route=>{
  const req=route.request(),url=new URL(req.url());
  if(url.origin!==origin){
   // Flutter sometimes resolves CanvasKit to its CDN. Use the identical bundled asset only.
   const suffix=url.pathname.match(/^\/flutter-canvaskit\/[a-f0-9]{40}\/((?:chromium\/)?canvaskit\.(?:js|wasm))$/)?.[1]
     ??url.pathname.match(/^\/canvaskit\/((?:chromium\/)?canvaskit\.(?:js|wasm))$/)?.[1];
   if(url.hostname==='www.gstatic.com'&&suffix&&!suffix.includes('..')){
    const candidate=path.resolve(root,'canvaskit',suffix);
    if(candidate.startsWith(root+path.sep)){try{const body=await readFile(candidate);bundled.push(suffix);return await route.fulfill({status:200,contentType:types[path.extname(candidate)]||'application/octet-stream',body,headers:{'access-control-allow-origin':origin}});}catch{}}
   }
   blocked.push(url.hostname+url.pathname.slice(0,100));return route.abort();
  }
  if(url.pathname.startsWith('/api/')){
   api.push({method:req.method(),path:url.pathname});
   return route.fulfill({status:503,contentType:'application/json',body:JSON.stringify({ok:false,error:'qa_network_isolated'})});
  }
  if(req.method()!=='GET')return route.fulfill({status:405,body:''});
  let rel;
  try{rel=decodeURIComponent(url.pathname.slice(1))||'index.html';}catch{return route.abort();}
  const file=path.resolve(root,rel);
  if(!file.startsWith(root+path.sep))return route.abort();
  try{if(!(await stat(file)).isFile())throw Error();return await route.fulfill({status:200,contentType:types[path.extname(file)]||'application/octet-stream',body:await readFile(file)});}
  catch{return route.fulfill({status:404,body:''});}
 });
 const page=await context.newPage();
 page.on('pageerror',e=>errors.push((e.stack||e.message).slice(0,2500)));
 page.on('console',m=>{if(m.type()==='error')errors.push(m.text().slice(0,400));});
 await page.goto(origin+'/',{waitUntil:'domcontentloaded'});
 await page.waitForTimeout(18000);
 const placeholder=page.locator('flt-semantics-placeholder');
 if(await placeholder.count()){try{await placeholder.first().click({force:true,timeout:3000});}catch{}}
 await page.waitForTimeout(2500);
 await page.screenshot({path:path.join(out,'original-web-chrome.png'),fullPage:true});
 const dom=await page.evaluate(()=>({
  title:document.title,
  flutterView:!!document.querySelector('flutter-view,flt-glass-pane'),
  semantics: Array.from(document.querySelectorAll('flt-semantics,[aria-label]')).map(e=>(e.getAttribute('aria-label')||e.textContent||'').trim()).filter(Boolean).slice(0,70),
  text:(document.body.innerText||'').slice(0,2000)
 }));
 const combined=[dom.text,...dom.semantics].join(' ');
 report={...dom,loginVisible:/entrar|acessar|senha|usu.rio|e-mail/i.test(combined),errors:errors.slice(0,40),blocked:[...new Set(blocked)].slice(0,40),bundled:[...new Set(bundled)],api};
 await writeFile(path.join(out,'report.json'),JSON.stringify(report,null,2));
 console.log('SST_ORIGINAL_WEB_RUNTIME',JSON.stringify(report));
 assert.equal(dom.flutterView,true,'Flutter original did not mount');
 assert.equal(report.loginVisible,true,'Original login not accessible; inspect screenshot and runtime errors');
 assert.equal(api.filter(x=>x.method!=='GET').length,0,'Unexpected write during bootstrap');
 console.log('ORIGINAL_WEB_LOGIN_RUNTIME_OK — no real authentication or admin verification');
}finally{await browser.close();}
