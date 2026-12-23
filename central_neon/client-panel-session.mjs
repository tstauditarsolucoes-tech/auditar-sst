// Browser transport: same origin, memory-only JWT, generation guards.
const UUID=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const JWT=/^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/;
export class ClientPanelSession{
 #token=null;#role=null;#epoch=0;#selection=0;#companies=new Map();#company=null;#followupSequence=0;#active=new Set();#fetch;#revoked;
 constructor(fetcher=(url,options)=>globalThis.fetch(url,options),onRevoked=()=>{}){this.#fetch=(url,options)=>fetcher(url,options);this.#revoked=onRevoked;}
 get signedIn(){return this.#token!==null;}
 get role(){return this.#role;}
 logout(){this.#epoch++;this.#selection++;this.#token=null;this.#role=null;this.#companies.clear();this.#company=null;this.#followupSequence++;for(const c of this.#active)c.abort();this.#active.clear();}
 async #call(path,{data,token=this.#token,protocol='client-panel-v1',scope='panel',photo=false,publishedKind=null,method=data?'POST':'GET'}={}){
  const epoch=this.#epoch,controller=new AbortController();this.#active.add(controller);
  const timer=setTimeout(()=>controller.abort(),25000);
  try{
   const headers={Accept:photo||publishedKind?'application/octet-stream':'application/json'};
   if(token)headers.Authorization='Bearer '+token;
   if(data)headers['Content-Type']='application/json';
   const prefix={company:'/api/v1/companies/',client:'/api/v1/panels/client/',panel:'/api/v1/panels/client/',admin:'/api/v1/panels/admin/',device:'/api/v1/device/',unified:'/api/v1/panels/'}[scope];
   if(!prefix)throw Error('Rota inválida.');
   const r=await this.#fetch(prefix+path,{method,headers,body:data?JSON.stringify(data):undefined,cache:'no-store',credentials:'omit',redirect:'error',signal:controller.signal});
   if(epoch!==this.#epoch)throw Error('Sessão encerrada.');
   if(r.status===401||r.status===403){this.logout();this.#revoked();throw Error('Acesso não autorizado. Confira suas credenciais ou permissões.');}
   if(r.status===429)throw Error('Muitas tentativas. Tente novamente mais tarde.');
   if(r.status===409&&scope==='admin')throw Error('O registro já foi alterado ou está indisponível. Atualize a lista.');
   if(!r.ok)throw Error('Central indisponível. Nenhum dado foi carregado.');
   const reader=r.body?.getReader();if(!reader)throw Error('Resposta inválida.');
   if(photo||publishedKind){
    const mime=r.headers.get('Content-Type');
    const allowed=photo?mime==='application/octet-stream':publishedKind==='pdf'?mime==='application/pdf':publishedKind==='photo'&&['image/jpeg','image/png','image/webp'].includes(mime);
    const max=photo?524288:3145728;
    const hash=r.headers.get('X-Content-SHA256'),len=r.headers.get('Content-Length');
    if(!allowed||!/^[a-f0-9]{64}$/.test(hash??'')||!/^\d+$/.test(len??'')||Number(len)<(photo?16:1)||Number(len)>max){await reader.cancel();reader.releaseLock();throw Error('Fotografia inválida.');}
    let size=0;const parts=[];
    try{while(true){const {done,value}=await reader.read();if(done)break;size+=value.byteLength;
     if(size>Number(len)){await reader.cancel();throw Error('Fotografia inválida.');}parts.push(value);
    }}finally{reader.releaseLock();}
    if(size!==Number(len))throw Error('Fotografia incompleta.');
    const bytes=new Uint8Array(size);let offset=0;for(const part of parts){bytes.set(part,offset);offset+=part.byteLength;}
    const starts=(...arr)=>arr.every((b,i)=>bytes[i]===b);
    const magic=photo||mime==='image/jpeg'?starts(255,216,255)&&bytes.at(-2)===255&&bytes.at(-1)===217:mime==='image/png'?starts(137,80,78,71,13,10,26,10):mime==='image/webp'?starts(82,73,70,70)&&bytes[8]===87&&bytes[9]===69&&bytes[10]===66&&bytes[11]===80:starts(37,80,68,70,45);
    if(!magic)throw Error('Arquivo inválido.');
    const digest=Array.from(new Uint8Array(await globalThis.crypto.subtle.digest('SHA-256',bytes)),b=>b.toString(16).padStart(2,'0')).join('');
    if(digest!==hash)throw Error('Integridade da fotografia não confirmada.');
    if(epoch!==this.#epoch)throw Error('Sessão encerrada.');
    return new Blob([bytes],{type:photo?'image/jpeg':mime});
   }
   const decoder=new TextDecoder('utf-8',{fatal:true});let size=0,text='';
   try{while(true){const {done,value}=await reader.read();if(done)break;size+=value.byteLength;
    if(size>8*1024*1024){await reader.cancel();throw Error('Resposta muito grande.');}text+=decoder.decode(value,{stream:true});}
    text+=decoder.decode();
   }finally{reader.releaseLock();}
   if(epoch!==this.#epoch)throw Error('Sessão encerrada.');
   const d=JSON.parse(text);if(d?.ok!==true||(protocol!==null&&d.protocol!==protocol))throw Error('Resposta inválida.');
   return d;
  }finally{clearTimeout(timer);this.#active.delete(controller);}
 }
 #catalog(d){
  if(d.profile?.role!=='cliente'||!Array.isArray(d.companies)||d.companies.length>200||d.companies.some(c=>!UUID.test(c?.id??'')||typeof c.name!=='string'))throw Error('Vínculos inválidos.');
  this.#companies=new Map(d.companies.map(c=>[c.id,c]));this.#selection++;this.#company=null;this.#followupSequence++;return d;
 }
 async login(email,password,unified=false){
  this.logout();const epoch=this.#epoch;
  const d=await this.#call('login',{data:{email,password},token:null,...(unified?{scope:'unified',protocol:null}:{})});
  if(epoch!==this.#epoch||typeof d.token!=='string'||d.token.length>8192||!JWT.test(d.token))throw Error('Sessão inválida.');
  if(unified&&d.protocol==='admin-panel-v1'){
   if(d.profile?.role!=='admin'||d.profile?.globalAdmin!==true||typeof d.profile.name!=='string')throw Error('Sessão inválida.');
   this.#role='admin';this.#token=d.token;
   return {ok:true,protocol:d.protocol,profile:d.profile,companies:[]};
  }
  if(d.protocol!=='client-panel-v1')throw Error('Sessão inválida.');
  this.#catalog(d);this.#role='cliente';this.#token=d.token;const {token:unused,...catalog}=d;return catalog;
 }
 #admin(){if(!this.signedIn||this.#role!=='admin')throw Error('Acesso administrativo não autorizado.');}
 async adminRead(path){
  this.#admin();
  if(!['overview','business','client-users','pending','archived','stats'].includes(path)&&!/^companies\/[0-9a-f-]{36}$/.test(path))throw Error('Consulta administrativa inválida.');
  const r=await this.#call(path,{scope:'admin',protocol:null});this.#admin();
  if(!r.data||typeof r.data!=='object')throw Error('Resposta administrativa inválida.');
  return r.data;
 }
 async #adminPages(path){
  this.#admin();const items=[];
  for(let offset=0;offset<=500;offset+=100){
   const r=await this.#call(path+'?limit=100&offset='+offset,{scope:'device',protocol:null});
   this.#admin();
   if(!Array.isArray(r.items)||r.items.length>100||r.items.some(x=>!UUID.test(x?.id??'')||typeof x.name!=='string'||typeof x.active!=='boolean'))throw Error('Lista administrativa inválida.');
   items.push(...r.items);
   if(items.length>500)throw Error('Lista excede o limite desta prévia.');
   if(r.items.length<100)return items;
  }
  throw Error('Lista excede o limite desta prévia.');
 }
 adminDirectory(){return this.#adminPages('admin/company-directory');}
 adminUsers(){return this.#adminPages('admin/users');}
 async adminSaveCompany(id,data){
  this.#admin();
  if(id!==null&&!UUID.test(id))throw Error('Empresa inválida.');
  const text=(s,n)=>s===null||typeof s==='string'&&s.trim()===s&&s.length>0&&s.length<=n;
  if(!data||typeof data.name!=='string'||!text(data.name,200)||!text(data.city,120)||!text(data.uf,2)||(data.cnpj!==null&&!/^\d{14}$/.test(data.cnpj))||(id===null&&!/^[A-Za-z0-9_-]{1,80}$/.test(data.legacyId??'')))throw Error('Confira os dados da empresa.');
  const {name,cnpj,city,uf,legacyId}=data;
  const r=await this.#call(id?'companies/'+id:'companies',{scope:'device',protocol:null,method:id?'PUT':'POST',data:{name,cnpj,city,uf,...(id===null?{legacyId}:{})}});
  this.#admin();
  if(!UUID.test(r.company?.id??'')||(id&&r.company.id!==id)||typeof r.company.name!=='string')throw Error('Cadastro não confirmado.');
  return r;
 }
 #adminEvidencePath(id,finding,correction,action){
  this.#admin();
  if(!UUID.test(id)||!UUID.test(finding)||correction!==undefined&&(!UUID.test(correction)||!['before','after','review'].includes(action)))throw Error('Evidência inválida.');
  return 'companies/'+id+'/findings/'+finding+'/correction-evidence'+(correction===undefined?'':'/'+correction+'/'+action);
 }
 async adminCorrectionList(id,finding){
  const r=await this.#call(this.#adminEvidencePath(id,finding),{scope:'admin',protocol:null});
  this.#admin();
  if(r.companyId!==id||r.findingId!==finding||!Array.isArray(r.items)||r.items.length>30||r.items.some(x=>!UUID.test(x?.id??'')||!Array.isArray(x.photos)||x.photos.length>2||new Set(x.photos.map(p=>p.kind)).size!==x.photos.length||x.photos.some(p=>!['before','after'].includes(p?.kind))))throw Error('Evidências inválidas.');
  return r.items;
 }
 async adminCorrectionPhoto(id,finding,correction,kind){
  if(!['before','after'].includes(kind))throw Error('Foto inválida.');
  const blob=await this.#call(this.#adminEvidencePath(id,finding,correction,kind),{scope:'admin',photo:true,protocol:null});
  this.#admin();return blob;
 }
 async adminReviewCorrection(id,finding,correction,p){
  const path=this.#adminEvidencePath(id,finding,correction,'review');
  if(!p||!UUID.test(p.operationId??'')||!['approved','rejected'].includes(p.decision)||typeof p.reason!=='string'||p.reason.length>4000||p.decision==='rejected'&&!p.reason.trim()||p.confirmed!==true)throw Error('Confira a decisão e a confirmação.');
  const r=await this.#call(path,{scope:'admin',protocol:null,data:{operationId:p.operationId,decision:p.decision,reason:p.reason,confirmed:true}});
  this.#admin();
  if(r.companyId!==id||r.findingId!==finding||r.correctionId!==correction||r.decision!==p.decision||r.findingStatus!==(p.decision==='approved'?'resolved':'open'))throw Error('Validação não confirmada. Atualize a lista antes de repetir.');
  return r;
 }
 async adminArchivePanel(id,archived,reason=''){
  this.#admin();
  if(!UUID.test(id)||typeof archived!=='boolean'||typeof reason!=='string'||reason.length>1000||/[\x00-\x1f\x7f]/.test(reason))throw Error('Confira o painel e o motivo.');
  const r=await this.#call('companies/'+id+'/archive',{scope:'admin',protocol:null,method:'PUT',data:{archived,reason:reason.trim()}});
  this.#admin();
  if(r.companyId!==id||r.archived!==archived||typeof r.changed!=='boolean')throw Error('Alteração não confirmada.');
  return r;
 }
 async adminSaveClientPermissions(id,permissions){
  this.#admin();
  const keys=['indicadores','naoConformidades','acoesCorretivas','relatorios','enviarEvidencia','tratativas'];
  if(!UUID.test(id)||!permissions||Object.keys(permissions).length!==keys.length||!keys.every(k=>typeof permissions[k]==='boolean'))throw Error('Permissões inválidas.');
  const r=await this.#call('client-users/'+id+'/permissions',{scope:'admin',protocol:null,method:'PUT',data:permissions});
  this.#admin();
  if(r.id!==id||!keys.every(k=>r.clientPermissions?.[k]===permissions[k]))throw Error('Alteração não confirmada.');
  return r;
 }
 async adminTechnician(id,data){
  this.#admin();
  if(!UUID.test(id))throw Error('Usuário inválido.');
  const opts={scope:'device',protocol:null};
  if(data!==undefined){
   if(!data||typeof data.name!=='string'||typeof data.active!=='boolean'||!Array.isArray(data.companyIds)||data.companyIds.length<1||data.companyIds.length>100||!data.companyIds.every(c=>UUID.test(c))||new Set(data.companyIds).size!==data.companyIds.length)throw Error('Confira o cadastro.');
   Object.assign(opts,{method:'PUT',data:{name:data.name,active:data.active,companyIds:data.companyIds}});
  }
  const r=await this.#call('admin/technicians/'+id,opts);this.#admin();
  if(r.id!==id||((data!==undefined||r.editable===true)&&(r.role!=='tecnico'||typeof r.name!=='string'||typeof r.active!=='boolean'||!Array.isArray(r.companyIds)||!r.companyIds.every(c=>UUID.test(c)))))throw Error('Cadastro não confirmado.');
  return r;
 }
 async catalog(){
  if(!this.signedIn)throw Error('Entre novamente.');
  return this.#catalog(await this.#call('companies'));
 }
 async company(id){
  if(!this.signedIn||!UUID.test(id)||!this.#companies.has(id))throw Error('Empresa não autorizada.');
  const selected=++this.#selection;this.#company=null;this.#followupSequence++;
  const d=await this.#call('companies/'+id);
  if(selected!==this.#selection||!this.#companies.has(id))throw Error('Seleção alterada.');
  if(d.company?.id!==id||d.source!=='published_only'||!d.company.permissions)throw Error('Empresa inválida.');
  this.#company={id,permissions:{...d.company.permissions}};return d.company;
 }
 #scope(id,...permissions){
  if(!this.signedIn||!UUID.test(id)||!this.#companies.has(id)||this.#company?.id!==id||permissions.some(k=>this.#company.permissions[k]!==true))throw Error('Acesso não autorizado.');
  return this.#selection;
 }
 #check(id,selected){
  if(selected!==this.#selection||!this.signedIn||this.#company?.id!==id||!this.#companies.has(id))throw Error('Seleção alterada.');
 }
 async followup(id,filters={}){
  const selected=this.#scope(id,'naoConformidades'),seq=++this.#followupSequence;
  const q=new URLSearchParams(),keys=['from','to','site','classification','status','source','limit','offset'];
  for(const [k,v] of Object.entries(filters)){
   if(!keys.includes(k)||!['string','number'].includes(typeof v))throw Error('Filtro inválido.');
   if(v===''||v===null)continue;
   if(String(v).length>(k==='site'?500:80))throw Error('Filtro inválido.');
   q.set(k,String(v));
  }
  const d=await this.#call(id+'/followup?'+q.toString(),{scope:'company',protocol:'company-followup-v1'});
  this.#check(id,selected);
  if(seq!==this.#followupSequence)throw Error('Filtro alterado.');
  if(d.companyId!==id||!Array.isArray(d.items)||d.items.length>200||!Number.isSafeInteger(d.total)||d.total<0||d.items.some(x=>!UUID.test(x?.id??'')||typeof x.title!=='string'))throw Error('Acompanhamento inválido.');
  if(this.#company.permissions.indicadores!==true)d.summary=null;
  return d;
 }
 async action(id,finding){
  const selected=this.#scope(id,'naoConformidades','acoesCorretivas');
  if(!UUID.test(finding))throw Error('Ocorrência inválida.');
  const d=await this.#call(id+'/findings/'+finding+'/action',{scope:'company',protocol:null});
  this.#check(id,selected);
  if(d.companyId!==id||d.findingId!==finding||d.canEdit!==false||!Array.isArray(d.history)||d.history.length>30)throw Error('Plano inválido.');
  return d;
 }
 async emailPreferences(id,data){
  const selected=this.#scope(id,'tratativas');
  const flags=['enabled','correcoes','apoio','respostas','validacoes'];
  const valid=d=>d&&flags.every(k=>typeof d[k]==='boolean')&&!d.correcoes&&!d.apoio;
  if(data!==undefined&&(!valid(data)||Object.keys(data).length!==flags.length))throw Error('Preferências inválidas.');
  const r=await this.#call(id+'/notifications/preferences',{scope:'company',protocol:null,data});
  this.#check(id,selected);
  if(r.data?.ok!==true||!valid(r.data)||typeof r.data.email!=='string'||r.data.deliveryConfigured!==false)throw Error('Preferências indisponíveis.');
  return r.data;
 }
 async topics(id){
  const selected=this.#scope(id,'tratativas');
  const r=await this.#call(id+'/treatments/topics',{scope:'company',protocol:null});
  this.#check(id,selected);
  const d=r.data;
  if(d?.ok!==true||!Array.isArray(d.topics)||d.topics.length>251||d.topics.some(t=>typeof t?.title!=='string'||(t.id!=='GERAL'&&(!UUID.test(t.id)||this.#company.permissions.naoConformidades!==true))))throw Error('Assuntos inválidos.');
  return d;
 }
 async timeline(id,topic){
  const selected=this.#scope(id,'tratativas',...(topic==='GERAL'?[]:['naoConformidades']));
  if(topic!=='GERAL'&&!UUID.test(topic))throw Error('Ocorrência inválida.');
  const r=await this.#call(id+'/treatments/'+topic+'/events',{scope:'company',protocol:null});
  this.#check(id,selected);
  const d=r.data;
  if(d?.ok!==true||d.companyId!==id||d.topicId!==topic||!Array.isArray(d.events)||d.events.length>150)throw Error('Histórico inválido.');
  return d;
 }
 async sendTreatment(id,topic,{type='mensagem',message,requestId,dueDate}={}){
  const selected=this.#scope(id,'tratativas',...(topic==='GERAL'?[]:['naoConformidades']));
  if(topic!=='GERAL'&&!UUID.test(topic))throw Error('Ocorrência inválida.');
  if(!['mensagem','esclarecimento','proposta_prazo','pedido_apoio','informar_correcao'].includes(type)||typeof message!=='string'||!message.trim()||message.length>1600||typeof requestId!=='string'||!/^[A-Za-z0-9_-]{8,100}$/.test(requestId)||(type==='pedido_apoio'&&topic!=='GERAL')||(type==='informar_correcao'&&topic==='GERAL')||(dueDate!==undefined&&(type!=='proposta_prazo'||typeof dueDate!=='string'||!/^\d{4}-\d{2}-\d{2}$/.test(dueDate))))throw Error('Mensagem inválida.');
  const r=await this.#call(id+'/treatments/'+topic+'/events',{scope:'company',protocol:null,data:{type,message,requestId,...(dueDate===undefined?{}:{dueDate})}});
  this.#check(id,selected);
  if(r.data?.ok!==true||r.data.id!=='treat_'+requestId)throw Error('Envio não confirmado. Confira o histórico antes de repetir.');
  return r.data;
 }
 async correctionList(id,finding){
  const selected=this.#scope(id,'naoConformidades','enviarEvidencia');
  if(!UUID.test(finding))throw Error('Ocorrência inválida.');
  const d=await this.#call(id+'/findings/'+finding+'/correction-evidence',{scope:'company',protocol:null});
  this.#check(id,selected);
  if(d.companyId!==id||d.findingId!==finding||!Array.isArray(d.items)||d.items.length>30||d.items.some(x=>!UUID.test(x?.id??'')||!Array.isArray(x.photos)||x.photos.length>2||x.photos.some(p=>!['before','after'].includes(p?.kind))))throw Error('Evidências inválidas.');
  return d.items;
 }
 async submitTextCorrection(id,finding,{operationId,description}){
  const selected=this.#scope(id,'naoConformidades','enviarEvidencia');
  if(!UUID.test(finding)||!UUID.test(operationId)||typeof description!=='string'||!description.trim()||description.length>1000)throw Error('Descrição inválida.');
  const r=await this.#call(id+'/findings/'+finding+'/corrections',{scope:'company',protocol:null,data:{operationId,description}});
  this.#check(id,selected);
  if(!UUID.test(r.data?.correction_id)||r.data.finding_status!=='awaiting_validation')throw Error('Envio não confirmado. Consulte o histórico.');
  return r.data.correction_id;
 }
 async submitCorrection(id,finding,{operationId,description,after,before,confirmed,reviewedForPrivacy}={}){
  const selected=this.#scope(id,'naoConformidades','enviarEvidencia');
  const validPhoto=s=>typeof s==='string'&&s.length>=24&&s.length<=699052&&/^[A-Za-z0-9+/]+={0,2}$/.test(s);
  if(!UUID.test(finding)||!UUID.test(operationId??'')||typeof description!=='string'||!description.trim()||description.length>4000||!validPhoto(after)||(before!==undefined&&(!validPhoto(before)||before===after))||confirmed!==true||reviewedForPrivacy!==true)throw Error('Confira a descrição, as fotografias e a confirmação de privacidade.');
  const d=await this.#call(id+'/findings/'+finding+'/correction-evidence',{scope:'company',protocol:null,data:{operationId,description,after,...(before===undefined?{}:{before}),confirmed,reviewedForPrivacy}});
  this.#check(id,selected);
  if(d.companyId!==id||d.findingId!==finding||!UUID.test(d.correctionId??'')||d.submissionStatus!=='submitted')throw Error('Envio não confirmado. Consulte o histórico antes de repetir.');
  return d;
 }
 // The UI owns the returned Blob; revoke any object URL on selection change/logout.
 async correctionPhoto(id,finding,correction,kind){
  const selected=this.#scope(id,'naoConformidades','enviarEvidencia');
  if(!UUID.test(finding)||!UUID.test(correction)||!['before','after'].includes(kind))throw Error('Evidência inválida.');
  const blob=await this.#call(id+'/findings/'+finding+'/correction-evidence/'+correction+'/'+kind,{scope:'company',photo:true});
  this.#check(id,selected);return blob;
 }
 async portalMediaList(id,inspection){
  const selected=this.#scope(id,'relatorios');
  if(!UUID.test(inspection))throw Error('Inspeção inválida.');
  const r=await this.#call(id+'/published-inspections/'+inspection+'/media',{scope:'company',protocol:null});
  this.#check(id,selected);
  if(!Array.isArray(r.items)||r.items.length>100||r.items.some(x=>!UUID.test(x?.assetId??'')||!['photo','pdf'].includes(x.kind)||!(x.kind==='pdf'?['application/pdf']:['image/jpeg','image/png','image/webp']).includes(x.mime)||!Number.isSafeInteger(x.size)||x.size<1||x.size>3145728||!/^[a-f0-9]{64}$/.test(x.sha256??'')))throw Error('Arquivos publicados inválidos.');
  return r.items;
 }
 async portalMediaFile(id,inspection,kind,asset){
  const selected=this.#scope(id,'relatorios');
  if(!UUID.test(inspection)||!UUID.test(asset)||!['photo','pdf'].includes(kind))throw Error('Arquivo inválido.');
  const blob=await this.#call(id+'/published-inspections/'+inspection+'/media/'+kind+'/'+asset,{scope:'company',publishedKind:kind});
  this.#check(id,selected);return blob;
 }
 async externalPhoto(id,finding,asset){
  const selected=this.#scope(id,'naoConformidades');
  if(!UUID.test(finding)||!UUID.test(asset))throw Error('Evidência inválida.');
  const blob=await this.#call(id+'/findings/'+finding+'/external-photos/'+asset,{scope:'company',photo:true});
  this.#check(id,selected);return blob;
 }
 async photoList(id,finding){
  const selected=this.#scope(id,'naoConformidades');
  if(!UUID.test(finding))throw Error('Ocorrência inválida.');
  const r=await this.#call(id+'/findings/'+finding+'/external-photos',{scope:'company',protocol:null});
  this.#check(id,selected);
  if(r.findingId!==finding||r.canManage!==false||!Array.isArray(r.items)||r.items.length>5||r.items.some(x=>!UUID.test(x?.assetId??'')||x.shared!==true))throw Error('Evidências inválidas.');
  return r.items;
 }
}

export const permitted=(company,key)=>company?.permissions?.[key]===true;
export function filterFindings(company,{search='',status='',priority=''}={}){
 if(!permitted(company,'naoConformidades')||!Array.isArray(company.findings))return [];
 const norm=x=>String(x??'').normalize('NFD').replace(/[\u0300-\u036f]/g,'').toLocaleLowerCase('pt-BR');
 const q=norm(search.trim());
 return company.findings.filter(f=>['open','awaiting_validation','resolved'].includes(f.status)&&(!status||f.status===status)&&(!priority||f.priority===priority)&&(!q||norm([f.title,f.site,f.description,f.recommendation].join(' ')).includes(q)));
}
