// Auditar SST: binary upload adapter for the proposed authenticated route.
// Use only after the matching server route is explicitly deployed.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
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

 Future<Uint8List> downloadInspectionSignature(Uri origin,String token,{
  required String companyId,required String recordId,required String assetId,
  required String mime,required String checksum,required int size,
 })=>_downloadImage(origin,token,companyId:companyId,recordId:recordId,assetId:assetId,
  mime:mime,checksum:checksum,size:size,kind:'signature');

 // Retrieve one verified Ronda manifest entry. Caller selects a private
 // local destination only after integrity and session validation.
 Future<Uint8List> downloadRondaPhoto(Uri origin,String token,{
  required String companyId,required String recordId,required String assetId,
  required String mime,required String checksum,required int size,
 })=>_downloadImage(origin,token,companyId:companyId,recordId:recordId,assetId:assetId,
  mime:mime,checksum:checksum,size:size,kind:'photo');
 Future<Uint8List> _downloadImage(Uri origin,String token,{
  required String companyId,required String recordId,required String assetId,
  required String mime,required String checksum,required int size,required String kind,
 })async{
  final uuid=RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$');
  if(origin.scheme!='https'||origin.host.isEmpty||origin.userInfo.isNotEmpty||
   origin.hasQuery||origin.hasFragment||(origin.path.isNotEmpty&&origin.path!='/')||
   !uuid.hasMatch(companyId)||!uuid.hasMatch(assetId)||
   !(kind=='photo'?uuid.hasMatch(recordId):kind=='signature'&&RegExp(r'^[A-Za-z0-9_-]{1,120}$').hasMatch(recordId)&&!recordId.startsWith('ronda-'))||
   !const ['image/jpeg','image/png'].contains(mime)||
   !RegExp(r'^[0-9a-f]{64}$').hasMatch(checksum)||size<4||size>maxMediaBytes){
   throw const CentralSyncException('invalid_scope');
  }
  if(token.length>8192||!RegExp(r'^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$').hasMatch(token)){
   throw const CentralSyncException('authentication_required');
  }
  final uri=origin.replace(pathSegments:['api','v1','companies',companyId,'media',kind,kind=='photo'?'ronda-'+recordId:recordId,assetId],queryParameters:{'epoch':epoch});
  final client=HttpClient()..connectionTimeout=const Duration(seconds:10);
  try{
   return await (()async{
    final req=await client.getUrl(uri);
    req.followRedirects=false;
    req.headers.set(HttpHeaders.authorizationHeader,'Bearer $token');
    req.headers.set(HttpHeaders.acceptHeader,mime);
    final res=await req.close();
    if(res.statusCode!=200)throw CentralSyncException(switch(res.statusCode){401=>'authentication_required',403=>'forbidden',404=>'asset_not_found',_=>'media_download_failed'});
    if(res.headers.contentType?.mimeType!=mime||res.contentLength!=size||
      res.headers.value('x-content-sha256')!=checksum)throw const CentralSyncException('media_integrity_error');
    final bytes=BytesBuilder(copy:false);
    await for(final chunk in res){
     if(bytes.length+chunk.length>size)throw const CentralSyncException('media_integrity_error');
     bytes.add(chunk);
    }
    final result=bytes.takeBytes();
    if(result.length!=size||sha256.convert(result).toString()!=checksum)throw const CentralSyncException('media_integrity_error');
    if(mime=='image/jpeg'&&(result.length<4||result[0]!=255||result[1]!=216||result[2]!=255||result[result.length-2]!=255||result.last!=217))throw const CentralSyncException('invalid_media');
    if(mime=='image/png'&&(result.length<8||![137,80,78,71,13,10,26,10].asMap().entries.every((e)=>result[e.key]==e.value)))throw const CentralSyncException('invalid_media');
    return result;
   })().timeout(const Duration(seconds:35));
  }finally{client.close(force:true);}
 }
}
