import {Worker} from 'node:worker_threads';
// Bounded worker, not a security sandbox. Disabled unless explicitly configured.
export function createPdfSuggestions(){
 let busy=false;
 return async bytes=>{
  if(busy)throw Object.assign(Error('busy'),{code:'EXTRACTION_BUSY'});
  if(!(bytes instanceof Uint8Array)||bytes.length<16||bytes.length>2097152)throw Error('invalid size');
  busy=true;let worker,timer;
  try{
   worker=new Worker(new URL('./external-report-pdf-worker.mjs',import.meta.url),{workerData:Uint8Array.from(bytes),env:{},resourceLimits:{maxOldGenerationSizeMb:128,maxYoungGenerationSizeMb:32,stackSizeMb:4}});
   const r=await new Promise((resolve,reject)=>{
    timer=setTimeout(()=>reject(Error('extraction timeout')),18000);
    worker.once('message',resolve);worker.once('error',reject);worker.once('exit',()=>reject(Error('worker exited')));
   });
   if(r?.ok!==true||!Array.isArray(r.suggestions)||r.suggestions.length>100||r.requiresReview!==true)throw Error('PDF read failed');
   return r;
  }finally{clearTimeout(timer);if(worker)await worker.terminate();busy=false;}
 };
}
