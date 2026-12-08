import {parentPort,workerData} from 'node:worker_threads';
import {getDocument} from 'pdfjs-dist/legacy/build/pdf.mjs';
import {suggestFindings} from './external-report-suggestions.mjs';
let task;
try{
 const bytes=workerData;
 if(!(bytes instanceof Uint8Array)||bytes.length<16||bytes.length>2097152)throw Error('invalid document');
 // Text only; no URL, scripting, rendering, attachment execution or font downloads.
 task=getDocument({data:bytes,stopAtErrors:true,useSystemFonts:false,disableFontFace:true,isEvalSupported:false,enableXfa:false,useWorkerFetch:false,isOffscreenCanvasSupported:false,isImageDecoderSupported:false});
 const doc=await task.promise;
 if(doc.numPages>30)throw Error('page limit');
 const pages=[];let total=0;
 for(let i=1;i<=doc.numPages;i++){
  const page=await doc.getPage(i),content=await page.getTextContent();
  let text='';
  for(const item of content.items){
   if(typeof item.str!=='string')continue;
   text+=item.str+(item.hasEOL?'\n':' ');
   if(text.length>40000)throw Error('text limit');
  }
  total+=text.length;if(total>200000)throw Error('document text limit');
  pages.push({page:i,text});page.cleanup();
 }
 const result=suggestFindings(pages);
 // Destroy before return; do not leak extracted text outside recognized suggestions.
 await task.destroy();task=null;
 parentPort.postMessage({ok:true,...result,pageCount:pages.length});
}catch{
 try{await task?.destroy();}catch{}
 parentPort.postMessage({ok:false,error:'pdf_read_failed_or_limit'});
}
