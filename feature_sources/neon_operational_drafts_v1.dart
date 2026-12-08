// Explicit online save/read of the original draft models. No legacy import,
// implicit overwrite, signature transport, or authorization of work.
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'neon_device_auth_v1.dart';
import 'neon_sync_transport_v1.dart';
import 'sst_risk_documents_models_v1.dart';
import 'sst_pet_nr33_models_v1.dart';
import 'sst_report_center_models_v1.dart';

class NeonDraftRevision {
 final int revision;
 final String? snapshot,fingerprint;
 final bool conflict;
 const NeonDraftRevision(this.revision,this.snapshot,this.fingerprint,this.conflict);
}
class NeonOperationalDrafts {
 final NeonDeviceAuth _auth;
 final NeonSyncTransport _session;
 final DeviceAuthSender _sender;
 final String company;
 bool _busy=false;
 NeonOperationalDrafts({required NeonDeviceAuth auth,required this.company,DeviceAuthSender? sender})
  :_auth=auth,_session=auth.transportFor(company),_sender=sender??_https;
 Never _fail(String code)=>throw CentralSyncException(code);
 String get account=>_session.expectedAccount;
 Future<void> requireCurrentSession()async{if(await _session.token()==null)_fail('authentication_required');}
 Future<NeonDraftRevision> _request(String kind,String id,{int? base,String? snapshot})async{
  if(_busy)_fail('draft_busy');
  if(!const ['apr','ar','pt','pet','incident'].contains(kind)||!RegExp(r'^[A-Za-z0-9_-]{5,80}$').hasMatch(id))_fail('invalid_draft');
  if(base!=null&&(base<0||base>=9007199254740991||snapshot==null||utf8.encode(snapshot).length>200000))_fail('invalid_draft');
  _busy=true;
  try{
   if(await _session.token()==null)_fail('authentication_required');
   await _auth.refreshProfile();
   final token=await _session.token();
   if(token==null)_fail('authentication_required');
   final uri=_auth.origin.replace(path:'/api/v1/companies/$company/operational-drafts/$kind/$id');
   CentralResponse response;
   try{response=await _sender(base==null?'GET':'PUT',uri,token,base==null?null:jsonEncode({'baseVersion':base,'snapshot':snapshot})).timeout(const Duration(seconds:30));}
   catch(_){_fail('connection_unavailable');}
   if(await _session.token()==null)_fail('session_closed');
   if(response.status!=200&&response.status!=409)_fail(switch(response.status){401=>'authentication_required',403=>'forbidden',400=>'invalid_draft',_=>'central_not_ready'});
   if(utf8.encode(response.body).length>450000)_fail('invalid_response');
   try{
    final r=jsonDecode(response.body);
    if(r is! Map||r['kind']!=kind||r['draftId']!=id||r['status']!='draft'||r['authorizesWork']!=false||
       r['revision'] is! int||(r['revision'] as int)<0||(r['revision'] as int)>9007199254740991)_fail('invalid_response');
    final rev=r['revision'] as int,raw=r['snapshot'],hash=r['fingerprint'];
    final conflict=response.status==409;
    if(conflict?(r['ok']!=false||r['code']!='DRAFT_CONFLICT'):r['ok']!=true)_fail('invalid_response');
    if(rev==0){if(raw!=null||hash!=null||(!conflict&&base!=null))_fail('invalid_response');}
    else{
     if(raw is! String||utf8.encode(raw).length>200000||hash!=sha256.convert(utf8.encode(raw)).toString())_fail('invalid_response');
     final d=jsonDecode(raw);
     if(d is! Map||d['id']!=id||d['companyId']!=company||d['version']!=1||(kind=='pet'?d['userId']!=account:d['kind']!=kind))_fail('scope_mismatch');
     if(!conflict&&base!=null&&(raw!=snapshot||rev<base||rev>base+1))_fail('invalid_response');
    }
    return NeonDraftRevision(rev,raw as String?,hash as String?,conflict);
   }on CentralSyncException{rethrow;}catch(_){_fail('invalid_response');}
  }finally{_busy=false;}
 }
 Future<NeonDraftRevision> readRisk(SstRiskDocKind kind,String id)=>_request(kind.name,id);
 Future<NeonDraftRevision> readPet(String id)=>_request('pet',id);
 Future<NeonDraftRevision> saveRisk(SstRiskDocDraft draft,{required int baseVersion}){
  if(draft.companyId!=company)_fail('scope_mismatch');
  final raw=jsonEncode(draft.toJson());
  // Validate via original decoder, refusing lossy normalization.
  final parsed=SstRiskDocDraft.fromJson(jsonDecode(raw) as Map<String,dynamic>,companyId:company,kind:draft.kind);
  if(jsonEncode(parsed.toJson())!=raw)_fail('invalid_draft');
  return _request(draft.kind.name,draft.id,base:baseVersion,snapshot:raw);
 }
 Future<NeonDraftRevision> savePet(SstPetDraft draft,{required int baseVersion}){
  if(draft.companyId!=company||draft.userId!=account)_fail('scope_mismatch');
  final raw=jsonEncode(draft.toJson());
  // Original PET decoder fills blank fields on restoration; preserve raw
  // original snapshot and never rewrite signatures or measurement values.
  SstPetDraft.fromJson(jsonDecode(raw) as Map<String,dynamic>,expectedCompany:company,expectedUser:account);
  return _request('pet',draft.id,base:baseVersion,snapshot:raw);
 }
 // The original incident form has no document ID; caller must supply a
 // stable ID for THIS event, never infer one from the company or date.
 Map<String,dynamic> incidentSnapshot(String id,SstFieldDraft draft){
  if(draft.kind!=SstFieldReportKind.incident||draft.companyId!=company)_fail('scope_mismatch');
  if(!RegExp(r'^[A-Za-z0-9_-]{5,80}(String method,Uri uri,String? token,String? body)async{
  if(uri.scheme!='https'||token==null||uri.userInfo.isNotEmpty)throw const CentralSyncException('invalid_configuration');
  final client=HttpClient()..connectionTimeout=const Duration(seconds:10);
  try{
   return await (()async{
    final req=await client.openUrl(method,uri);
    req.followRedirects=false;
    req.headers.set(HttpHeaders.authorizationHeader,'Bearer $token');
    req.headers.set(HttpHeaders.acceptHeader,'application/json');
    if(body!=null){
     final bytes=utf8.encode(body);
     if(bytes.length>420000)throw const CentralSyncException('invalid_draft');
     req.headers.contentType=ContentType.json;
     req.contentLength=bytes.length;
     req.add(bytes);
    }
    final res=await req.close();
    if(res.statusCode!=200&&res.statusCode!=409)return CentralResponse(res.statusCode,'');
    final bytes=<int>[];
    await for(final chunk in res){
     if(bytes.length+chunk.length>450000)throw const CentralSyncException('invalid_response');
     bytes.addAll(chunk);
    }
    return CentralResponse(res.statusCode,utf8.decode(bytes));
   })().timeout(const Duration(seconds:25));
  }finally{client.close(force:true);}
 }
 // Restoration is explicit: caller decides whether to replace a local draft.
 SstRiskDocDraft restoreRisk(SstRiskDocKind kind,NeonDraftRevision remote){
  if(remote.conflict||remote.snapshot==null)_fail('draft_requires_review');
  return SstRiskDocDraft.fromJson(jsonDecode(remote.snapshot!) as Map<String,dynamic>,companyId:company,kind:kind);
 }
 SstPetDraft restorePet(NeonDraftRevision remote){
  if(remote.conflict||remote.snapshot==null)_fail('draft_requires_review');
  return SstPetDraft.fromJson(jsonDecode(remote.snapshot!) as Map<String,dynamic>,expectedCompany:company,expectedUser:account);
 }
}
).hasMatch(id))_fail('invalid_draft');
  final allowed=SstFieldTemplates.of(SstFieldReportKind.incident).questions.map((q)=>q.id).toSet();
  if(draft.answers.keys.any((k)=>!allowed.contains(k)))_fail('invalid_draft');
  return {'version':1,'id':id,'kind':'incident','companyId':company,
   'location':draft.location,'asset':draft.asset,'date':draft.date,
   'eventNarrative':draft.eventNarrative,'eventTime':draft.eventTime,'reviewedAt':draft.reviewedAt,
   'answers':{for(final e in draft.answers.entries)e.key:{'status':e.value.status.name,
    'observation':e.value.observation,'recommendation':e.value.recommendation}}};
 }
 Future<NeonDraftRevision> readIncident(String id)=>_request('incident',id);
 Future<NeonDraftRevision> saveIncident(String id,SstFieldDraft draft,{required int baseVersion,required bool reviewedForPrivacy}){
  if(!reviewedForPrivacy)_fail('privacy_review_required');
  final payload=incidentSnapshot(id,draft);
  final parsed=SstFieldDraft.fromJson(payload,expectedKind:SstFieldReportKind.incident,expectedCompanyId:company);
  if(jsonEncode(incidentSnapshot(id,parsed))!=jsonEncode(payload))_fail('invalid_draft');
  return _request('incident',id,base:baseVersion,snapshot:jsonEncode(payload));
 }
 // Return a preview only, never mutate the original or reattach old marks
 // to changed content. Local attachment paths remain in the caller's draft.
 SstFieldDraft previewIncident(String id,NeonDraftRevision remote){
  if(remote.conflict||remote.revision<=0||remote.snapshot==null||
   sha256.convert(utf8.encode(remote.snapshot!)).toString()!=remote.fingerprint)_fail('draft_requires_review');
  final data=jsonDecode(remote.snapshot!) as Map<String,dynamic>;
  if(data['id']!=id)_fail('scope_mismatch');
  final restored=SstFieldDraft.fromJson(data,expectedKind:SstFieldReportKind.incident,expectedCompanyId:company);
  // Exact field whitelist, no hidden paths or normalization/truncation.
  final canonical=incidentSnapshot(id,restored);
  if(!_sameJson(canonical,data))_fail('invalid_draft');
  return restored;
 }
 bool _sameJson(Object? a,Object? b){
  if(a is Map&&b is Map)return a.length==b.length&&a.keys.every((k)=>b.containsKey(k)&&_sameJson(a[k],b[k]));
  if(a is List&&b is List)return a.length==b.length&&List.generate(a.length,(i)=>_sameJson(a[i],b[i])).every((v)=>v);
  return a==b;
 }
 static Future<CentralResponse> _https(String method,Uri uri,String? token,String? body)async{
  if(uri.scheme!='https'||token==null||uri.userInfo.isNotEmpty)throw const CentralSyncException('invalid_configuration');
  final client=HttpClient()..connectionTimeout=const Duration(seconds:10);
  try{
   return await (()async{
    final req=await client.openUrl(method,uri);
    req.followRedirects=false;
    req.headers.set(HttpHeaders.authorizationHeader,'Bearer $token');
    req.headers.set(HttpHeaders.acceptHeader,'application/json');
    if(body!=null){
     final bytes=utf8.encode(body);
     if(bytes.length>420000)throw const CentralSyncException('invalid_draft');
     req.headers.contentType=ContentType.json;
     req.contentLength=bytes.length;
     req.add(bytes);
    }
    final res=await req.close();
    if(res.statusCode!=200&&res.statusCode!=409)return CentralResponse(res.statusCode,'');
    final bytes=<int>[];
    await for(final chunk in res){
     if(bytes.length+chunk.length>450000)throw const CentralSyncException('invalid_response');
     bytes.addAll(chunk);
    }
    return CentralResponse(res.statusCode,utf8.decode(bytes));
   })().timeout(const Duration(seconds:25));
  }finally{client.close(force:true);}
 }
 // Restoration is explicit: caller decides whether to replace a local draft.
 SstRiskDocDraft restoreRisk(SstRiskDocKind kind,NeonDraftRevision remote){
  if(remote.conflict||remote.snapshot==null)_fail('draft_requires_review');
  return SstRiskDocDraft.fromJson(jsonDecode(remote.snapshot!) as Map<String,dynamic>,companyId:company,kind:kind);
 }
 SstPetDraft restorePet(NeonDraftRevision remote){
  if(remote.conflict||remote.snapshot==null)_fail('draft_requires_review');
  return SstPetDraft.fromJson(jsonDecode(remote.snapshot!) as Map<String,dynamic>,expectedCompany:company,expectedUser:account);
 }
}
