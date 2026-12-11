// Fixed synthetic infrastructure diagnostic. No arbitrary inputs, identity or data access.
import {Buffer} from 'node:buffer';
import {createHash} from 'node:crypto';
import {createR2BridgeStorage} from './cloudflare-r2-media-v1.mjs';
const bucket='auditar-sst-homologacao';
const company='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',base='companies/'+company+'/inspections/qa-synthetic-r2/';
const png=Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+a3ioAAAAASUVORK5CYII=','base64');
const jpg=Buffer.from('/9j/4AAQSkZJRgABAQAAAQABAAD/2wBDAAgGBgcGBQgHBwcJCQgKDBQNDAsLDBkSEw8UHRofHh0aHBwgJC4nICIsIxwcKDcpLDAxNDQ0Hyc5PTgyPC4zNDL/2wBDAQkJCQwLDBgNDRgyIRwhMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjL/wAARCAABAAEDASIAAhEBAxEB/8QAFAABAAAAAAAAAAAAAAAAAAAAAP/EABQQAQAAAAAAAAAAAAAAAAAAAAD/xAAUAQEAAAAAAAAAAAAAAAAAAAAA/8QAFBEBAAAAAAAAAAAAAAAAAAAAAP/aAAwDAQACEQMRAD8AAA//2Q==','base64');
function minimalPdf(){
 const objects=['<< /Type /Catalog /Pages 2 0 R >>','<< /Type /Pages /Kids [3 0 R] /Count 1 >>','<< /Type /Page /Parent 2 0 R /MediaBox [0 0 72 72] /Contents 4 0 R >>','<< /Length 0 >>\nstream\nendstream'];
 let data='%PDF-1.4\n';const offsets=[0];
 for(const [i,object] of objects.entries()){offsets.push(Buffer.byteLength(data));data+=(i+1)+' 0 obj\n'+object+'\nendobj\n';}
 const xref=Buffer.byteLength(data);
 data+='xref\n0 5\n0000000000 65535 f \n'+offsets.slice(1).map(n=>String(n).padStart(10,'0')+' 00000 n \n').join('')+'trailer\n<< /Size 5 /Root 1 0 R >>\nstartxref\n'+xref+'\n%%EOF\n';
 return Buffer.from(data);
}
const fixtures=[
 {kind:'pdf',id:'cccccccc-cccc-4ccc-8ccc-cccccccccccc',body:minimalPdf(),contentType:'application/pdf'},
 {kind:'photo',id:'dddddddd-dddd-4ddd-8ddd-dddddddddddd',body:png,contentType:'image/png'},
 {kind:'signature',id:'eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee',body:png,contentType:'image/png'},
 {prefix:'ronda/ronda-ffffffff-ffff-4fff-8fff-ffffffffffff/photo/11111111-1111-4111-8111-111111111111/',body:png,contentType:'image/png'},
 {prefix:'external-reports/22222222-2222-4222-8222-222222222222/',suffix:'.pdf',body:minimalPdf(),contentType:'application/pdf'},
 {prefix:'findings/33333333-3333-4333-8333-333333333333/external-photos/44444444-4444-4444-8444-444444444444/',suffix:'.jpg',body:jpg,contentType:'image/jpeg'},
 {prefix:'findings/33333333-3333-4333-8333-333333333333/corrections/55555555-5555-4555-8555-555555555555/before/',suffix:'.jpg',body:jpg,contentType:'image/jpeg'},
 {prefix:'findings/33333333-3333-4333-8333-333333333333/corrections/55555555-5555-4555-8555-555555555555/after/',suffix:'.jpg',body:jpg,contentType:'image/jpeg'}
];
const headers={'Cache-Control':'no-store','X-Robots-Tag':'noindex, nofollow','X-Content-Type-Options':'nosniff'};
const reply=(status,data)=>Response.json(data,{status,headers});
export default {async fetch(request,env){
 const u=new URL(request.url);
 if(request.method!=='GET'||u.pathname!=='/api/qa/r2-binding'||u.search)return reply(404,{ok:false});
 const expires=Number(env.SST_QA_EXPIRES);
 if(!Number.isSafeInteger(expires)||expires<=Date.now()||env.SST_QA_ENABLED!=='true')return reply(410,{ok:false});
 try{
  const storage=createR2BridgeStorage(env.SST_MEDIA);
  for(const {kind,id,prefix,suffix='',body,contentType} of fixtures){
   const hash=createHash('sha256').update(body).digest('hex'),key=prefix?'companies/'+company+'/'+prefix+hash+suffix:base+kind+'/'+id+'/'+hash;
   const req={bucket,key,body,contentType,ifNoneMatch:'*'};
   try{await storage.put(req);}catch(e){if(e?.$metadata?.httpStatusCode!==412)throw e;}
   let blocked=false;
   try{await storage.put(req);}catch(e){blocked=e?.$metadata?.httpStatusCode===412;}
   const read=await storage.get({bucket,key,maxBytes:body.length,expectedContentType:contentType});
   if(!blocked||!read.equals(body))throw Error('failed integrity');
  }
  return reply(200,{ok:true,syntheticOnly:true,r2Binding:true,immutable:true,integrity:true,ronda:true,externalPdf:true,externalPhoto:true,beforeAfter:true,fixtures:fixtures.length});
 }catch{return reply(503,{ok:false,syntheticOnly:true});}
}};
