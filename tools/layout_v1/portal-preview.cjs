// Offline screenshots only: assembles the actual page, then replaces transport
// with deterministic fictitious results. Never deploy or bundle this script.
const fs=require('node:fs');
const path=require('node:path');
const {pathToFileURL}=require('node:url');
const root=path.resolve(__dirname,'../..');
const cssPath=process.argv[2],out=process.argv[3];
if(!cssPath||!out)throw Error('usage: node portal-preview.cjs CSS OUT_DIRECTORY');
const ref=path.join(root,'reference_sources/vercel-auditar-sst-dpl_3ZmYC3wMNGjcLDsnspAgyp94ksqa');
const source={professionalCss:fs.readFileSync(cssPath).toString('base64')};
for(const name of ['src/public/index.html','src/public/cliente-original.js','src/public/auditar-transport.js'])source[name]=fs.readFileSync(path.join(ref,name)).toString('base64');
const company={id:'00000000-0000-4000-8000-000000000101',name:'Empresa fictícia A',cnpj:'00000000000100',city:'Teresina',updatedAt:'2026-12-29T11:00:00Z',permissions:{naoConformidades:true,treinamentos:true,relatorios:true},nonConformities:[],inspections:[],trainings:[],actions:[],reports:[],managementRecords:{agenda:[],documents:[],incidents:[],requests:[]},evidenceSummary:{pending:0},panelConfig:{modules:{documents:false,cipa:false},order:[]}};
const group={id:'00000000-0000-4000-8000-000000000102',name:'Grupo fictício',showCipa:false,panelConfig:{modules:{documents:false,cipa:false}}};
const unit={id:'00000000-0000-4000-8000-000000000103',groupId:group.id,name:'Unidade fictícia A',cnpj:'00000000000100',city:'Teresina',companyId:company.id};
// Same response shape as the authorised agGroupRollup read in the server.
// Unknown indicators stay null, not invented zeros.
const rollup={ok:true,partial:true,counts:{workers:null,opportunities:null,trainingExpired:null,pendingValidations:0,photoEvidence:0,incidentsOpen:0,requestsOpen:0,unsafeActs:null,unsafeConditions:null,withPublication:1},units:[{unitId:unit.id,name:unit.name,cnpj:unit.cnpj,linked:true,workers:null,opportunities:null,trainingExpired:null,pendingValidations:0,photoEvidence:0,incidentsOpen:0,requestsOpen:0,openNcs:0,publishedInspections:0,unsafeActs:null,unsafeConditions:null,activities:[],improvements:[]}],recentActivities:[],coverage:{linked:1,total:1,recentLimitPerUnit:12}};
const roles={cliente:{name:'Cliente de teste',role:'cliente'},admin:{name:'ADM de teste',role:'admin'},grupo:{name:'Diretoria de teste',role:'grupo'}};
async function go(){
 const {createFullPanelPage}=await import(pathToFileURL(path.join(root,'fly_sst_prod/original-panel-runtime.mjs')));
 const page=await createFullPanelPage({source,firstAccess:true,firstAccessLabel:'Primeiro acesso do cliente'});
 async function asset(url){let data;const res={setHeader(){},end(x){data=x}};if(!await page({method:'GET'},res,url)||!data)throw Error('missing '+url);return data.toString('utf8');}
 const [html,js,css]=await Promise.all(['/cliente','/cliente-original.js','/panel-professional-v15.css'].map(asset));
 fs.mkdirSync(out,{recursive:true});
 for(const [role,user] of Object.entries(roles)){
  const mock=`(()=>{const user=${JSON.stringify(user)},company=${JSON.stringify(company)},group=${JSON.stringify(group)},unit=${JSON.stringify(unit)},role=${JSON.stringify(role)},rollup=${JSON.stringify(rollup)};let calls=[];
  window.AuditarTransport=Object.freeze({call(method,args,success,fail){calls.push(method);let r={ok:true,items:[],users:[],companies:[company],topics:[],threads:[],alerts:[],records:[],available:false};
  if(method==='agUnifiedLogin')r={ok:true,token:'fixture-preview-'+role,portalMode:role==='grupo'?'group':'individual',user};
  if(['clientPortalStartData','clientPortalData','clientPortalCompanyData'].includes(method))r={ok:true,user,companies:[company],company};
  if(method==='agBootstrap')r={ok:true,user,groups:[group],units:[unit],visits:[],actions:[],cipa:[],directorReadOnly:role==='grupo',directorAvailable:role==='admin',manualAvailable:false,serverDate:'2026-12-29'};
  if(method==='agGroupRollup')r=rollup;
  if(method==='agUnitPortalData')r={ok:true,linked:true,user,companies:[{...company,agUnitId:unit.id}]};
  queueMicrotask(()=>success?.(r));}});
  // Prevent real requests: screenshot preview must be completely offline.
  window.fetch=()=>Promise.reject(Error('offline screenshot fixture'));
  const memory=new Map();
  Object.defineProperty(window,'sessionStorage',{value:{getItem:k=>memory.get(k)??null,setItem:(k,v)=>memory.set(k,String(v)),removeItem:k=>memory.delete(k),clear:()=>memory.clear()}});
  addEventListener('DOMContentLoaded',()=>{document.querySelector('#email').value=role+'@example.test';document.querySelector('#password').value='fixture-only';document.querySelector('#loginForm').requestSubmit();});
  })();`;
  const replaceOne=(s,a,b)=>{if(s.split(a).length!==2)throw Error('preview anchor '+a);return s.replace(a,()=>b);};
  const offline=replaceOne(html,'</head>',"<meta http-equiv=\"Content-Security-Policy\" content=\"default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; img-src data: blob:; font-src data:; connect-src 'none'; form-action 'none'; base-uri 'none'\"></head>");
  let rendered=replaceOne(offline,'<link rel="stylesheet" href="/panel-professional-v15.css">','<style>'+css+'</style>');
  rendered=replaceOne(rendered,'<script src="/auditar-transport.js"></script>','<script>'+mock+'</script>');
  rendered=replaceOne(rendered,'<script src="/cliente-original.js"></script>','<script>'+js.replaceAll('</script','<\\/script')+'</script>');
  fs.writeFileSync(path.join(out,role+'.html'),rendered);
  fs.writeFileSync(path.join(out,role+'-mobile.html'),`<!DOCTYPE html><html lang="pt-BR"><meta charset="utf-8"><title>Prévia mobile fictícia</title><style>body{display:grid;place-items:center;background:#e8edf3;margin:0;min-height:100vh}iframe{width:390px;height:844px;border:1px solid #b5c6d4;background:white;border-radius:12px}</style><iframe title="Painel em viewport de 390px" src="${role}.html"></iframe></html>`);
 }
}
go().catch(e=>{console.error(e);process.exitCode=1});
