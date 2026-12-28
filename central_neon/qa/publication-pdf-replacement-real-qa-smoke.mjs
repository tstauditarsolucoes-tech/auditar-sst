// Explicitly invoked inside QA Fly machine. Only pre-authorized synthetic
// subjects are passed at runtime. No login, session or secret is minted.
import {readFileSync} from 'node:fs';
import {createHash} from 'node:crypto';
import pg from '/app/node_modules/pg/lib/index.js';
import {productionConfig,productionPostgresOptions,EPOCH,ORIGIN} from '/app/fly_sst_prod/config.mjs';
import {createSstDatabase} from '/app/central_neon/native-infrastructure.mjs';
import {createProductionR2} from '/app/fly_sst_prod/r2-production.mjs';
import {createProductionMediaRoute} from '/app/fly_sst_prod/production-media-runtime.mjs';
import {createPublicationMediaStage} from '/app/fly_sst_prod/publication-media-runtime.mjs';
import {createClientPanelStage} from '/app/fly_sst_prod/client-panel-runtime.mjs';
import {createPanelActions} from '/app/fly_sst_prod/original-panel-actions.mjs';
const {staff,client,steps:requested}=JSON.parse(readFileSync(0,'utf8'));
const env=process.env;
const steps=['baseline','upload','retry-upload','share-old','share-photo','client-old','client-photo','missing-previous','client-replace-denied','same-id','pre-replacement','replace','retry-replacement','post-replacement','client-new','client-old-denied','staff-old','staff-new','withdraw-new','withdraw-photo','client-new-denied','client-photo-denied','final','cleanup'];
if(env.FLY_APP_NAME!=='auditar-sst-qa'||env.NEON_BRANCH_ID!=='br-snowy-lab-besdjf1f'||env.SST_ENVIRONMENT!=='homologacao'||env.SST_R2_PRIMARY_INTERNAL_QA!=='true'||!Array.isArray(requested)||requested.length<1||requested.length>4||!requested.every(step=>steps.includes(step))||typeof staff!=='string'||!staff||typeof client!=='string'||!client||staff===client)throw Error('QA fixture required');
productionConfig(env);
const c='edc46cd9-3b25-4b80-9a01-21218d7def89',r='qa-20261228-2f7e7695-9632-427a-afb8-0a4fe191af6c',i='42593c17-f8a3-44b3-9b17-37b500f5509a';
const ids={old:'85000000-0000-4000-8000-000000001241',photo:'85000000-0000-4000-8000-000000001242',next:'85000000-0000-4000-8000-000000001260',absent:'85000000-0000-4000-8000-000000001261'};
function newPdf(){
 const raw=Buffer.from('BT /F1 16 Tf 40 120 Td (QA FICTICIA - PDF SUBSTITUTO) Tj ET');
 const objects=['<< /Type /Catalog /Pages 2 0 R >>','<< /Type /Pages /Kids [3 0 R] /Count 1 >>','<< /Type /Page /Parent 2 0 R /MediaBox [0 0 400 180] /Resources << /Font << /F1 4 0 R >> >> /Contents 5 0 R >>','<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>','<< /Length '+raw.length+' >>\nstream\n'+raw.toString()+'\nendstream'];
 let body='%PDF-1.4\n',offsets=[0];
 for(const [idx,obj] of objects.entries()){offsets.push(Buffer.byteLength(body));body+=(idx+1)+' 0 obj\n'+obj+'\nendobj\n';}
 const xref=Buffer.byteLength(body);
 body+='xref\n0 '+offsets.length+'\n0000000000 65535 f \n'+offsets.slice(1).map(o=>String(o).padStart(10,'0')+' 00000 n \n').join('')+'trailer\n<< /Size '+offsets.length+' /Root 1 0 R >>\nstartxref\n'+xref+'\n%%EOF\n';
 return Buffer.from(body);
}
const sha=x=>createHash('sha256').update(x).digest('hex'),bytes=newPdf();
const expected={old:{kind:'pdf',hash:'d50c75b9e6f229f59e30d7d251a2d0d22b010689062c9b86b293b44781bc62b6',size:597},photo:{kind:'photo',hash:'367f7c748a9164c7bb23d0dd2505069fe520295c409dfc725a49c96a94653424',size:86},next:{kind:'pdf',hash:sha(bytes),size:bytes.length}};
const pool=new pg.Pool(productionPostgresOptions(env.SST_DATABASE_URL));
const {transaction}=createSstDatabase(pool);
const {binding}=createProductionR2({env});
const staffToken='qa.fixture.staff',clientToken='qa.fixture.client';
const verify=async token=>token===staffToken?staff:token===clientToken?client:null;
const media=createProductionMediaRoute({env,verify,transaction,binding});
const publication=createPublicationMediaStage({verify,transaction,media,syncEpoch:EPOCH});
const createMedia=options=>createClientPanelStage({...options,mediaOptions:{env,binding}});
const clientMedia=createMedia({verify,transaction});
const panel=createPanelActions({transaction,createMedia});
const privateUrl=key=>ORIGIN+'/api/v1/companies/'+c+'/media/'+expected[key].kind+'/'+r+'/'+ids[key]+'?epoch='+EPOCH;
const publicationUrl=ORIGIN+'/api/v1/companies/'+c+'/sync/publication-media?epoch='+EPOCH;
const publicUrl=key=>ORIGIN+'/api/v1/companies/'+c+'/published-inspections/'+i+'/media/'+expected[key].kind+'/'+ids[key];
const request=(url,token,method='GET',body,headers={})=>new Request(url,{method,headers:{Authorization:'Bearer '+token,...headers},...(body===undefined?{}:{body})});
const check=(cond,label)=>{if(!cond)throw Error(label);};
const action=async (action,key='next',previous='old',token=staffToken,status=200,changed=null)=>{
 const body=action==='list'?{action,recordId:r}:{action,recordId:r,inspectionId:i,kind:expected[key].kind,assetId:ids[key],...(action==='replace'?{previousAssetId:ids[previous]}:{})};
 const res=await publication(request(publicationUrl,token,'POST',JSON.stringify(body),{'Content-Type':'application/json'}));
 check(res.status===status,action+'-status-'+res.status);
 const result=await res.json();
 if(status===200&&action!=='list')check(result.ok===true&&result.shared===(action!=='unshare')&&(changed===null||result.changed===changed),'bad-action-response');
 return {status:res.status,...(action==='list'?{items:result.items}:status===200?{changed:result.changed}:{error:result.error})};
};
async function list(keys){
 const result=await action('list');
 check(Array.isArray(result.items)&&result.items.length===keys.length&&keys.every(key=>result.items.some(x=>x.assetId===ids[key]&&x.kind===expected[key].kind&&x.size===expected[key].size)),'unexpected-shared-assets');
 return {status:200,sharedCount:keys.length};
}
async function read(key,scope,status=200){
 const isClient=scope==='client';
 const res=await (isClient?clientMedia(request(publicUrl(key),clientToken)):media(request(privateUrl(key),staffToken)));
 check(res.status===status,scope+'-'+key+'-status-'+res.status);
 if(status!==200)return {status:res.status};
 const received=Buffer.from(await res.arrayBuffer()),meta=expected[key];
 check(received.length===meta.size&&sha(received)===meta.hash&&res.headers.get('X-Content-SHA256')===meta.hash,'content-integrity');
 if(isClient){
  const p=await panel({method:meta.kind==='pdf'?'clientPortalPublishedPdfFile':'clientPortalPhotoEvidenceFile',args:meta.kind==='pdf'?[c,i,ids[key]]:[c,i+':'+ids[key]],subject:client});
  check(p.ok===true&&Buffer.from(p.base64,'base64').equals(received),'original-panel-integrity');
 }
 return {status:res.status,size:meta.size,sha256:meta.hash,originalPanel:isClient};
}
try{
 for(const step of requested){
 let result;
 try{
 switch(step){
 case 'baseline':case 'final':result=await list([]);break;
 case 'upload':case 'retry-upload':{
 const response=await media(request(privateUrl('next'),staffToken,'PUT',bytes,{'Content-Type':'application/pdf','X-Content-SHA256':expected.next.hash}));
 check((step==='upload'?[200,201]:[200]).includes(response.status),'upload-status-'+response.status);
 const j=await response.json();
 check(j.ok===true&&j.asset.assetId===ids.next&&j.asset.sha256===expected.next.hash&&j.asset.size===bytes.length,'upload-data');
 result={status:response.status,sha256:expected.next.hash,size:bytes.length};break;
 }
 case 'share-old':result=await action('share','old');break;
 case 'share-photo':result=await action('share','photo');break;
 case 'client-old':result=await read('old','client');break;
 case 'client-photo':result=await read('photo','client');break;
 case 'missing-previous':result=await action('replace','next','absent',staffToken,409);break;
 case 'client-replace-denied':result=await action('replace','next','old',clientToken,403);break;
 case 'same-id':result=await action('replace','old','old',staffToken,400);break;
 case 'pre-replacement':result=await list(['old','photo']);break;
 case 'replace':result=await action('replace','next','old',staffToken,200,true);break;
 case 'retry-replacement':result=await action('replace','next','old',staffToken,200,false);break;
 case 'post-replacement':result=await list(['next','photo']);break;
 case 'client-new':result=await read('next','client');break;
 case 'client-old-denied':result=await read('old','client',404);break;
 case 'staff-old':result=await read('old','staff');break;
 case 'staff-new':result=await read('next','staff');break;
 case 'withdraw-new':result=await action('unshare','next');break;
 case 'withdraw-photo':result=await action('unshare','photo');break;
 case 'client-new-denied':result=await read('next','client',404);break;
 case 'client-photo-denied':result=await read('photo','client',404);break;
 case 'cleanup':for(const key of ['old','next','photo'])await action('unshare',key);result=await list([]);break;
 }
 console.log(JSON.stringify({ok:true,step,...result}));
}catch(e){console.log(JSON.stringify({ok:false,step,error:String(e?.message??'error').slice(0,120)}));process.exitCode=1;break;}
 }
}finally{await pool.end();}
