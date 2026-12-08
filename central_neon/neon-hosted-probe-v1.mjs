// Time-limited, fixed-purpose infrastructure probe; never returns user data.
import {createHash} from 'node:crypto';
const branch='br-noisy-mode-bess53yc';
const endpoint='https://br-noisy-mode-bess53yc.storage.c-9.us-east-2.aws.neon.tech';
const bucket='auditar-sst-homologacao';
const key='qa/infrastructure-probe-v1.txt';
const body=Buffer.from('AUDITAR SST - synthetic storage check v1\n','utf8');
const digest=createHash('sha256').update(body).digest('hex');
export function createHostedProbe({env,Pool,preflight,makeStorage,now=Date.now}){
 let attempt;
 return async function probe(request){
  const u=new URL(request.url);
  if(u.pathname!=='/api/qa/infrastructure')return null;
  const until=Number(env.SST_QA_PROBE_UNTIL_MS),t=now();
  if(env.NEON_BRANCH_ID!==branch||env.SST_ENVIRONMENT!=='homologacao'||env.SST_NATIVE_ENABLED!=='false'||env.SST_NEON_FUNCTIONS_ENABLED!=='false'||env.SST_QA_PROBE_ENABLED!=='true'||!Number.isSafeInteger(until)||until<=t||until-t>600000||u.search||request.method!=='GET')return {status:404,data:{ok:false,error:'not_found'}};
  if(!attempt)attempt=(async()=>{
   let db=false,storage=false;
   try{db=(await preflight({env,Pool})).ok===true;}catch{}
   if(db)try{
    if(env.AWS_ENDPOINT_URL_S3?.replace(/\/$/,'')!==endpoint||env.AWS_REGION!=='us-east-2'||!env.AWS_ACCESS_KEY_ID||!env.AWS_SECRET_ACCESS_KEY)throw Error('invalid storage configuration');
    const s=makeStorage({endpoint,region:'us-east-2',accessKeyId:env.AWS_ACCESS_KEY_ID,secretAccessKey:env.AWS_SECRET_ACCESS_KEY});
    try{
     // Conditional write prevents replacing any existing object, including a concurrent probe.
     try{await s.put({bucket,key,body,contentType:'text/plain',ifNoneMatch:'*'});}catch(e){if(e?.$metadata?.httpStatusCode!==412)throw e;}
     const returned=await s.get({bucket,key,maxBytes:body.length});
     storage=Buffer.isBuffer(returned)&&returned.length===body.length&&createHash('sha256').update(returned).digest('hex')===digest;
    }finally{await s.close?.();}
   }catch{}
   return {status:db&&storage?200:503,data:{ok:db&&storage,database:db,storage,syntheticOnly:true}};
  })();
  return await attempt;
 };
}
