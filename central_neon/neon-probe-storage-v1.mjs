import {S3Client,PutObjectCommand,GetObjectCommand} from '@aws-sdk/client-s3';
export function makeProbeStorage({endpoint,region,accessKeyId,secretAccessKey}){
 const client=new S3Client({endpoint,region,credentials:{accessKeyId,secretAccessKey},forcePathStyle:true,maxAttempts:1,requestChecksumCalculation:'WHEN_REQUIRED',responseChecksumValidation:'WHEN_REQUIRED'});
 return {
  async put({bucket,key,body,contentType,ifNoneMatch}){
   await client.send(new PutObjectCommand({Bucket:bucket,Key:key,Body:body,ContentType:contentType,IfNoneMatch:ifNoneMatch}),{abortSignal:AbortSignal.timeout(8000)});
  },
  async get({bucket,key,maxBytes}){
   const res=await client.send(new GetObjectCommand({Bucket:bucket,Key:key}),{abortSignal:AbortSignal.timeout(8000)});
   const chunks=[];let total=0;
   try{
    if(res.ContentLength!==maxBytes)throw Error('unexpected content length');
    for await(const c of res.Body){total+=c.length;if(total>maxBytes)throw Error('oversize object');chunks.push(Buffer.from(c));}
    return Buffer.concat(chunks,total);
   }finally{res.Body?.destroy?.();}
  },
  close(){client.destroy();}
 };
}
