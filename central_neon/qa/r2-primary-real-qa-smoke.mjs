// Explicitly invoked inside the existing QA Fly machine, never a public route.
// The input contains only two pre-authorized synthetic auth subjects, passed
// at execution time (not credentials, not stored). No login/session is minted.
import {readFileSync} from 'node:fs';
import {createHash} from 'node:crypto';
import {deflateSync} from 'node:zlib';
import pg from '/app/node_modules/pg/lib/index.js';
import {productionConfig,productionPostgresOptions,EPOCH,ORIGIN} from '/app/fly_sst_prod/config.mjs';
import {createSstDatabase} from '/app/central_neon/native-infrastructure.mjs';
import {createProductionR2} from '/app/fly_sst_prod/r2-production.mjs';
import {createProductionMediaRoute} from '/app/fly_sst_prod/production-media-runtime.mjs';
import {createPublicationMediaStage} from '/app/fly_sst_prod/publication-media-runtime.mjs';
import {createClientPanelStage} from '/app/fly_sst_prod/client-panel-runtime.mjs';
import {createPanelActions} from '/app/fly_sst_prod/original-panel-actions.mjs';
const {staff,client,kind,mode}=JSON.parse(readFileSync(0,'utf8'));
const env={...process.env,SST_R2_PRIMARY_INTERNAL_QA:'true'};
if(env.FLY_APP_NAME!=='auditar-sst-qa'||env.NEON_BRANCH_ID!=='br-snowy-lab-besdjf1f'||env.SST_ENVIRONMENT!=='homologacao'||
 !['pdf','photo','signature'].includes(kind)||!['upload','read','retry','conflict','share','unshare','client-read','client-denied','client-upload-denied'].includes(mode)||
 typeof staff!=='string'||!staff||typeof client!=='string'||!client||staff===client)throw Error('QA fixture required');
productionConfig(env);
const c='edc46cd9-3b25-4b80-9a01-21218d7def89',r='qa-20261228-2f7e7695-9632-427a-afb8-0a4fe191af6c',i='42593c17-f8a3-44b3-9b17-37b500f5509a';
const aid={pdf:'85000000-0000-4000-8000-000000001241',photo:'85000000-0000-4000-8000-000000001242',signature:'85000000-0000-4000-8000-000000001243'}[kind];
function pdf(different=false){
 const raw=Buffer.from('BT /F1 16 Tf 40 120 Td (QA FICTICIA - '+(different?'CONFLITO':'TESTE R2')+') Tj ET');
 const objects=['<< /Type /Catalog /Pages 2 0 R >>','<< /Type /Pages /Kids [3 0 R] /Count 1 >>','<< /Type /Page /Parent 2 0 R /MediaBox [0 0 400 180] /Resources << /Font << /F1 4 0 R >> >> /Contents 5 0 R >>','<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>','<< /Length '+raw.length+' >>\nstream\n'+raw.toString()+'\nendstream'];
 let body='%PDF-1.4\n',offsets=[0];
 for(const [idx,obj] of objects.entries()){offsets.push(Buffer.byteLength(body));body+=(idx+1)+' 0 obj\n'+obj+'\nendobj\n';}
 const xref=Buffer.byteLength(body);
 body+='xref\n0 '+offsets.length+'\n0000000000 65535 f \n'+offsets.slice(1).map(o=>String(o).padStart(10,'0')+' 00000 n \n').join('')+'trailer\n<< /Size '+offsets.length+' /Root 1 0 R >>\nstartxref\n'+xref+'\n%%EOF\n';
 return Buffer.from(body);
}
function png(different=false){
 const w=16,h=8,header=Buffer.alloc(13);header.writeUInt32BE(w,0);header.writeUInt32BE(h,4);header[8]=8;header[9]=2;
 const chunk=(name,body)=>{const t=Buffer.from(name),data=Buffer.concat([t,body]);let crc=0xffffffff;for(const b of data){crc^=b;for(let j=0;j<8;j++)crc=(crc>>>1)^((crc&1)?0xedb88320:0);}const n=Buffer.alloc(4),end=Buffer.alloc(4);n.writeUInt32BE(body.length);end.writeUInt32BE((crc^0xffffffff)>>>0);return Buffer.concat([n,data,end]);};
 const rows=[];for(let y=0;y<h;y++){const row=Buffer.alloc(1+w*3,255);row[0]=0;for(let x=0;x<w;x++){const mark=kind==='signature'?x===y||x===y+1:(x+y)%2===0;const off=1+x*3;if(mark){row[off]=different?150:36;row[off+1]=120;row[off+2]=190;}}rows.push(row);}
 return Buffer.concat([Buffer.from([137,80,78,71,13,10,26,10]),chunk('IHDR',header),chunk('IDAT',deflateSync(Buffer.concat(rows))),chunk('IEND',Buffer.alloc(0))]);
}
const bytes=kind==='pdf'?pdf():png(),mime=kind==='pdf'?'application/pdf':'image/png',sha=x=>createHash('sha256').update(x).digest('hex');
const pool=new pg.Pool(productionPostgresOptions(env.SST_DATABASE_URL));
const {transaction}=createSstDatabase(pool);
const {binding}=createProductionR2({env});
const staffToken='qa.fixture.staff',clientToken='qa.fixture.client';
const verify=async token=>token===staffToken?staff:token===clientToken?client:null;
const media=createProductionMediaRoute({env,verify,transaction,binding});
const publication=createPublicationMediaStage({verify,transaction,media,syncEpoch:EPOCH});
const createMedia=options=>createClientPanelStage({...options,mediaOptions:{env,binding}});
const panel=createPanelActions({transaction,createMedia});
const privateUrl=ORIGIN+'/api/v1/companies/'+c+'/media/'+kind+'/'+r+'/'+aid+'?epoch='+EPOCH;
const publicationUrl=ORIGIN+'/api/v1/companies/'+c+'/sync/publication-media?epoch='+EPOCH;
const publicUrl=ORIGIN+'/api/v1/companies/'+c+'/published-inspections/'+i+'/media/'+kind+'/'+aid;
const request=(url,token,method='GET',body,headers={})=>new Request(url,{method,headers:{Authorization:'Bearer '+token,...headers},...(body===undefined?{}:{body})});
const known=(cond,label)=>{if(!cond)throw Error(label);};
let result;
try{
 if(['upload','retry','conflict','client-upload-denied'].includes(mode)){
  const value=mode==='conflict'?(kind==='pdf'?pdf(true):png(true)):bytes;
  const res=await media(request(privateUrl,mode==='client-upload-denied'?clientToken:staffToken,'PUT',value,{'Content-Type':mime,'X-Content-SHA256':sha(value)}));
  const expected=mode==='conflict'?[409]:mode==='client-upload-denied'?[403]:mode==='retry'?[200]:[200,201];
  known(expected.includes(res.status),'upload-status-'+res.status);
  const json=await res.json();
  if(mode==='upload'||mode==='retry')known(json.ok===true&&json.asset?.assetId===aid&&json.asset?.sha256===sha(bytes)&&json.asset?.size===bytes.length,'upload-metadata-mismatch');
  result={status:res.status};
 }else if(mode==='read'){
  const res=await media(request(privateUrl,staffToken));known(res.status===200,'staff-read-'+res.status);
  const received=Buffer.from(await res.arrayBuffer());known(received.equals(bytes)&&res.headers.get('X-Content-SHA256')===sha(bytes),'staff-read-integrity');result={status:res.status};
 }else if(mode==='share'||mode==='unshare'){
  known(kind!=='signature','signatures are never shared');
  const res=await publication(request(publicationUrl,staffToken,'POST',JSON.stringify({action:mode,inspectionId:i,recordId:r,kind,assetId:aid}),{'Content-Type':'application/json'}));
  known(res.status===200,'publication-status-'+res.status);
  const j=await res.json();known(j.ok===true&&j.shared===(mode==='share'),'publication-response');result={status:res.status,shared:j.shared,changed:j.changed};
 }else if(mode==='client-read'||mode==='client-denied'){
  const route= createMedia({verify,transaction});
  const res=await route(request(publicUrl,clientToken));
  if(mode==='client-denied'){known(!res.ok,'unshared-client-read-allowed');result={status:res.status};}
  else{
   known(kind!=='signature'&&res.status===200,'client-read-status-'+res.status);
   const received=Buffer.from(await res.arrayBuffer());known(received.equals(bytes)&&res.headers.get('X-Content-SHA256')===sha(bytes),'client-read-integrity');
   const p=await panel({method:kind==='pdf'?'clientPortalPublishedPdfFile':'clientPortalPhotoEvidenceFile',args:kind==='pdf'?[c,i,aid]:[c,i+':'+aid],subject:client});
   known(p.ok===true&&Buffer.from(p.base64,'base64').equals(bytes),'original-panel-read-integrity');result={status:res.status,originalPanel:true};
  }
 }
 console.log(JSON.stringify({ok:true,kind,mode,size:bytes.length,sha256:sha(bytes),...result}));
}catch(e){console.log(JSON.stringify({ok:false,kind,mode,error:String(e?.message??'error').slice(0,150),code:e?.code??null,status:e?.status??null}));process.exitCode=1;}
finally{await pool.end();}
