// Run the actual Windows-derived Flutter Web artifact in Chrome.
// Real loopback HTTP serves the artifact and SQLite worker. External network is blocked.
import {createServer} from 'node:http';
import {chromium} from 'playwright-core';
import {readFile,stat,mkdir,writeFile} from 'node:fs/promises';
import path from 'node:path';
import assert from 'node:assert/strict';
const root=path.resolve(process.argv[2]||'.qa_web_full'),out=path.resolve('.qa_web_diagnostic');
const api=[],served=[],workerRequests=[];
const types={'.html':'text/html; charset=utf-8','.js':'application/javascript','.mjs':'application/javascript','.wasm':'application/wasm','.json':'application/json','.png':'image/png','.svg':'image/svg+xml','.woff2':'font/woff2','.ttf':'font/ttf','.otf':'font/otf','.css':'text/css','.bin':'application/octet-stream'};
await mkdir(out,{recursive:true});
const server=createServer(async (req,res)=>{
  try {
    const url=new URL(req.url,'http://127.0.0.1');
    if(url.pathname.startsWith('/api/')){
      api.push({method:req.method,path:url.pathname});
      res.writeHead(503,{'Content-Type':'application/json'});return res.end('{"ok":false,"error":"qa_network_isolated"}');
    }
    if(req.method!=='GET'){res.writeHead(405);return res.end();}
    const rel=decodeURIComponent(url.pathname.slice(1))||'index.html';
    const file=path.resolve(root,rel);
    if(!file.startsWith(root+path.sep)||!(await stat(file)).isFile()){res.writeHead(404);return res.end();}
    const body=await readFile(file);served.push(rel);if(/sqlite|sqflite/i.test(rel))workerRequests.push({file:rel,size:body.length,type:types[path.extname(file)]});
    res.writeHead(200,{'Content-Type':types[path.extname(file)]||'application/octet-stream','Cache-Control':'no-store'});res.end(body);
  }catch{res.writeHead(404);res.end();}
});
await new Promise((resolve,reject)=>{server.once('error',reject);server.listen(0,'127.0.0.1',resolve);});
const origin='http://127.0.0.1:'+server.address().port;
let browser;
const errors=[],blocked=[],bundled=[],boot=[];let report={};
try{
 browser=await chromium.launch({executablePath:'/usr/bin/google-chrome',headless:true,args:['--no-sandbox','--disable-dev-shm-usage','--host-resolver-rules=MAP * ~NOTFOUND, EXCLUDE 127.0.0.1','--no-proxy-server','--disable-background-networking']});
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
  return route.continue();
 });
 const page=await context.newPage();
 page.on('pageerror',e=>errors.push((e.stack||e.message).slice(0,2500)));
 page.on('console',m=>{if(m.type()==='error')errors.push(m.text().slice(0,400));if(m.text().includes('ORIGINAL_WEB_'))boot.push(m.text().slice(0,3500));});
 await page.goto(origin+'/',{waitUntil:'domcontentloaded'});
 for(let i=0;i<60&&!boot.some(x=>x.includes('ORIGINAL_WEB_SQLITE_REOPEN_'));i++)await page.waitForTimeout(1000);
 // Flutter's accessibility tree is opt-in and can live in open shadow roots.
 // Activate the placeholder via its DOM click event, then wait for actual
 // semantics instead of treating the initial canvas as an absent login.
 const placeholder=page.locator('flt-semantics-placeholder,[aria-label="Enable accessibility"]').first();
 const collect=()=>page.evaluate(()=>{
  const all=[];
  function scan(root){for(const e of root.querySelectorAll('*')){all.push(e);if(e.shadowRoot)scan(e.shadowRoot);}}
  scan(document);
  const nodes=all.filter(e=>e.tagName.toLowerCase()==='flt-semantics'||e.hasAttribute('aria-label'));
  const semantics=nodes.map(e=>[e.getAttribute('aria-label'),e.getAttribute('aria-placeholder'),e.getAttribute('placeholder'),e.textContent].filter(Boolean).join(' ').trim()).filter(Boolean).slice(0,100);
  const text=(document.body.innerText||'').slice(0,2000);
  return {title:document.title,flutterView:all.some(e=>['flutter-view','flt-glass-pane'].includes(e.tagName.toLowerCase())),semantics,text,semanticNodes:nodes.filter(e=>e.tagName.toLowerCase()==='flt-semantics').length};
 });
 let dom=await collect();
 let accessibilityActivation='not-needed';
 for(let i=0;i<30;i++){
  if(await placeholder.count()&&dom.semanticNodes===0){
   try{await placeholder.evaluate(e=>e.click());accessibilityActivation='dom-click';}
   catch{accessibilityActivation='click-failed';}
  }
  await page.waitForTimeout(1000);
  dom=await collect();
  if(dom.semanticNodes>0&&/entrar|acessar|senha|usu.rio|e-mail/i.test([dom.text,...dom.semantics].join(' ')))break;
 }
 await page.screenshot({path:path.join(out,'original-web-chrome.png'),fullPage:true});
 const combined=[dom.text,...dom.semantics].join(' ');
 dom.accessibilityActivation=accessibilityActivation;
 report={...dom,boot,workerRequests,sqliteReopen:boot.some(x=>x.includes('ORIGINAL_WEB_SQLITE_REOPEN_OK')),served:[...new Set(served)].filter(x=>/sqlite|sqflite/i.test(x)),loginVisible:/entrar|acessar|senha|usu.rio|e-mail/i.test(combined),errors:errors.slice(0,40),blocked:[...new Set(blocked)].slice(0,40),bundled:[...new Set(bundled)],api};
 await writeFile(path.join(out,'report.json'),JSON.stringify(report,null,2));
 console.log('SST_ORIGINAL_WEB_RUNTIME',JSON.stringify(report));
 assert.equal(dom.flutterView,true,'Flutter original did not mount');
 assert.equal(report.sqliteReopen,true,'SQLite Web synthetic transaction/reopen failed');
 assert.equal(report.loginVisible,true,'Original login not accessible; inspect screenshot and runtime errors');
 assert.equal(api.filter(x=>x.method!=='GET').length,0,'Unexpected write during bootstrap');
 console.log('ORIGINAL_WEB_LOGIN_RUNTIME_OK — no real authentication or admin verification');
}finally{if(browser)await browser.close();await new Promise(resolve=>server.close(resolve));}
