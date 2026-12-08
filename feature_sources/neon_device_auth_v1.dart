// Auditar SST: individual native session for homologation.
// Token is memory-only, never persisted with SQLite or sent to another origin.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'neon_sync_transport_v1.dart';

typedef DeviceAuthSender = Future<CentralResponse> Function(
  String method,Uri uri,String? bearer,String? body);
final _companyUuid=RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',caseSensitive:false);
Never _denied(String code)=>throw CentralSyncException(code);

class DeviceCompany {
  final String id,name,role;
  final String? legacyId;
  const DeviceCompany(this.id,this.name,this.role,this.legacyId);
}
class DeviceProfile {
  final String account,name,role;
  final List<DeviceCompany> companies;
  DeviceProfile(this.account,this.name,this.role,List<DeviceCompany> companies)
    : companies=List.unmodifiable(companies);
  bool get needsCompanyAssignment=>companies.isEmpty;
}

class NeonDeviceAuth {
  final Uri origin;
  final String epoch;
  final DeviceAuthSender _send;
  final Future<Uint8List> Function(Uri,String) _photoSend;
  String? _token;
  DeviceProfile? _profile;
  int _generation=0;
  bool _busy=false;
  bool _refreshBusy=false;
  NeonDeviceAuth({required this.origin,required this.epoch,DeviceAuthSender? sender,Future<Uint8List> Function(Uri,String)? photoSender})
    : _send=sender??_https, _photoSend=photoSender??_httpsPhoto {
    if(origin.scheme!='https'||origin.host.isEmpty||origin.userInfo.isNotEmpty||
       origin.hasQuery||origin.hasFragment||(origin.path.isNotEmpty&&origin.path!='/')||
       !RegExp(r'^[A-Za-z0-9_-]{16,100}$').hasMatch(epoch)) _denied('invalid_configuration');
  }
  DeviceProfile? get profile=>_profile;
  void logout(){_generation++;_token=null;_profile=null;}
  Map<String,dynamic> _claims(String jwt){
    try{
      if(jwt.length>8192||!RegExp(r'^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$').hasMatch(jwt)) _denied('invalid_token');
      final claims=jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(jwt.split('.')[1]))));
      if(claims is! Map<String,dynamic>||claims['sub'] is! String||
          claims['exp'] is! int||(claims['exp'] as int)<=DateTime.now().millisecondsSinceEpoch~/1000) _denied('authentication_required');
      return claims;
    }on CentralSyncException{rethrow;}catch(_){_denied('invalid_token');}
  }
  DeviceProfile _parse(Map<String,dynamic> data,String token){
    if(data['protocol']!='sst-sync-v1'||data['epoch']!=epoch) _denied('epoch_mismatch');
    final p=data['profile'],claims=_claims(token);
    if(p is! Map||p['ok']!=true||p['account']!=claims['sub']||
      p['account'] is! String||p['name'] is! String||
      !const ['admin','tecnico'].contains(p['role'])||p['companies'] is! List) _denied('invalid_profile');
    final companies=<DeviceCompany>[],ids=<String>{};
    for(final r in p['companies'] as List){
      if(r is! Map||r['id'] is! String||!_companyUuid.hasMatch(r['id'] as String)||
        r['name'] is! String||!const ['technician','auditar_admin'].contains(r['role'])||
        (r['legacyId']!=null&&r['legacyId'] is! String)||
        !ids.add(r['id'] as String)) _denied('invalid_profile');
      companies.add(DeviceCompany(r['id'] as String,r['name'] as String,r['role'] as String,r['legacyId'] as String?));
    }
    if(p['requiresCompanyAssignment']!=companies.isEmpty) _denied('invalid_profile');
    return DeviceProfile(p['account'] as String,p['name'] as String,p['role'] as String,companies);
  }
  Future<Map<String,dynamic>> _request(String method,String path,String? bearer,String? body,{bool external=false,Map<String,String>? query})async{
    CentralResponse res;
    try{res=await _send(method,origin.replace(path:path,queryParameters:query),bearer,body).timeout(const Duration(seconds:30));}
    catch(_){_denied('connection_unavailable');}
    if(res.status!=200)_denied(switch(res.status){
      400=>external?'invalid_request':'authentication_required',401=>'authentication_required',403=>'forbidden',409=>'operation_conflict',503=>'central_not_ready',_=>'request_failed'
    });
    try{
      final data=jsonDecode(res.body);
      if(data is! Map<String,dynamic>||data['ok']!=true)_denied('invalid_response');
      return data;
    }on CentralSyncException{rethrow;}catch(_){_denied('invalid_response');}
  }
  Future<DeviceProfile> login(String email,String password)async{
    if(_busy)_denied('authentication_busy');
    logout();_busy=true;final generation=_generation;
    try{
      final data=await _request('POST','/api/v1/auth/device-login',null,jsonEncode({'email':email.trim(),'password':password}));
      final t=data['token'];
      if(t is! String)_denied('invalid_token');
      final p=_parse(data,t);
      if(generation!=_generation)_denied('session_closed');
      _token=t;_profile=p;return p;
    }finally{_busy=false;}
  }
  Future<DeviceProfile> refreshProfile()async{
    final t=_token,generation=_generation;
    if(t==null)_denied('authentication_required');
    if(_refreshBusy)_denied('authentication_busy');
    _refreshBusy=true;
    try{
      final data=await _request('GET','/api/v1/device/session',t,null);
      final p=_parse(data,t);
      if(generation!=_generation)_denied('session_closed');
      _profile=p;return p;
    }on CentralSyncException catch(e){
      if(generation==_generation&&const ['authentication_required','forbidden','epoch_mismatch','invalid_token','invalid_profile'].contains(e.code))logout();
      rethrow;
    }finally{_refreshBusy=false;}
  }
  // Scoped report operations reuse the existing memory-only technical session.
  Future<Map<String,dynamic>> externalReport(String companyId,String mode,{String? reportId,Map<String,dynamic>? data})async{
    final t=_token,p=_profile,g=_generation;
    if(t==null||p==null||!const ['admin','tecnico'].contains(p.role)||!p.companies.any((c)=>c.id==companyId&&const ['technician','auditar_admin'].contains(c.role)))_denied('forbidden');
    if(!const ['list','read','upload','publish','suggest'].contains(mode)||
      (mode=='list'?reportId!=null:reportId==null||!_companyUuid.hasMatch(reportId))||
      (const ['upload','publish','suggest'].contains(mode)?data==null:data!=null))_denied('invalid_request');
    _claims(t);
    final path='/api/v1/companies/'+companyId+'/external-reports'+(reportId==null?'':'/'+reportId)+(mode=='publish'?'/publish':mode=='suggest'?'/suggest':'');
    final body=data==null?null:jsonEncode(data);
    if(body!=null&&utf8.encode(body).length>(mode=='upload'?2800000:410000))_denied('invalid_request');
    try{
      final r=await _request(mode=='upload'?'PUT':const ['publish','suggest'].contains(mode)?'POST':'GET',path,t,body,external:true);
      if(g!=_generation||_profile?.account!=p.account||!(_profile?.companies.any((c)=>c.id==companyId)??false))_denied('session_closed');
      if(mode=='list'){
        final rows=r['items'];
        if(rows is! List||rows.length>200||rows.any((x)=>x is! Map||x['id'] is! String||!_companyUuid.hasMatch(x['id'] as String)||x['filename'] is! String||!const ['draft','published'].contains(x['status'])))_denied('invalid_response');
      }else if(mode=='suggest'){
        if(r['id']!=reportId||r['requiresReview']!=true||r['suggestions'] is! List||(r['suggestions'] as List).length>100||r['sha256'] is! String)_denied('invalid_response');
      }else if(r['id']!=reportId||!const ['draft','published'].contains(r['status'])||r['sha256'] is! String||!RegExp(r'^[0-9a-f]{64}$').hasMatch(r['sha256'] as String)||r['filename'] is! String||r['filePrivate']!=true||(mode=='publish'&&r['status']!='published')){_denied('invalid_response');}
      return r;
    }on CentralSyncException catch(e){
      if(g==_generation&&const ['authentication_required','forbidden'].contains(e.code))logout();
      rethrow;
    }
  }
  Future<Map<String,dynamic>> externalPhotos(String companyId,String mode,{required String recordId,String? assetId,Map<String,dynamic>? data})async{
    final t=_token,p=_profile,g=_generation;
    bool allowed(DeviceProfile? profile)=>profile!=null&&const ['admin','tecnico'].contains(profile.role)&&profile.companies.any((c)=>c.id==companyId&&const ['technician','auditar_admin'].contains(c.role));
    if(t==null||p==null||!allowed(p))_denied('forbidden');
    if(!_companyUuid.hasMatch(recordId)||!const ['findings','list','upload','share','unshare'].contains(mode)||
      (const ['findings','list'].contains(mode)?assetId!=null:assetId==null||!_companyUuid.hasMatch(assetId))||
      (const ['upload','share'].contains(mode)?data==null:data!=null))_denied('invalid_request');
    _claims(t);
    final path='/api/v1/companies/'+companyId+(mode=='findings'?'/external-reports/'+recordId+'/findings':'/findings/'+recordId+'/external-photos'+(assetId==null?'':'/'+assetId)+(const ['share','unshare'].contains(mode)?'/share':''));
    final body=data==null?null:jsonEncode(data);
    if(body!=null&&utf8.encode(body).length>(mode=='upload'?700000:1024))_denied('invalid_request');
    try{
      final r=await _request(mode=='upload'?'PUT':mode=='share'?'POST':mode=='unshare'?'DELETE':'GET',path,t,body,external:true);
      if(g!=_generation||_profile?.account!=p.account||!allowed(_profile))_denied('session_closed');
      if(r[mode=='findings'?'reportId':'findingId']!=recordId)_denied('invalid_response');
      if(mode=='findings'||mode=='list'){
        final rows=r['items'];
        if(rows is! List||rows.length>(mode=='findings'?100:5)||rows.any((x)=>x is! Map||x[mode=='findings'?'id':'assetId'] is! String||!_companyUuid.hasMatch(x[mode=='findings'?'id':'assetId'] as String)))_denied('invalid_response');
        if(mode=='list'&&r['canManage']!=true)_denied('forbidden');
      }else if(r['assetId']!=assetId||r['shared'] is! bool||r['sha256'] is! String||!RegExp(r'^[0-9a-f]{64}$').hasMatch(r['sha256'] as String)||(mode=='share'&&r['shared']!=true)||(mode=='unshare'&&r['shared']!=false))_denied('invalid_response');
      return r;
    }on CentralSyncException catch(e){
      if(g==_generation&&const ['authentication_required','forbidden'].contains(e.code))logout();
      rethrow;
    }
  }
  // Unified company follow-up and existing treatment history; read-only.
  Future<Map<String,dynamic>> companyFollowup(String companyId,{Map<String,String> filters=const {}})async{
    const keys=['from','to','site','classification','status','source','limit','offset'];
    if(filters.entries.any((e)=>!keys.contains(e.key)||e.value.isEmpty||e.value.length>(e.key=='site'?500:80)))_denied('invalid_request');
    final r=await _companyRead(companyId,'/followup',query:{...filters,'limit':'20'});
    if(r['companyId']!=companyId||r['protocol']!='company-followup-v1'||r['total'] is! int||(r['total'] as int)<0||r['limit']!=20||r['offset'] is! int||(r['offset'] as int)<0||r['items'] is! List||(r['items'] as List).length>20)_denied('invalid_response');
    final rows=r['items'] as List;
    if(rows.any((x)=>x is! Map||x['id'] is! String||!_companyUuid.hasMatch(x['id'] as String)||x['title'] is! String||!const ['open','awaiting_validation','resolved'].contains(x['status'])||!const ['critical','high','medium','low'].contains(x['priority'])))_denied('invalid_response');
    return r;
  }
  Future<Map<String,dynamic>> findingTimeline(String companyId,String findingId)async{
    if(!_companyUuid.hasMatch(findingId))_denied('invalid_request');
    final r=await _companyRead(companyId,'/treatments/'+findingId+'/events');
    final d=r['data'];
    if(d is! Map<String,dynamic>||d['ok']!=true||d['companyId']!=companyId||d['topicId']!=findingId||d['events'] is! List||(d['events'] as List).length>150)_denied('invalid_response');
    return d;
  }
  Map<String,dynamic> _actionResult(Map<String,dynamic> r,String c,String f){
    if(r['companyId']!=c||r['findingId']!=f||r['revision'] is! int||(r['revision'] as int)<1||r['canEdit'] is! bool||!const ['open','awaiting_validation','resolved'].contains(r['status'])||r['history'] is! List||(r['history'] as List).length>30||
       const ['responsible','action','recommendation','dueAt'].any((k)=>r[k]!=null&&r[k] is! String)||
       (r['history'] as List).any((x)=>x is! Map||x['revision'] is! int||const ['at','responsible','action','dueDate','reason'].any((k)=>x[k] is! String)))_denied('invalid_response');
    if(r['canEdit']==true&&r['status']!='open')_denied('invalid_response');
    return r;
  }
  Future<Map<String,dynamic>> findingAction(String companyId,String findingId)async{
    if(!_companyUuid.hasMatch(findingId))_denied('invalid_request');
    return _actionResult(await _companyRead(companyId,'/findings/'+findingId+'/action'),companyId,findingId);
  }
  Future<Map<String,dynamic>> saveFindingAction(String companyId,String findingId,{required String operationId,required int baseRevision,required String responsible,required String action,required String dueDate,required String reason,required bool confirmed})async{
    final t=_token,p=_profile,g=_generation;
    bool allowed(DeviceProfile? x)=>x!=null&&const ['admin','tecnico'].contains(x.role)&&x.companies.any((c)=>c.id==companyId&&const ['technician','auditar_admin'].contains(c.role));
    if(t==null||p==null||!allowed(p))_denied('forbidden');
    final parsed=DateTime.tryParse(dueDate);
    if(![companyId,findingId,operationId].every(_companyUuid.hasMatch)||baseRevision<1||responsible.trim().isEmpty||responsible.length>120||action.trim().isEmpty||action.length>2000||reason.trim().length<5||reason.length>500||!RegExp(r'^\d{4}-\d{2}-\d{2}String companyId,String findingId)async{
    if(!_companyUuid.hasMatch(findingId))_denied('invalid_request');
    final r=await _companyRead(companyId,'/findings/'+findingId+'/correction-evidence');
    final rows=r['items'];
    if(r['companyId']!=companyId||r['findingId']!=findingId||rows is! List||rows.length>30||rows.any((x)=>x is! Map||x['id'] is! String||!_companyUuid.hasMatch(x['id'] as String)||!const ['pending','approved','rejected'].contains(x['status'])||x['description'] is! String||x['photos'] is! List||(x['photos'] as List).length>2||(x['photos'] as List).any((p)=>p is! Map||!const ['before','after'].contains(p['kind']))))_denied('invalid_response');
    return r;
  }
  Future<Map<String,dynamic>> reviewCorrection(String companyId,String findingId,String correctionId,{required String operationId,required String decision,required String reason,required bool confirmed})async{
    final t=_token,p=_profile,g=_generation;
    bool allowed(DeviceProfile? x)=>x!=null&&const ['admin','tecnico'].contains(x.role)&&x.companies.any((c)=>c.id==companyId&&const ['technician','auditar_admin'].contains(c.role));
    if(t==null||p==null||!allowed(p))_denied('forbidden');
    if(![companyId,findingId,correctionId,operationId].every(_companyUuid.hasMatch)||!const ['approved','rejected'].contains(decision)||reason.length>4000||(decision=='rejected'&&reason.trim().isEmpty)||!confirmed)_denied('invalid_request');
    try{
      _claims(t);
      final r=await _request('POST','/api/v1/companies/'+companyId+'/findings/'+findingId+'/correction-evidence/'+correctionId+'/review',t,jsonEncode({'operationId':operationId,'decision':decision,'reason':reason,'confirmed':confirmed}),external:true);
      if(g!=_generation||_profile?.account!=p.account||!allowed(_profile))_denied('session_closed');
      if(r['companyId']!=companyId||r['findingId']!=findingId||r['correctionId']!=correctionId||r['decision']!=decision||r['findingStatus']!=(decision=='approved'?'resolved':'open'))_denied('invalid_response');
      return r;
    }on CentralSyncException catch(e){
      if(g==_generation&&const ['authentication_required','forbidden'].contains(e.code))logout();
      rethrow;
    }
  }
  Future<Uint8List> correctionPhoto(String companyId,String findingId,String correctionId,String kind)async{
    final t=_token,p=_profile,g=_generation;
    bool allowed(DeviceProfile? x)=>x!=null&&const ['admin','tecnico'].contains(x.role)&&x.companies.any((c)=>c.id==companyId&&const ['technician','auditar_admin'].contains(c.role));
    if(t==null||p==null||!allowed(p))_denied('forbidden');
    if(![companyId,findingId,correctionId].every(_companyUuid.hasMatch)||!const ['before','after'].contains(kind))_denied('invalid_request');
    try{
      _claims(t);
      final bytes=await _photoSend(origin.replace(path:'/api/v1/companies/'+companyId+'/findings/'+findingId+'/correction-evidence/'+correctionId+'/'+kind),t).timeout(const Duration(seconds:30));
      if(g!=_generation||_profile?.account!=p.account||!allowed(_profile))_denied('session_closed');
      if(!_validJpeg(bytes))_denied('invalid_response');
      return bytes;
    }on CentralSyncException catch(e){
      if(g==_generation&&const ['authentication_required','forbidden'].contains(e.code))logout();
      rethrow;
    }catch(_){_denied('connection_unavailable');}
  }
  static bool _validJpeg(Uint8List b)=>b.length>=16&&b.length<=524288&&b[0]==255&&b[1]==216&&b[2]==255&&b[b.length-2]==255&&b.last==217;
  static Future<Uint8List> _httpsPhoto(Uri uri,String bearer)async{
    final client=HttpClient()..connectionTimeout=const Duration(seconds:10);
    try{
      return await (()async{
        final req=await client.getUrl(uri);req.followRedirects=false;
        req.headers.set(HttpHeaders.acceptHeader,'application/octet-stream');
        req.headers.set(HttpHeaders.authorizationHeader,'Bearer $bearer');
        final res=await req.close();
        if(res.statusCode!=200)_denied(switch(res.statusCode){401=>'authentication_required',403=>'forbidden',_=>'request_failed'});
        final length=res.contentLength,hash=res.headers.value('x-content-sha256');
        if(res.headers.contentType?.mimeType!='application/octet-stream'||length<16||length>524288||hash==null||!RegExp(r'^[a-f0-9]{64}String companyId,String suffix,{Map<String,String>? query})async{
    final t=_token,p=_profile,g=_generation;
    bool allowed(DeviceProfile? x)=>x!=null&&const ['admin','tecnico'].contains(x.role)&&x.companies.any((c)=>c.id==companyId&&const ['technician','auditar_admin'].contains(c.role));
    if(t==null||p==null||!_companyUuid.hasMatch(companyId)||!allowed(p))_denied('forbidden');
    try{
      _claims(t);
      final r=await _request('GET','/api/v1/companies/'+companyId+suffix,t,null,external:true,query:query);
      if(g!=_generation||_profile?.account!=p.account||!allowed(_profile))_denied('session_closed');
      return r;
    }on CentralSyncException catch(e){
      if(g==_generation&&const ['authentication_required','forbidden'].contains(e.code))logout();
      rethrow;
    }
  }
  NeonSyncTransport transportFor(String companyId,{CentralSender? sender}){
    final p=_profile,generation=_generation;
    if(p==null||!p.companies.any((c)=>c.id==companyId))_denied('forbidden');
    return NeonSyncTransport(origin:origin,expectedEpoch:epoch,expectedAccount:p.account,expectedCompany:companyId,sender:sender,
      token:()async{
        final t=_token,now=_profile;
        if(generation!=_generation||t==null||now==null||
           now.account!=p.account||!now.companies.any((c)=>c.id==companyId))return null;
        _claims(t);return t;
      });
  }
  static Future<CentralResponse> _https(String method,Uri uri,String? bearer,String? body)async{
    final client=HttpClient()..connectionTimeout=const Duration(seconds:10);
    try{
      return await (()async{
        final req=await client.openUrl(method,uri);
        req.followRedirects=false;
        req.headers.set(HttpHeaders.acceptHeader,'application/json');
        if(bearer!=null)req.headers.set(HttpHeaders.authorizationHeader,'Bearer $bearer');
        if(body!=null){req.headers.contentType=ContentType.json;req.write(body);}
        final res=await req.close();
        if(res.statusCode!=200)return CentralResponse(res.statusCode,'');
        final bytes=<int>[];
        await for(final chunk in res){
          if(bytes.length+chunk.length>2000000)_denied('response_too_large');
          bytes.addAll(chunk);
        }
        return CentralResponse(res.statusCode,utf8.decode(bytes));
      })().timeout(const Duration(seconds:25));
    }finally{client.close(force:true);}
  }
}
).hasMatch(hash))_denied('invalid_response');
        final bytes=BytesBuilder(copy:false);
        await for(final part in res){if(bytes.length+part.length>length)_denied('invalid_response');bytes.add(part);}
        final data=bytes.takeBytes();
        if(data.length!=length||!_validJpeg(data)||sha256.convert(data).toString()!=hash)_denied('invalid_response');
        return data;
      })().timeout(const Duration(seconds:25));
    }finally{client.close(force:true);}
  }
  Future<Map<String,dynamic>> _companyRead(String companyId,String suffix,{Map<String,String>? query})async{
    final t=_token,p=_profile,g=_generation;
    bool allowed(DeviceProfile? x)=>x!=null&&const ['admin','tecnico'].contains(x.role)&&x.companies.any((c)=>c.id==companyId&&const ['technician','auditar_admin'].contains(c.role));
    if(t==null||p==null||!_companyUuid.hasMatch(companyId)||!allowed(p))_denied('forbidden');
    try{
      _claims(t);
      final r=await _request('GET','/api/v1/companies/'+companyId+suffix,t,null,external:true,query:query);
      if(g!=_generation||_profile?.account!=p.account||!allowed(_profile))_denied('session_closed');
      return r;
    }on CentralSyncException catch(e){
      if(g==_generation&&const ['authentication_required','forbidden'].contains(e.code))logout();
      rethrow;
    }
  }
  NeonSyncTransport transportFor(String companyId,{CentralSender? sender}){
    final p=_profile,generation=_generation;
    if(p==null||!p.companies.any((c)=>c.id==companyId))_denied('forbidden');
    return NeonSyncTransport(origin:origin,expectedEpoch:epoch,expectedAccount:p.account,expectedCompany:companyId,sender:sender,
      token:()async{
        final t=_token,now=_profile;
        if(generation!=_generation||t==null||now==null||
           now.account!=p.account||!now.companies.any((c)=>c.id==companyId))return null;
        _claims(t);return t;
      });
  }
  static Future<CentralResponse> _https(String method,Uri uri,String? bearer,String? body)async{
    final client=HttpClient()..connectionTimeout=const Duration(seconds:10);
    try{
      return await (()async{
        final req=await client.openUrl(method,uri);
        req.followRedirects=false;
        req.headers.set(HttpHeaders.acceptHeader,'application/json');
        if(bearer!=null)req.headers.set(HttpHeaders.authorizationHeader,'Bearer $bearer');
        if(body!=null){req.headers.contentType=ContentType.json;req.write(body);}
        final res=await req.close();
        if(res.statusCode!=200)return CentralResponse(res.statusCode,'');
        final bytes=<int>[];
        await for(final chunk in res){
          if(bytes.length+chunk.length>2000000)_denied('response_too_large');
          bytes.addAll(chunk);
        }
        return CentralResponse(res.statusCode,utf8.decode(bytes));
      })().timeout(const Duration(seconds:25));
    }finally{client.close(force:true);}
  }
}
).hasMatch(dueDate)||parsed==null||parsed.toIso8601String().split('T').first!=dueDate||parsed.year<1990||parsed.year>2100||!confirmed)_denied('invalid_request');
    try{
      _claims(t);
      final r=await _request('PUT','/api/v1/companies/'+companyId+'/findings/'+findingId+'/action',t,jsonEncode({'operationId':operationId,'baseRevision':baseRevision,'responsible':responsible.trim(),'action':action.trim(),'dueDate':dueDate,'reason':reason.trim(),'confirmed':true}),external:true);
      if(g!=_generation||_profile?.account!=p.account||!allowed(_profile))_denied('session_closed');
      final result=_actionResult(r,companyId,findingId);
      if(result['revision']!=baseRevision+1||result['responsible']!=responsible.trim()||result['action']!=action.trim())_denied('invalid_response');
      return result;
    }on CentralSyncException catch(e){
      if(g==_generation&&const ['authentication_required','forbidden'].contains(e.code))logout();
      rethrow;
    }
  }
  Future<Map<String,dynamic>> correctionHistory(String companyId,String findingId)async{
    if(!_companyUuid.hasMatch(findingId))_denied('invalid_request');
    final r=await _companyRead(companyId,'/findings/'+findingId+'/correction-evidence');
    final rows=r['items'];
    if(r['companyId']!=companyId||r['findingId']!=findingId||rows is! List||rows.length>30||rows.any((x)=>x is! Map||x['id'] is! String||!_companyUuid.hasMatch(x['id'] as String)||!const ['pending','approved','rejected'].contains(x['status'])||x['description'] is! String||x['photos'] is! List||(x['photos'] as List).length>2||(x['photos'] as List).any((p)=>p is! Map||!const ['before','after'].contains(p['kind']))))_denied('invalid_response');
    return r;
  }
  Future<Map<String,dynamic>> reviewCorrection(String companyId,String findingId,String correctionId,{required String operationId,required String decision,required String reason,required bool confirmed})async{
    final t=_token,p=_profile,g=_generation;
    bool allowed(DeviceProfile? x)=>x!=null&&const ['admin','tecnico'].contains(x.role)&&x.companies.any((c)=>c.id==companyId&&const ['technician','auditar_admin'].contains(c.role));
    if(t==null||p==null||!allowed(p))_denied('forbidden');
    if(![companyId,findingId,correctionId,operationId].every(_companyUuid.hasMatch)||!const ['approved','rejected'].contains(decision)||reason.length>4000||(decision=='rejected'&&reason.trim().isEmpty)||!confirmed)_denied('invalid_request');
    try{
      _claims(t);
      final r=await _request('POST','/api/v1/companies/'+companyId+'/findings/'+findingId+'/correction-evidence/'+correctionId+'/review',t,jsonEncode({'operationId':operationId,'decision':decision,'reason':reason,'confirmed':confirmed}),external:true);
      if(g!=_generation||_profile?.account!=p.account||!allowed(_profile))_denied('session_closed');
      if(r['companyId']!=companyId||r['findingId']!=findingId||r['correctionId']!=correctionId||r['decision']!=decision||r['findingStatus']!=(decision=='approved'?'resolved':'open'))_denied('invalid_response');
      return r;
    }on CentralSyncException catch(e){
      if(g==_generation&&const ['authentication_required','forbidden'].contains(e.code))logout();
      rethrow;
    }
  }
  Future<Uint8List> correctionPhoto(String companyId,String findingId,String correctionId,String kind)async{
    final t=_token,p=_profile,g=_generation;
    bool allowed(DeviceProfile? x)=>x!=null&&const ['admin','tecnico'].contains(x.role)&&x.companies.any((c)=>c.id==companyId&&const ['technician','auditar_admin'].contains(c.role));
    if(t==null||p==null||!allowed(p))_denied('forbidden');
    if(![companyId,findingId,correctionId].every(_companyUuid.hasMatch)||!const ['before','after'].contains(kind))_denied('invalid_request');
    try{
      _claims(t);
      final bytes=await _photoSend(origin.replace(path:'/api/v1/companies/'+companyId+'/findings/'+findingId+'/correction-evidence/'+correctionId+'/'+kind),t).timeout(const Duration(seconds:30));
      if(g!=_generation||_profile?.account!=p.account||!allowed(_profile))_denied('session_closed');
      if(!_validJpeg(bytes))_denied('invalid_response');
      return bytes;
    }on CentralSyncException catch(e){
      if(g==_generation&&const ['authentication_required','forbidden'].contains(e.code))logout();
      rethrow;
    }catch(_){_denied('connection_unavailable');}
  }
  static bool _validJpeg(Uint8List b)=>b.length>=16&&b.length<=524288&&b[0]==255&&b[1]==216&&b[2]==255&&b[b.length-2]==255&&b.last==217;
  static Future<Uint8List> _httpsPhoto(Uri uri,String bearer)async{
    final client=HttpClient()..connectionTimeout=const Duration(seconds:10);
    try{
      return await (()async{
        final req=await client.getUrl(uri);req.followRedirects=false;
        req.headers.set(HttpHeaders.acceptHeader,'application/octet-stream');
        req.headers.set(HttpHeaders.authorizationHeader,'Bearer $bearer');
        final res=await req.close();
        if(res.statusCode!=200)_denied(switch(res.statusCode){401=>'authentication_required',403=>'forbidden',_=>'request_failed'});
        final length=res.contentLength,hash=res.headers.value('x-content-sha256');
        if(res.headers.contentType?.mimeType!='application/octet-stream'||length<16||length>524288||hash==null||!RegExp(r'^[a-f0-9]{64}String companyId,String suffix,{Map<String,String>? query})async{
    final t=_token,p=_profile,g=_generation;
    bool allowed(DeviceProfile? x)=>x!=null&&const ['admin','tecnico'].contains(x.role)&&x.companies.any((c)=>c.id==companyId&&const ['technician','auditar_admin'].contains(c.role));
    if(t==null||p==null||!_companyUuid.hasMatch(companyId)||!allowed(p))_denied('forbidden');
    try{
      _claims(t);
      final r=await _request('GET','/api/v1/companies/'+companyId+suffix,t,null,external:true,query:query);
      if(g!=_generation||_profile?.account!=p.account||!allowed(_profile))_denied('session_closed');
      return r;
    }on CentralSyncException catch(e){
      if(g==_generation&&const ['authentication_required','forbidden'].contains(e.code))logout();
      rethrow;
    }
  }
  NeonSyncTransport transportFor(String companyId,{CentralSender? sender}){
    final p=_profile,generation=_generation;
    if(p==null||!p.companies.any((c)=>c.id==companyId))_denied('forbidden');
    return NeonSyncTransport(origin:origin,expectedEpoch:epoch,expectedAccount:p.account,expectedCompany:companyId,sender:sender,
      token:()async{
        final t=_token,now=_profile;
        if(generation!=_generation||t==null||now==null||
           now.account!=p.account||!now.companies.any((c)=>c.id==companyId))return null;
        _claims(t);return t;
      });
  }
  static Future<CentralResponse> _https(String method,Uri uri,String? bearer,String? body)async{
    final client=HttpClient()..connectionTimeout=const Duration(seconds:10);
    try{
      return await (()async{
        final req=await client.openUrl(method,uri);
        req.followRedirects=false;
        req.headers.set(HttpHeaders.acceptHeader,'application/json');
        if(bearer!=null)req.headers.set(HttpHeaders.authorizationHeader,'Bearer $bearer');
        if(body!=null){req.headers.contentType=ContentType.json;req.write(body);}
        final res=await req.close();
        if(res.statusCode!=200)return CentralResponse(res.statusCode,'');
        final bytes=<int>[];
        await for(final chunk in res){
          if(bytes.length+chunk.length>2000000)_denied('response_too_large');
          bytes.addAll(chunk);
        }
        return CentralResponse(res.statusCode,utf8.decode(bytes));
      })().timeout(const Duration(seconds:25));
    }finally{client.close(force:true);}
  }
}
).hasMatch(hash))_denied('invalid_response');
        final bytes=BytesBuilder(copy:false);
        await for(final part in res){if(bytes.length+part.length>length)_denied('invalid_response');bytes.add(part);}
        final data=bytes.takeBytes();
        if(data.length!=length||!_validJpeg(data)||sha256.convert(data).toString()!=hash)_denied('invalid_response');
        return data;
      })().timeout(const Duration(seconds:25));
    }finally{client.close(force:true);}
  }
  Future<Map<String,dynamic>> _companyRead(String companyId,String suffix,{Map<String,String>? query})async{
    final t=_token,p=_profile,g=_generation;
    bool allowed(DeviceProfile? x)=>x!=null&&const ['admin','tecnico'].contains(x.role)&&x.companies.any((c)=>c.id==companyId&&const ['technician','auditar_admin'].contains(c.role));
    if(t==null||p==null||!_companyUuid.hasMatch(companyId)||!allowed(p))_denied('forbidden');
    try{
      _claims(t);
      final r=await _request('GET','/api/v1/companies/'+companyId+suffix,t,null,external:true,query:query);
      if(g!=_generation||_profile?.account!=p.account||!allowed(_profile))_denied('session_closed');
      return r;
    }on CentralSyncException catch(e){
      if(g==_generation&&const ['authentication_required','forbidden'].contains(e.code))logout();
      rethrow;
    }
  }
  NeonSyncTransport transportFor(String companyId,{CentralSender? sender}){
    final p=_profile,generation=_generation;
    if(p==null||!p.companies.any((c)=>c.id==companyId))_denied('forbidden');
    return NeonSyncTransport(origin:origin,expectedEpoch:epoch,expectedAccount:p.account,expectedCompany:companyId,sender:sender,
      token:()async{
        final t=_token,now=_profile;
        if(generation!=_generation||t==null||now==null||
           now.account!=p.account||!now.companies.any((c)=>c.id==companyId))return null;
        _claims(t);return t;
      });
  }
  static Future<CentralResponse> _https(String method,Uri uri,String? bearer,String? body)async{
    final client=HttpClient()..connectionTimeout=const Duration(seconds:10);
    try{
      return await (()async{
        final req=await client.openUrl(method,uri);
        req.followRedirects=false;
        req.headers.set(HttpHeaders.acceptHeader,'application/json');
        if(bearer!=null)req.headers.set(HttpHeaders.authorizationHeader,'Bearer $bearer');
        if(body!=null){req.headers.contentType=ContentType.json;req.write(body);}
        final res=await req.close();
        if(res.statusCode!=200)return CentralResponse(res.statusCode,'');
        final bytes=<int>[];
        await for(final chunk in res){
          if(bytes.length+chunk.length>2000000)_denied('response_too_large');
          bytes.addAll(chunk);
        }
        return CentralResponse(res.statusCode,utf8.decode(bytes));
      })().timeout(const Duration(seconds:25));
    }finally{client.close(force:true);}
  }
}
