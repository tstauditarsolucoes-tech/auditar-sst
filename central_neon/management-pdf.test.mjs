import test from 'node:test';
import assert from 'node:assert/strict';
import {createManagementPdf} from './management-pdf.mjs';
import {createKnowledgeReportsRouter} from './knowledge-reports-router.mjs';
const id='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa';
const data={ok:true,companyId:id,companyName:'Construção e Segurança (teste)',kind:'monthly',from:'2026-11-01',through:'2026-11-30',generatedAt:'2026-12-07T15:00:00Z',timeZone:'America/Fortaleza',currentOpenIsSnapshot:true,pdfGenerated:false,deliveryConfigured:false,totals:{publishedInspections:12,findingsCreated:8,approvedCorrections:5,currentOpen:3}};
test('PDF structure, offsets and Portuguese text',()=>{
 const bytes=createManagementPdf(data),s=bytes.toString('ascii');
 assert.ok(s.startsWith('%PDF-1.4\n'));assert.ok(s.endsWith('%%EOF\n'));
 const off=Number(/startxref\n(\d+)/.exec(s)[1]);assert.equal(s.slice(off,off+4),'xref');
 const positions=s.slice(off).split('\n').slice(3,9);
 positions.forEach((row,i)=>assert.equal(s.slice(Number(row.slice(0,10)),Number(row.slice(0,10))+7),(i+1)+' 0 obj'));
 const decoded=[...s.matchAll(/<([0-9a-f]+)> Tj/g)].map(x=>Buffer.from(x[1],'hex').toString('latin1')).join('\n');
 for(const value of ['Construção e Segurança (teste)','01/11/2026 a 30/11/2026','Correções aprovadas','12','8','5','3','Posição atual das pendências'])assert.ok(decoded.includes(value));
 assert.throws(()=>createManagementPdf({...data,totals:{...data.totals,currentOpen:null}}));
 assert.throws(()=>createManagementPdf({...data,from:'2026-02-30'}));
 assert.throws(()=>createManagementPdf({...data,currentOpenIsSnapshot:false}));
});
test('PDF route preserves admin restriction, scope and private headers',async()=>{
 let profile={ok:true,role:'tecnico'},result=data;
 const handle=createKnowledgeReportsRouter({verify:async t=>{if(t!=='qa.qa.qa')throw Error();return 'qa';},
  transaction:async(s,fn)=>fn(async sql=>({rows:[{result:sql.includes('panel_session')?profile:result}]}))});
 const req=(kind='monthly',token='qa.qa.qa')=>new Request('https://qa.example/api/v1/companies/'+id+'/reports/'+kind+'/pdf',{headers:{authorization:'Bearer '+token}});
 assert.equal((await handle(req())).status,403);
 profile={ok:true,role:'admin',globalAdmin:true};
 const r=await handle(req());assert.equal(r.status,200);
 assert.equal(r.headers.get('content-type'),'application/pdf');
 assert.equal(r.headers.get('cache-control'),'private, no-store');
 assert.equal(r.headers.get('content-disposition'),'attachment; filename="auditar-sst-monthly-2026-11-01.pdf"');
 const bytes=Buffer.from(await r.arrayBuffer());assert.equal(Number(r.headers.get('content-length')),bytes.length);
 assert.equal(bytes.subarray(0,8).toString(),'%PDF-1.4');
 assert.equal((await handle(req('monthly','bad.bad.bad'))).status,401);
 assert.equal((await handle(req('settings'))).status,404);
 result={...data,companyId:'bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb'};
 assert.equal((await handle(req())).status,503);
});
