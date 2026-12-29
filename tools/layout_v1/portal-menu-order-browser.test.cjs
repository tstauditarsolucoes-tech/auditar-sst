// Actual browser geometry and screenshots, using only offline, fictitious
// portal-preview.cjs output. No external service, accounts or deployment.
// Usage: node tools/layout_v1/portal-menu-order-browser.test.cjs /tmp/portal-390
const test=require('node:test');
const assert=require('node:assert/strict');
const fs=require('node:fs');
const os=require('node:os');
const path=require('node:path');
const {execFileSync}=require('node:child_process');
const {pathToFileURL}=require('node:url');
const root=path.resolve(__dirname,'../..');
const out=path.resolve(process.argv[2]||path.join(os.tmpdir(),'portal-390'));
const css=path.join(root,'feature_sources/panel-professional-v15.css');

const roleReady={
 cliente:'body.nc32-client-mode #dashboard:not(.hidden)',
 admin:'body.v57-admin-central #dashboard:not(.hidden)',
 grupo:'#dashboard:not(.hidden) #groupWorkspace:not(.hidden)',
};

async function measure(page){
 return page.locator('#portalNav nav').evaluate(nav=>{
  const items=[...nav.children].filter(b=>b.tagName==='BUTTON'&&b.getClientRects().length&&getComputedStyle(b).visibility!=='hidden')
   .map(b=>{
    const r=b.getBoundingClientRect();
    return {key:b.dataset.portalNav||b.dataset.v57AdminSide,label:b.textContent.trim(),
      left:r.left,top:r.top,width:r.width,height:r.height};
   });
  const style=getComputedStyle(nav), rect=nav.getBoundingClientRect();
  return {items,display:style.display,flow:style.gridAutoFlow,wrap:style.flexWrap,
   columns:style.gridTemplateColumns,overflow:style.overflowX,scrollWidth:nav.scrollWidth,
   clientWidth:nav.clientWidth,left:rect.left,right:rect.right,viewport:innerWidth};
 });
}

function assertOrder(snapshot,role,description){
 const {items}=snapshot;
 assert.ok(items.length>0,description+' menu visible');
 assert.equal(new Set(items.map(x=>x.key)).size,items.length,description+' unique keys');
 assert.ok(items.every(i=>i.key&&i.height>=43.9&&i.width>=44),description+' touch targets');
 assert.ok(snapshot.left>=-1&&snapshot.right<=snapshot.viewport+1,description+' contained nav');
 if(snapshot.viewport<=900)assert.equal(snapshot.overflow,'auto',description+' internal horizontal scroll');
 // Cluster by real row coordinates. The original History button has a 3px
 // top margin, so allow 6px in one visual row (rows are >=44px high).
 const rows=[];
 for(const item of [...items].sort((a,b)=>a.top-b.top||a.left-b.left)){
  const row=rows.find(r=>Math.abs(item.top-r.top)<=6);
  if(row)row.items.push(item);else rows.push({top:item.top,items:[item]});
 }
 const visual=rows.flatMap(r=>r.items.sort((a,b)=>a.left-b.left).map(i=>i.key));
 assert.deepEqual(visual,items.map(i=>i.key),description+' visual reading order must equal DOM order');
 if(snapshot.viewport>900){
  // Desktop keeps the pre-existing V48 layout; preserve visible destinations,
  // touch targets, containment and logical reading order without forcing a mobile grid.
  return rows.map(r=>r.items.map(i=>i.key));
 }
 if(role==='cliente'){
  assert.equal(snapshot.display,'flex',description+' customer single-line flex');
  assert.equal(snapshot.wrap,'nowrap');
  assert.equal(rows.length,1,description+' customer has exactly one row');
 }else{
  assert.equal(snapshot.display,'grid');
  assert.equal(snapshot.flow,'row');
  if(role==='admin'){
   // Seven buttons, three per row: every destination visible, no sideways scrolling.
   assert.ok(snapshot.scrollWidth<=snapshot.clientWidth+1,description+' admin fits without scrolling');
  }else{
   assert.ok(rows.length<=2,description+' group at most two rows');
   assert.equal(rows[0].items.length,Math.ceil(items.length/2),description+' first row filled first');
  }
 }
 return rows.map(r=>r.items.map(i=>i.key));
}

test('offline portal: responsive navigation and screenshots at 390, 768, 900 and 1366 px',async()=>{
 const {chromium}=require('playwright');
 const fixture=fs.mkdtempSync(path.join(os.tmpdir(),'sst-menu-preview-'));
 let browser;
 try{
  // Real original HTML/JS/CSS assembled by the existing fixture generator.
  execFileSync(process.execPath,[path.join(__dirname,'portal-preview.cjs'),css,fixture],{cwd:root,stdio:'inherit'});
  const options={headless:true};
  if(process.env.CHROMIUM_PATH)options.executablePath=process.env.CHROMIUM_PATH;
  browser=await chromium.launch(options);
  fs.mkdirSync(out,{recursive:true});
  const evidence={};
  for(const role of Object.keys(roleReady)){
   for(const width of [390,768,900,1366]){
    const page=await browser.newPage({viewport:{width,height:844},deviceScaleFactor:1,locale:'pt-BR'});
    const errors=[];
    page.on('pageerror',e=>errors.push(String(e)));
    // Offline fixtures only. Block external network even if a fixture regresses.
    await page.route('**/*',r=>/^(file:|data:|blob:)/.test(r.request().url())?r.continue():r.abort());
    await page.goto(pathToFileURL(path.join(fixture,role+'.html')).href);
    await page.locator(roleReady[role]).waitFor({state:'visible',timeout:12000});
    await page.locator('#portalNav nav').waitFor({state:'visible'});
    await page.evaluate(()=>new Promise(resolve=>requestAnimationFrame(()=>requestAnimationFrame(resolve))));
    assert.deepEqual(errors,[],role+' '+width+' runtime errors');
    const snapshot=await measure(page);
    const rows=assertOrder(snapshot,role,role+' '+width);
    const keys=snapshot.items.map(i=>i.key);
    if(role==='cliente'){
     assert.deepEqual([...keys].sort(),['actions','history','overview','reports']);
     const bottom=await page.locator('#v51MobileNav [data-v51nav]').evaluateAll(buttons=>
      buttons.filter(b=>b.getClientRects().length).map(b=>b.dataset.v51nav));
     if(width===390)assert.deepEqual([...bottom].sort(),[...keys].sort(),'same enabled destinations in bottom nav');
    }else if(role==='admin'){
     assert.deepEqual(keys,['overview','companies','validations','agenda','groups','access','archived']);
     if(width<=900)assert.deepEqual(rows.map(r=>r.length),[3,3,1]);
     // Company cards must finish rendering; no masked formatter error.
     await page.locator('.v53-company .meta').filter({hasText:'00.000.000/0001-00'}).first().waitFor({state:'visible'});
    }else{
     assert.ok(keys.includes('units')&&keys.includes('overview'), 'group navigation fixture');
     assert.ok(!keys.includes('groups')&&!keys.includes('cipa')&&!keys.includes('documents'),'group hidden modules');
     // The group rollup must complete and render its comparison (not silently
     // stop at trainingExpired). Verify the actual painted word rectangles.
     await page.locator('#v51GroupCompare').waitFor({state:'visible'});
     const label=await page.locator('#portalNav nav button[data-portal-nav="training"] span').evaluate(span=>{
      const walker=document.createTreeWalker(span,NodeFilter.SHOW_TEXT);
      const button=span.closest('button').getBoundingClientRect(),words=[];
      for(let node=walker.nextNode();node;node=walker.nextNode()){
       for(const match of node.textContent.matchAll(/\S+/g)){
        const range=document.createRange();range.setStart(node,match.index);range.setEnd(node,match.index+match[0].length);
        const rects=[...range.getClientRects()];
        words.push({word:match[0],pieces:rects.length,inside:rects.every(r=>r.left>=button.left-1&&r.right<=button.right+1)});
       }
      }
      return words;
     });
     assert.ok(label.some(w=>w.word==='Treinamentos'),'original group label present');
     if(width<=900)assert.ok(label.every(w=>w.pieces===1&&w.inside),'each group training label word fits intact');
    }
    // Capture before any simulated changes (12 PNGs on complete success).
    await page.screenshot({path:path.join(out,role+'-'+width+'.png'),animations:'disabled'});
    (evidence[role]??={})[width]={viewport:width,height:844,rows,domOrder:keys,visibleButtons:keys.length};
    // Exercise changing permissions/menu count in local DOM only. Retain the
    // real DOM order and class hiding rules; do not call any backend.
    if(role==='grupo'&&width===390){
     const enabled=await page.locator('#portalNav nav').evaluate(nav=>
      [...nav.children].filter(b=>b.tagName==='BUTTON'&&b.getClientRects().length).map(b=>b.dataset.portalNav));
     for(let n=1;n<=enabled.length;n++){
      // Omit alternating destinations rather than only a continuous prefix.
      const keep=enabled.filter((_,i)=>i%2===0).concat(enabled.filter((_,i)=>i%2!==0)).slice(0,n);
      await page.locator('#portalNav nav').evaluate((nav,{enabled,keep})=>{
       for(const b of nav.querySelectorAll('button[data-portal-nav]')){
        if(enabled.includes(b.dataset.portalNav))b.classList.toggle('hidden',!keep.includes(b.dataset.portalNav));
       }
      },{enabled,keep});
      const changed=await measure(page);
      assert.equal(changed.items.length,n);
      assertOrder(changed,'grupo','group with '+n+' enabled destinations');
     }
    }
    // Exercise one real navigation per role without any external requests.
    if(width===390||width===1366){
     const selector=role==='admin'?'[data-v57-admin-side="companies"]':role==='grupo'?'[data-portal-nav="units"]':'[data-portal-nav="actions"]';
     await page.locator('#portalNav nav '+selector).click();
     await page.locator('#portalNav nav '+selector+(role==='admin'?'.v57-active':'.nav-active')).waitFor({state:'visible'});
     await page.evaluate(()=>new Promise(resolve=>requestAnimationFrame(()=>requestAnimationFrame(resolve))));
    }
    assert.deepEqual(errors,[],role+' '+width+' runtime errors after checks');
    await page.close();
   }
  }
  fs.writeFileSync(path.join(out,'menu-order.json'),JSON.stringify(evidence,null,2)+'\n');
  console.log('verified PNG screenshots and order:',out);
 }finally{
  if(browser)await browser.close();
  fs.rmSync(fixture,{recursive:true,force:true});
 }
});
