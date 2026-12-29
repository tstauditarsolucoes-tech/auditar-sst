import {createAdminPublishedMedia} from './original-admin-published-media.mjs';
const ID=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const email=/^[^\s@]+@[^\s@]+\.[^\s@]+$/;
const adminMethods=new Map([['agDirectorList','list'],['agDirectorSave','save'],['agDirectorCancel','cancel']]);
const directorMethods=new Map([['agBootstrap','catalog'],['agUnitPortalData','unit'],['agGroupRollup','rollup']]);
const fail=(status,error)=>Object.assign(Error(error),{status});
export const isDirectorAdminMethod=m=>adminMethods.has(m);
export function createDirectorRuntime(transaction,binding=null){
 const invoke=(sub,mode,p)=>transaction(sub,async q=>(await q('SELECT auditar_sst.original_director_v1($1,$2::jsonb) AS result',[mode,JSON.stringify(p)])).rows[0]?.result);
 const optional=async(sub,mode,p)=>{try{return await invoke(sub,mode,p);}catch(e){if(['42883','42501'].includes(e?.code))return null;throw e;}};
 const admin=async(sub,method,args)=>{
  const mode=adminMethods.get(method);
  if(mode==='list'&&args.length===0)return invoke(sub,mode,{});
  if(mode==='cancel'&&args.length===1&&ID.test(args[0]??''))return invoke(sub,mode,{id:args[0]});
  if(mode==='save'&&args.length===1){
   const p=args[0];
   if(p&&typeof p==='object'&&!Array.isArray(p)&&Object.keys(p).sort().join(',')==='email,name,unitIds'&&typeof p.name==='string'&&p.name.length>=3&&p.name.length<=200&&typeof p.email==='string'&&p.email.length<=254&&email.test(p.email)&&Array.isArray(p.unitIds)&&p.unitIds.length>=1&&p.unitIds.length<=100&&p.unitIds.every(x=>typeof x==='string'&&ID.test(x))&&new Set(p.unitIds).size===p.unitIds.length)return invoke(sub,mode,{email:p.email.trim().toLowerCase(),name:p.name.trim(),unitIds:p.unitIds});
  }
  throw fail(400,'Confira os dados do acesso da diretoria.');
 };
 const mediaRead=async(sub,method,args)=>{
  const photo=method.startsWith('agPhotoEvidence'),list=method.endsWith('List'),legacy=method==='agGetPanelPdf',kind=photo?'photo':'pdf';
  const uid=args[0];
  if(typeof uid!=='string'||!ID.test(uid)||args.length!==(list?1:photo||legacy?2:3))throw fail(400,'Arquivo inválido.');
  let i=legacy?args[1]:args[1],u=args[2];
  if(photo&&!list){if(typeof i!=='string')throw fail(400,'Arquivo inválido.');const parts=i.split(':');if(parts.length!==2)throw fail(400,'Arquivo inválido.');[i,u]=parts;}
  if(!list&&(!ID.test(i??'')||!legacy&&!ID.test(u??'')))throw fail(400,'Arquivo inválido.');
  if(typeof binding?.get!=='function')throw fail(503,'Consulta de arquivo indisponível.');
  // Resolve the unit with the director's own scoped SQL, never the global catalog.
  const scope=async()=>{const r=await invoke(sub,'unit',{id:uid});const c=r?.companies?.[0];if(r?.linked!==true||!ID.test(c?.id??'')||c.agUnitId!==uid)throw fail(404,'Unidade indisponível.');return c.id;};
  const company=await scope();
  const service=createAdminPublishedMedia({binding,fail,scopedQuery:async(_q,co,k,x,y)=>{
   const r=await invoke(sub,x?'media_file':'media_list',{id:uid,kind:k,...(x?{inspectionId:x,fileId:y}:{})});
   if(r?.companyId!==co)throw fail(404,'Unidade indisponível.');return r;
  }});
  if(list){const r=await service.list(null,company,kind);return {...r,limited:true};}
  if(legacy){u=(await service.list(null,company,kind)).items.find(x=>x.inspectionId===i)?.fileId;if(!u)throw fail(404,'PDF indisponível.');}
  const first=await service.manifest(null,company,kind,i,u);
  return service.download(first,async()=>{if(await scope()!==company)throw fail(404,'Unidade indisponível.');return service.manifest(null,company,kind,i,u);});
 };
 const read=async(sub,method,args)=>{
  if(['agUnitPublishedPdfList','agUnitPublishedPdfFile','agGetPanelPdf','agPhotoEvidenceList','agPhotoEvidenceFile'].includes(method))return mediaRead(sub,method,args);
  const mode=directorMethods.get(method);
  if(mode==='catalog'&&args.length===0)return invoke(sub,mode,{});
  if(['unit','rollup'].includes(mode)&&args.length===1&&typeof args[0]==='string'&&ID.test(args[0]))return invoke(sub,mode,{id:args[0]});
  if(method==='agUnitCompanyLogo'&&args.length===1&&ID.test(args[0]??'')){await invoke(sub,'unit',{id:args[0]});return {ok:true,available:false};}
  // No client, ADM, staff, or manual media route.
  throw fail(mode?400:403,'Consulta indisponível para este perfil.');
 };
 return {profile:(sub,e)=>optional(sub,'profile',{email:e}),issue:(sub,h)=>invoke(sub,'issue',{hash:h}),resolve:h=>optional('','resolve',{hash:h}),revoke:h=>optional('','revoke',{hash:h}),admin,read};
}
