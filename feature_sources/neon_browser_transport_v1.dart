// Browser transport for the existing Auditar SST session and sync contracts.
// Serve the operational Flutter Web build and the authenticated API on the
// same HTTPS origin. No shared key or token persisted in the browser.
import 'dart:convert';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:http/browser_client.dart';
import 'neon_device_auth_v1.dart';
import 'neon_sync_transport_v1.dart';

Never _fail(String code)=>throw CentralSyncException(code);
class NeonBrowserTransport {
  final Uri origin;
  final http.Client Function() _client;
  NeonBrowserTransport({required Uri documentUri,required http.Client Function() client})
      : origin=Uri.parse(documentUri.origin),_client=client {
    if(documentUri.scheme!='https'||documentUri.host.isEmpty||
       documentUri.userInfo.isNotEmpty)_fail('invalid_configuration');
  }
  factory NeonBrowserTransport.currentPage()=>NeonBrowserTransport(
    documentUri:Uri.base,client:()=>BrowserClient()..withCredentials=false);
  void _guard(String method,Uri uri,String? token,String? body){
    if(uri.scheme!='https'||uri.origin!=origin.origin||uri.userInfo.isNotEmpty||
       uri.hasFragment||!uri.path.startsWith('/api/v1/')||
       !const ['GET','POST'].contains(method)||
       (method=='GET'&&body!=null))_fail('invalid_request');
    if(token==null&&(method!='POST'||uri.path!='/api/v1/auth/device-login'))_fail('authentication_required');
    if(token!=null&&(token.length>8192||!RegExp(r'^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$').hasMatch(token)))_fail('authentication_required');
    if(uri.queryParameters.keys.any((k)=>RegExp(r'token|key|password|credential|authorization',caseSensitive:false).hasMatch(k)))_fail('invalid_request');
    if(body!=null&&utf8.encode(body).length>18050000)_fail('invalid_request');
  }
  Future<({int status,Map<String,String> headers,Uint8List bytes})> _exchange(
    String method,Uri uri,String? token,String? body,{required int limit,required Duration timeout,required String accept,Uint8List? uploadBytes,String? uploadMime,String? uploadChecksum})async{
    if(uploadBytes==null){_guard(method,uri,token,body);}
    else{
      _guard('GET',uri,token,null);
      if(method!='PUT'||body!=null||token==null||!_rondaPath.hasMatch(uri.path)||uploadBytes.length<4||uploadBytes.length>3145728||!const ['image/jpeg','image/png'].contains(uploadMime)||sha256.convert(uploadBytes).toString()!=uploadChecksum)_fail('invalid_request');
    }
    final client=_client();
    try{return await (()async{
      final req=http.Request(method,uri)..followRedirects=false;
      req.headers['Accept']=accept;
      if(token!=null)req.headers['Authorization']='Bearer $token';
      if(body!=null){req.headers['Content-Type']='application/json';req.bodyBytes=utf8.encode(body);}
      if(uploadBytes!=null){req.headers['Content-Type']=uploadMime!;req.headers['X-Content-SHA256']=uploadChecksum!;req.bodyBytes=uploadBytes;}
      final res=await client.send(req);
      if(res.statusCode!=200&&(uploadBytes==null||res.statusCode!=201))return (status:res.statusCode,headers:res.headers,bytes:Uint8List(0));
      final declared=res.headers['content-length'];
      if(declared!=null&&(int.tryParse(declared)==null||int.parse(declared)>limit||int.parse(declared)<0))_fail('response_too_large');
      final buffer=BytesBuilder(copy:false);
      await for(final part in res.stream){
        if(buffer.length+part.length>limit)_fail('response_too_large');
        buffer.add(part);
      }
      return (status:res.statusCode,headers:res.headers,bytes:buffer.takeBytes());
    })().timeout(timeout);}
    on CentralSyncException{rethrow;}
    catch(_){_fail('connection_unavailable');}
    finally{client.close();}
  }
  Future<CentralResponse> _json(String method,Uri uri,String? token,String? body,{required int limit,required Duration timeout})async{
    final r=await _exchange(method,uri,token,body,limit:limit,timeout:timeout,accept:'application/json');
    if(r.status==200&&r.headers['content-type']?.split(';').first.trim()!='application/json')_fail('invalid_response');
    return CentralResponse(r.status,utf8.decode(r.bytes));
  }
  Future<CentralResponse> request(String method,Uri uri,String? token,String? body)=>_json(method,uri,token,body,limit:2000000,timeout:const Duration(seconds:25));
  Future<CentralResponse> ai(String method,Uri uri,String? token,String? body)=>_json(method,uri,token,body,limit:2000000,timeout:const Duration(seconds:70));
  Future<CentralResponse> sync(String method,Uri uri,String token,String? body)=>_json(method,uri,token,body,limit:25000000,timeout:const Duration(seconds:25));
  Future<Uint8List> photo(Uri uri,String token)async{
    final r=await _exchange('GET',uri,token,null,limit:524288,timeout:const Duration(seconds:25),accept:'application/octet-stream');
    if(r.status!=200)_fail(switch(r.status){401=>'authentication_required',403=>'forbidden',_=>'request_failed'});
    final b=r.bytes,h=r.headers['x-content-sha256'];
    if(r.headers['content-type']?.split(';').first.trim()!='application/octet-stream'||
       int.tryParse(r.headers['content-length']??'')!=b.length||
       b.length<16||b[0]!=255||b[1]!=216||b[2]!=255||
       b[b.length-2]!=255||b.last!=217||h==null||sha256.convert(b).toString()!=h)_fail('invalid_response');
    return b;
  }
  static final _rondaPath=RegExp(r'^/api/v1/companies/[0-9a-f-]{36}/media/photo/ronda-[0-9a-f-]{36}/[0-9a-f-]{36}$');
  Uri _rondaUri(String companyId,String recordId,String assetId,String epoch){
    final uuid=RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$');
    if(![companyId,recordId,assetId].every(uuid.hasMatch)||!RegExp(r'^[A-Za-z0-9_-]{16,100}$').hasMatch(epoch))_fail('invalid_scope');
    return origin.replace(pathSegments:['api','v1','companies',companyId,'media','photo','ronda-'+recordId,assetId],queryParameters:{'epoch':epoch});
  }
  Future<Uint8List> rondaPhoto(String token,{required String companyId,required String recordId,required String assetId,required String epoch,required String mime,required String checksum,required int size})async{
    if(!const ['image/jpeg','image/png'].contains(mime)||!RegExp(r'^[0-9a-f]{64}$').hasMatch(checksum)||size<4||size>3145728)_fail('invalid_scope');
    final uri=_rondaUri(companyId,recordId,assetId,epoch);
    final r=await _exchange('GET',uri,token,null,limit:size,timeout:const Duration(seconds:35),accept:mime);
    if(r.status!=200)_fail(switch(r.status){401=>'authentication_required',403=>'forbidden',404=>'asset_not_found',_=>'media_download_failed'});
    if(r.headers['content-type']?.split(';').first.trim()!=mime||int.tryParse(r.headers['content-length']??'')!=size||r.headers['x-content-sha256']!=checksum||r.bytes.length!=size||sha256.convert(r.bytes).toString()!=checksum)_fail('media_integrity_error');
    final bytes=r.bytes;
    if(mime=='image/jpeg'&&(bytes[0]!=255||bytes[1]!=216||bytes[2]!=255||bytes[bytes.length-2]!=255||bytes.last!=217))_fail('invalid_media');
    if(mime=='image/png'&&(bytes.length<8||![137,80,78,71,13,10,26,10].asMap().entries.every((e)=>bytes[e.key]==e.value)))_fail('invalid_media');
    return bytes;
  }
  Future<CentralResponse> uploadRondaPhoto(String token,{required String companyId,required String recordId,required String assetId,required String epoch,required String mime,required String checksum,required Uint8List bytes})async{
    final uri=_rondaUri(companyId,recordId,assetId,epoch);
    final r=await _exchange('PUT',uri,token,null,limit:65536,timeout:const Duration(seconds:35),accept:'application/json',uploadBytes:Uint8List.fromList(bytes),uploadMime:mime,uploadChecksum:checksum);
    if((r.status==200||r.status==201)&&r.headers['content-type']?.split(';').first.trim()!='application/json')_fail('invalid_response');
    return CentralResponse(r.status,utf8.decode(r.bytes));
  }
  NeonDeviceAuth auth(String epoch)=>NeonDeviceAuth(origin:origin,epoch:epoch,sender:request,aiSender:ai,photoSender:photo);
  NeonSyncTransport forCompany(NeonDeviceAuth session,String id){
    if(session.origin.origin!=origin.origin)_fail('invalid_configuration');
    return session.transportFor(id,sender:sync);
  }
}
