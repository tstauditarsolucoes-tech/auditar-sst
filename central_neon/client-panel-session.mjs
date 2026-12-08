// Browser transport: same origin, memory-only JWT, generation guards.
const UUID=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const JWT=/^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/;
export class ClientPanelSession{
 #token=null;#epoch=0;#selection=0;#companies=new Set();#active=new Set();#fetch;#revoked;
 constructor(fetcher=fetch,onRevoked=()=>{}){this.#fetch=fetcher;this.#revoked=onRevoked;}
 get signedIn(){return this.#token!==null;}
 logout(){this.#epoch++;this.#selection++;this.#token=null;this.#companies.clear();for(const c of this.#active)c.abort();this.#active.clear();}
 async #call(path,{data,token=this.#token}={}){
  const epoch=this.#epoch,controller=new AbortController();this.#active.add(controller);
  const timer=setTimeout(()=>controller.abort(),25000);
  try{
   const headers={Accept:'application/json'};
   if(token)headers.Authorization='Bearer '+token;
   if(data)headers['Content-Type']='application/json';
   const r=await this.#fetch('/api/v1/panels/client/'+path,{method:data?'POST':'GET',headers,body:data?JSON.stringify(data):undefined,cache:'no-store',credentials:'omit',redirect:'error',signal:controller.signal});
   if(epoch!==this.#epoch)throw Error('Sessão encerrada.');
   if(r.status===401||r.status===403){this.logout();this.#revoked();throw Error('Acesso não autorizado. Confira suas credenciais ou permissões.');}
   if(r.status===429)throw Error('Muitas tentativas. Tente novamente mais tarde.');
   if(!r.ok)throw Error('Central indisponível. Nenhum dado foi carregado.');
   const reader=r.body?.getReader();if(!reader)throw Error('Resposta inválida.');
   const decoder=new TextDecoder('utf-8',{fatal:true});let size=0,text='';
   try{while(true){const {done,value}=await reader.read();if(done)break;size+=value.byteLength;
    if(size>8*1024*1024){await reader.cancel();throw Error('Resposta muito grande.');}text+=decoder.decode(value,{stream:true});}
    text+=decoder.decode();
   }finally{reader.releaseLock();}
   if(epoch!==this.#epoch)throw Error('Sessão encerrada.');
   const d=JSON.parse(text);if(d?.ok!==true||d.protocol!=='client-panel-v1')throw Error('Resposta inválida.');
   return d;
  }finally{clearTimeout(timer);this.#active.delete(controller);}
 }
 #catalog(d){
  if(d.profile?.role!=='cliente'||!Array.isArray(d.companies)||d.companies.length>200||d.companies.some(c=>!UUID.test(c?.id??'')||typeof c.name!=='string'))throw Error('Vínculos inválidos.');
  this.#companies=new Set(d.companies.map(c=>c.id));return d;
 }
 async login(email,password){
  this.logout();const epoch=this.#epoch;
  const d=await this.#call('login',{data:{email,password},token:null});
  if(epoch!==this.#epoch||typeof d.token!=='string'||d.token.length>8192||!JWT.test(d.token))throw Error('Sessão inválida.');
  this.#catalog(d);this.#token=d.token;const {token:unused,...catalog}=d;return catalog;
 }
 async catalog(){
  if(!this.signedIn)throw Error('Entre novamente.');
  return this.#catalog(await this.#call('companies'));
 }
 async company(id){
  if(!this.signedIn||!UUID.test(id)||!this.#companies.has(id))throw Error('Empresa não autorizada.');
  const selected=++this.#selection;
  const d=await this.#call('companies/'+id);
  if(selected!==this.#selection||!this.#companies.has(id))throw Error('Seleção alterada.');
  if(d.company?.id!==id||d.source!=='published_only'||!d.company.permissions)throw Error('Empresa inválida.');
  return d.company;
 }
}
export const permitted=(company,key)=>company?.permissions?.[key]===true;
export function filterFindings(company,{search='',status='',priority=''}={}){
 if(!permitted(company,'naoConformidades')||!Array.isArray(company.findings))return [];
 const norm=x=>String(x??'').normalize('NFD').replace(/[\u0300-\u036f]/g,'').toLocaleLowerCase('pt-BR');
 const q=norm(search.trim());
 return company.findings.filter(f=>['open','awaiting_validation','resolved'].includes(f.status)&&(!status||f.status===status)&&(!priority||f.priority===priority)&&(!q||norm([f.title,f.site,f.description,f.recommendation].join(' ')).includes(q)));
}
