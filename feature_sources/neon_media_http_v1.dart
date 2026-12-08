// Auditar SST: binary upload adapter for the proposed authenticated route.
// Use only after the matching server route is explicitly deployed.
import 'dart:convert';
import 'dart:io';
import 'neon_media_queue_v1.dart';
import 'neon_sync_transport_v1.dart';

class NeonMediaHttp {
 final String epoch;
 NeonMediaHttp(this.epoch){
  if(!RegExp(r'^[A-Za-z0-9_-]{16,100}$').hasMatch(epoch))throw const CentralSyncException('invalid_configuration');
 }
 Uri uploadUri(Uri origin,NeonMediaItem item){
  if(origin.scheme!='https'||origin.host.isEmpty||origin.userInfo.isNotEmpty||
    origin.hasQuery||origin.hasFragment||(origin.path.isNotEmpty&&origin.path!='/')){
   throw const CentralSyncException('invalid_configuration');
  }
  return origin.replace(pathSegments:['api','v1','companies',item.companyId,'media',
   item.kind,item.recordId,item.assetId],queryParameters:{'epoch':epoch});
 }
 Future<CentralResponse> upload(Uri origin,String token,NeonMediaItem item)async{
  final uri=uploadUri(origin,item);
  if(token.length>8192||!RegExp(r'^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$').hasMatch(token)){
   throw const CentralSyncException('authentication_required');
  }
  final client=HttpClient()..connectionTimeout=const Duration(seconds:10);
  try{
   return await (()async{
    final bytes=item.bytes;
    final request=await client.putUrl(uri);
    request.followRedirects=false;
    request.headers.set(HttpHeaders.authorizationHeader,'Bearer $token');
    request.headers.set(HttpHeaders.acceptHeader,'application/json');
    request.headers.set(HttpHeaders.contentTypeHeader,item.mime);
    request.headers.set('x-content-sha256',item.checksum);
    request.contentLength=bytes.length;
    request.add(bytes);
    final response=await request.close();
    if(response.statusCode!=200&&response.statusCode!=201)return CentralResponse(response.statusCode,'');
    final buffer=<int>[];
    await for(final chunk in response){
     if(buffer.length+chunk.length>65536)throw const CentralSyncException('invalid_media_ack');
     buffer.addAll(chunk);
    }
    return CentralResponse(response.statusCode,utf8.decode(buffer));
   })().timeout(const Duration(seconds:35));
  }finally{client.close(force:true);}
 }
}
