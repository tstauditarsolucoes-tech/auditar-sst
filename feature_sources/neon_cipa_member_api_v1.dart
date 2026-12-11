import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:http/http.dart' as http;
import 'package:crypto/crypto.dart' as crypto;
import 'cipa_member_identity.dart';
import 'cipa_member_portal_policy.dart';

/// Separate opt-in member session. No technical credentials or legacy token.
class NeonCipaMemberApi {
 NeonCipaMemberApi({required String endpoint,http.Client? client,this.onSessionRevoked})
  :_origin=Uri.tryParse(endpoint.trim()),_client=client??http.Client(),_enforceBrowserOrigin=client==null&&kIsWeb;
 final Uri? _origin;
 final http.Client _client;
 final bool _enforceBrowserOrigin;
 final void Function()? onSessionRevoked;
 String? _token;
 CipaMemberAccessProfile? _profile;
 Map<String,Map<String,dynamic>> _rows={};
 int _generation=0;
 bool _busy=false;
 bool get configured{
  final origin=_origin;
  return origin!=null&&origin.scheme=='https'&&origin.host.isNotEmpty&&origin.userInfo.isEmpty&&
   !origin.hasQuery&&!origin.hasFragment&&(origin.path.isEmpty||origin.path=='/')&&
   (!_enforceBrowserOrigin||(Uri.base.scheme=='https'&&Uri.base.origin==origin.origin));
 }
 bool get hasSession=>_token!=null&&_profile!=null;
 void logout(){_generation++;_token=null;_profile=null;_rows={};}
 void dispose(){logout();_client.close();}
 static String _str(Object? x)=>x is String?x:'';
 static final _uuid=RegExp(r'^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$');
 static Never _fail(String message)=>throw StateError(message);
 Future<Map<String,dynamic>> _call(String method,String path,
  {String? token,Map<String,dynamic>? data}) async {
  if(!configured)_fail('Central Neon não configurada.');
  final generation=_generation;
  final req=http.Request(method,_origin!.replace(path:path))
    ..followRedirects=false
    ..headers['Accept']='application/json';
  if(token!=null)req.headers['Authorization']='Bearer '+token;
  if(data!=null){req.headers['Content-Type']='application/json; charset=utf-8';req.body=jsonEncode(data);}
  final response=await _client.send(req).timeout(const Duration(seconds:25));
  final bytes=<int>[];
  await for(final chunk in response.stream.timeout(const Duration(seconds:25))){
   if(bytes.length+chunk.length>8*1024*1024)_fail('Resposta muito grande.');
   bytes.addAll(chunk);
  }
  if(generation!=_generation)_fail('Sessão encerrada.');
  if(response.statusCode==401||response.statusCode==403){logout();onSessionRevoked?.call();_fail('Acesso não autorizado. Confira o vínculo ou entre novamente.');}
  if(response.statusCode==409){_rows={};_fail('Registro alterado. Atualize antes de reenviar.');}
  if(response.statusCode!=200)_fail('Central indisponível ou operação não concluída.');
  final result=jsonDecode(utf8.decode(bytes));
  if(result is! Map<String,dynamic>||result['ok']!=true)_fail('Resposta inválida da Central.');
  return result;
 }
 CipaMemberAccessProfile _parse(Object? raw){
  if(raw is! Map||raw['profileReady']!=true)_fail('Cadastro do membro incompleto. Solicite a conferência do vínculo.');
  final user=_str(raw['userId']),company=_str(raw['companyId']),mandate=_str(raw['mandateId']),member=_str(raw['memberId']);
  if(![user,company,mandate,member].every(_uuid.hasMatch))_fail('Vínculo inválido.');
  final p=CipaMemberProfileContract.fromVerifiedMembership(
   authenticatedUserId:user,grantedCompanyId:company,grantedMandateId:mandate,grantedMemberId:member,
   membershipUserId:user,membershipCompanyId:company,membershipMandateId:mandate,membershipMemberId:member,
   membershipWorkerId:_str(raw['workerId']),fullName:_str(raw['fullName']),cipaRole:_str(raw['cipaRole']),
   representation:_str(raw['representation']),jobTitle:_str(raw['jobTitle']),
   userActive:true,mandateActive:true,memberActive:true);
  if(p==null)_fail('Perfil incompatível.');
  return p;
 }
 Future<CipaMemberView> login(String email,String password)async{
  if(_busy)_fail('Aguarde a operação atual.');
  logout();_busy=true;
  try{
   final r=await _call('POST','/api/v1/cipa/member/login',data:{'email':email.trim(),'password':password});
   final t=_str(r['token']);
   if(r['protocol']!='cipa-member-v2'||t.length>8192||!RegExp(r'^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$').hasMatch(t))_fail('Sessão inválida.');
   _profile=_parse(r['profile']);_token=t;
   return await dashboard();
  }catch(_){logout();rethrow;}finally{_busy=false;}
 }
 Future<CipaMemberView> dashboard() async {
  final token=_token,p=_profile;
  if(token==null||p==null)_fail('Entre novamente.');
  final r=await _call('GET','/api/v1/cipa/member/dashboard',token:token);
  if(r['protocol']!='cipa-member-v2'||r['memberOnly']!=true){logout();_fail('Resposta incompatível.');}
  CipaMemberAccessProfile verified;
  try{verified=_parse(r['profile']);}catch(_){logout();rethrow;}
  if(verified.userId!=p.userId||verified.companyId!=p.companyId||verified.mandateId!=p.mandateId||verified.memberId!=p.memberId||verified.workerId!=p.workerId){logout();_fail('Vínculo alterado. Entre novamente.');}
  final rows=<CipaMemberItem>[],cache=<String,Map<String,dynamic>>{};
  const sections={'meetings':CipaMemberItemType.meeting,'actions':CipaMemberItemType.action,
   'documents':CipaMemberItemType.document,'observations':CipaMemberItemType.observation,
   'scheduledInspections':CipaMemberItemType.scheduledInspection,
   'reminders':CipaMemberItemType.reminder};
  for(final section in sections.entries){
   final list=r[section.key];
   if(list is! List||list.length>200){logout();_fail('Lista inválida.');}
   for(final raw in list){
    if(raw is! Map||raw['companyId']!=p.companyId||raw['mandateId']!=p.mandateId||raw['assignedMemberId']!=p.memberId)continue;
    final id=_str(raw['id']),title=_str(raw['title']);
    if(!_uuid.hasMatch(id)||title.isEmpty)continue;
    final key=section.key+'/'+id;
    if(cache.containsKey(key)){logout();_fail('Registro duplicado.');}
    cache[key]=Map<String,dynamic>.from(raw);
    var status=_str(raw['status']),description=_str(raw['description']);
    if(section.key=='actions'){
     status=const {'open':'Aberta','in_progress':'Em andamento','review_requested':'Aguardando validação','verified':'Concluída','cancelled':'Cancelada'}[status]??'Não disponível';
     final review=_str(raw['reviewNote']);
     if(review.isNotEmpty)description+='\nRetorno técnico: '+review;
    }
    if(section.key=='observations'&&status=='Orientado')status='Orientação enviada';
    if(section.key=='meetings'){
     final location=_str(raw['location']);
     if(location.isNotEmpty)description+='\nLocal: '+location;
     if(raw['canValidate']==true)description+='\nVocê é o membro designado para validar.';
    }
    rows.add(CipaMemberItem(id:id,companyId:p.companyId,mandateId:p.mandateId,
     assignedMemberId:p.memberId,type:section.value,title:title,description:description,status:status,
     canValidate:section.key=='meetings'&&raw['canValidate']==true,
     canExport:section.key=='documents'&&raw['canExport']==true,
     hasScheduledRecommendation:section.key=='observations'&&raw['hasScheduledRecommendation']==true,
     reminderUrgency:section.key=='reminders'&&raw['urgency'] is int?raw['urgency'] as int:4,
     feedback:_str(raw['feedback']),reviewId:_str(raw['reviewId']),feedbackRead:raw['feedbackRead']==true,
     date:DateTime.tryParse(_str(raw['date'])),dueDate:DateTime.tryParse(_str(raw['dueDate']))));
   }
  }
  _profile=verified;_rows=cache;
  return CipaMemberPortalRules.build(verifiedProfile:verified,records:rows,
   companyLabel:_str(r['companyName']),mandateLabel:_str(r['mandateTitle']),
   reminderDate:_str(r['reminderDate']),remindersTruncated:r['remindersTruncated']==true,
   remindersTotal:r['remindersTotal'] is int?r['remindersTotal'] as int:null);
 }
 Map<String,dynamic> _row(String key){
  if(!hasSession)_fail('Entre novamente.');
  final row=_rows[key];if(row==null)_fail('Atualize o painel.');
  return row;
 }
 String get _company=>'/api/v1/companies/'+_profile!.companyId+'/cipa';
 String get _mandate=>_company+'/mandates/'+_profile!.mandateId;
 int _rev(Map<String,dynamic> r){final v=r['revision'];if(v is! int||v<1||v>9007199254740990)_fail('Versão inválida.');return v;}
 int get sessionGeneration=>_generation;
 ({String key,int revision}) workDraftContext(String id,{required bool inspection}){
  final section=inspection?'scheduledInspections':'actions';
  final r=_row(section+'/'+id);
  if(inspection?r['status']!='Programada':!['open','in_progress'].contains(r['status']))_fail('Registro indisponível.');
  final p=_profile!,kind=inspection?'inspection':'progress';
  final tuple=jsonEncode([_origin!.origin,p.userId,p.companyId,p.mandateId,p.memberId,kind+'-v1',id]);
  return (key:'cipa.'+kind+'.v1.'+crypto.sha256.convert(utf8.encode(tuple)).toString(),revision:_rev(r));
 }
 Future<void> observeScheduled(String id,String place,String detail,{int? expectedRevision})async{
  final r=_row('scheduledInspections/'+id);
  if(r['status']!='Programada')_fail('Vistoria não está programada.');
  if(expectedRevision!=null&&_rev(r)!=expectedRevision)_fail('Versão da vistoria alterada.');
  await _call('PUT',_mandate+'/inspection-schedules/'+id+'/submit',token:_token,
   data:{'baseVersion':_rev(r),'location':place.trim(),'detail':detail.trim()});
  _rows={};
 }
 Future<void> progress(String id,String note,{int? expectedRevision})async{
  final r=_row('actions/'+id);
  if(!['open','in_progress'].contains(r['status']))_fail('Ação não está disponível para edição.');
  if(expectedRevision!=null&&_rev(r)!=expectedRevision)_fail('Versão da ação alterada.');
  await _call('PUT',_mandate+'/work-actions/'+id+'/progress',token:_token,
   data:{'baseVersion':_rev(r),'status':'in_progress','evidenceNote':note.trim()});
  _rows={};
 }
 Future<void> acknowledgeFeedback(String id,String reviewId)async{
  final r=_row('observations/'+id);
  if(r['hasScheduledRecommendation']!=true||r['reviewId']!=reviewId||r['status']!='Orientado'||!_uuid.hasMatch(reviewId))_fail('Orientação não disponível neste fluxo.');
  await _call('POST',_company+'/observations/'+id+'/recommendation/ack',token:_token,data:{'reviewId':reviewId});
  _rows={};
 }

 String _meetingPath(String id){
  final r=_row('meetings/'+id);
  if(r['canValidate']!=true||!_uuid.hasMatch(id))_fail('Somente o membro designado pode validar esta reunião.');
  return _company+'/meetings/'+id;
 }
 /// Private storage namespace derived only from the verified assignment.
 String minutesDraftKey(String id){
  _meetingPath(id);
  final p=_profile!;
  final tuple=jsonEncode([_origin!.origin,p.userId,p.companyId,p.mandateId,p.memberId,'minutes-v1',id]);
  return 'cipa.minutes.v1.'+crypto.sha256.convert(utf8.encode(tuple)).toString();
 }
 String attendanceDraftKey(String id){
  _meetingPath(id);
  final p=_profile!;
  final tuple=jsonEncode([_origin!.origin,p.userId,p.companyId,p.mandateId,p.memberId,'attendance-v1',id]);
  return 'cipa.attendance.v1.'+crypto.sha256.convert(utf8.encode(tuple)).toString();
 }
 Future<Map<String,dynamic>> meetingAttendance(String id)async{
  final r=await _call('GET',_meetingPath(id)+'/attendance',token:_token);
  if(r['meetingId']!=id||r['mandateId']!=_profile?.mandateId||r['canValidate']!=true||
    r['roster'] is! List||r['recorded'] is! List||(r['roster'] as List).length>200||(r['recorded'] as List).length>200)_fail('Lista de presença não autorizada.');
  return r;
 }
 Future<Map<String,dynamic>> meetingMinutes(String id)async{
  final r=await _call('GET',_meetingPath(id)+'/minutes',token:_token);
  if(r['meetingId']!=id||r['revision'] is! int||r['attendanceFingerprint'] is! String||
    (r['item']!=null&&r['item'] is! Map))_fail('Ata inválida.');
  return r;
 }
 Future<void> confirmMeetingHeld(String id)async{
  await _call('POST',_meetingPath(id)+'/attendance-validator/confirm-held',token:_token,data:{'confirmed':true});
 }
 Future<void> saveAttendance(String id,String member,int base,String status,String participation,String note)async{
  if(!_uuid.hasMatch(member)||base<0||!['present','absent','justified'].contains(status)||
   !['in_person','online','none'].contains(participation)||note.length>1000||
   (status=='present'&&participation=='none')||(status!='present'&&participation!='none')||
   (status=='justified'&&note.trim().isEmpty))_fail('Confira a presença e a justificativa.');
  await _call('PUT',_meetingPath(id)+'/attendance/'+member,token:_token,
   data:{'baseVersion':base,'status':status,'participation':participation,'note':note.trim()});
 }
 Future<void> saveMinutes(String id,int base,String content)async{
  if(base<0||content.trim().isEmpty||content.length>20000)_fail('Preencha o conteúdo da ata.');
  await _call('PUT',_meetingPath(id)+'/minutes',token:_token,data:{'baseVersion':base,'content':content});
 }
 Future<void> validateMinutes(String id,int base,String fingerprint)async{
  if(base<1||!RegExp(r'^[a-f0-9]{64}$').hasMatch(fingerprint))_fail('Atualize e confira a ata.');
  await _call('POST',_meetingPath(id)+'/minutes/validate',token:_token,
   data:{'baseVersion':base,'attendanceFingerprint':fingerprint,'confirmed':true});
 }

 String _publicationPath(String id){
  final r=_row('documents/'+id);
  if(r['canExport']!=true||!_uuid.hasMatch(id))_fail('Ata ainda não liberada.');
  return _company+'/meetings/'+id+'/minutes-publication';
 }
 Future<Map<String,dynamic>> readPublication(String id)async{
  final r=await _call('GET',_publicationPath(id),token:_token);
  if(r['meetingId']!=id||r['companyId']!=_profile?.companyId||r['mandateId']!=_profile?.mandateId||
    r['revision'] is! int||r['content'] is! String||r['participants'] is! List||r['attendanceNotesOmitted']!=true)_fail('Ata inválida.');
  return r;
 }
 Future<void> sharePublication(String id,int base,bool shared)async{
  if(_row('documents/'+id)['canManageShare']!=true)_fail('Compartilhamento não autorizado.');
  await _call('PUT',_publicationPath(id)+'/share',token:_token,data:{'baseVersion':base,'shared':shared,'confirmedPrivacyReview':shared});
 }
 Future<Map<String,dynamic>> publicationReceipt(String id)async{
  final r=await _call('GET',_publicationPath(id)+'/receipt',token:_token);
  if(r['meetingId']!=id||r['revision'] is! int||r['documentFingerprint'] is! String||r['acknowledged'] is! bool)_fail('Ciência inválida.');
  return r;
 }
 Future<void> acknowledgePublication(String id,int revision,String fingerprint)async{
  await _call('POST',_publicationPath(id)+'/ack',token:_token,data:{'revision':revision,'documentFingerprint':fingerprint,'confirmed':true});
 }
 Future<Uint8List> downloadPublication(String id)async{
  final path=_publicationPath(id),token=_token,generation=_generation;
  if(token==null||!configured)_fail('Entre novamente.');
  final req=http.Request('GET',_origin!.replace(path:path+'/pdf'))
   ..followRedirects=false
   ..headers['Authorization']='Bearer '+token
   ..headers['Accept']='application/pdf';
  final res=await _client.send(req).timeout(const Duration(seconds:25));
  if(generation!=_generation||!hasSession)_fail('Sessão encerrada.');
  if(res.statusCode==401||res.statusCode==403){logout();onSessionRevoked?.call();_fail('Acesso revogado.');}
  if(res.statusCode!=200||res.headers['content-type']?.split(';').first!='application/pdf')_fail('PDF não disponível.');
  final bytes=<int>[];
  await for(final chunk in res.stream.timeout(const Duration(seconds:25))){
   if(bytes.length+chunk.length>8*1024*1024)_fail('PDF muito grande.');
   bytes.addAll(chunk);
  }
  if(generation!=_generation||!hasSession)_fail('Sessão encerrada.');
  if(bytes.length<5||ascii.decode(bytes.take(5).toList(),allowInvalid:true)!='%PDF-')_fail('PDF inválido.');
  return Uint8List.fromList(bytes);
 }

 Future<Map<String,dynamic>> publicationSignature(String id)async{
  final r=await _call('GET',_publicationPath(id)+'/signature',token:_token);
  if(r['meetingId']!=id||r['revision'] is! int||r['documentFingerprint'] is! String||
   r['declarationVersion']!='cipa-minutes-agreement-v1'||r['eligible'] is! bool||r['signed'] is! bool||r['certifiedSignature']!=false)_fail('Assinatura inválida.');
  return r;
 }
 Future<void> signPublication(String id,int revision,String fingerprint)async{
  if(revision<1||!RegExp(r'^[a-f0-9]{64}$').hasMatch(fingerprint))_fail('Confira a versão atual da ata.');
  await _call('POST',_publicationPath(id)+'/sign',token:_token,data:{'revision':revision,'documentFingerprint':fingerprint,'declarationVersion':'cipa-minutes-agreement-v1','confirmed':true});
 }
 Future<Map<String,dynamic>> publicationSignatures(String id)async{
  if(_row('documents/'+id)['canManageShare']!=true)_fail('Acompanhamento não autorizado.');
  final r=await _call('GET',_publicationPath(id)+'/signatures',token:_token);
  if(r['meetingId']!=id||r['participants'] is! List||(r['participants'] as List).length>200||r['certifiedSignature']!=false)_fail('Lista inválida.');
  return r;
 }

 String _recommendationPath(String id){
  final r=_row('observations/'+id);
  if(r['hasScheduledRecommendation']!=true||!_uuid.hasMatch(id))_fail('Recomendação não disponível.');
  return _company+'/observations/'+id;
 }
 String correctionDraftKey(String id){
  _recommendationPath(id);
  final p=_profile!;
  final tuple=jsonEncode([_origin!.origin,p.userId,p.companyId,p.mandateId,p.memberId,'correction-v1',id]);
  return 'cipa.correction.v1.'+crypto.sha256.convert(utf8.encode(tuple)).toString();
 }
 Future<Map<String,dynamic>> readRecommendation(String id)async{
  final r=await _call('GET',_recommendationPath(id)+'/recommendation',token:_token);
  final o=r['observation'];
  if(o is! Map||o['id']!=id||o['company_id']!=_profile?.companyId||o['mandate_id']!=_profile?.mandateId||o['member_id']!=_profile?.memberId||r['reports'] is! List||(r['reports'] as List).length>200)_fail('Recomendação inválida.');
  return r;
 }
 Future<String> submitCorrection(String id,String review,String before,String after)async{
  final path=_recommendationPath(id);
  if(!_uuid.hasMatch(review)||before.trim().length<8||after.trim().length<8||before.length>1600||after.length>1600)_fail('Descreva a situação anterior e a adequação.');
  final r=await _call('POST',path+'/recommendation/submit',token:_token,data:{'reviewId':review,'beforeNote':before.trim(),'afterNote':after.trim()});
  final rid=_str(r['id']);
  if(!_uuid.hasMatch(rid)||r['reviewId']!=review)_fail('Relato inválido.');
  return rid;
 }
 String _photoPath(String id,String report){
  final path=_recommendationPath(id);
  if(!_uuid.hasMatch(report))_fail('Relato inválido.');
  return path+'/corrections/'+report+'/photos';
 }
 Future<Map<String,dynamic>> correctionPhotos(String id,String report)async{
  final r=await _call('GET',_photoPath(id,report),token:_token);
  if(r['reportId']!=report||r['photos'] is! List||(r['photos'] as List).length>2||r['canUpload'] is! bool)_fail('Fotos inválidas.');
  return r;
 }
 Future<void> uploadCorrectionPhotos(String id,String report,Uint8List before,Uint8List after)async{
  if(before.length<16||after.length<16||before.length>1048576||after.length>1048576||
    crypto.sha256.convert(before)==crypto.sha256.convert(after))_fail('Selecione duas fotos diferentes de até 1 MB.');
  final r=await _call('PUT',_photoPath(id,report),token:_token,data:{
   'before':{'mime':'image/jpeg','base64':base64Encode(before)},
   'after':{'mime':'image/jpeg','base64':base64Encode(after)},'confirmedPrivacyReview':true});
  if(r['reportId']!=report||r['saved']!=2)_fail('Envio não confirmado.');
 }
 Future<Uint8List> downloadCorrectionPhoto(String id,String report,String phase)async{
  if(!['before','after'].contains(phase))_fail('Foto inválida.');
  final path=_photoPath(id,report),token=_token,generation=_generation;
  if(token==null||!configured)_fail('Entre novamente.');
  final req=http.Request('GET',_origin!.replace(path:path+'/'+phase))
   ..followRedirects=false..headers['Authorization']='Bearer '+token;
  final res=await _client.send(req).timeout(const Duration(seconds:25));
  if(generation!=_generation)_fail('Sessão encerrada.');
  if(res.statusCode==401||res.statusCode==403){logout();onSessionRevoked?.call();_fail('Acesso revogado.');}
  if(res.statusCode!=200||!['image/jpeg','image/png'].contains(res.headers['content-type']))_fail('Foto indisponível.');
  final bytes=<int>[];
  await for(final chunk in res.stream.timeout(const Duration(seconds:25))){
   if(bytes.length+chunk.length>1048576)_fail('Foto muito grande.');
   bytes.addAll(chunk);
  }
  if(generation!=_generation||!hasSession)_fail('Sessão encerrada.');
  if(bytes.length<16||crypto.sha256.convert(bytes).toString()!=res.headers['x-content-sha256'])_fail('Integridade da foto não conferida.');
  return Uint8List.fromList(bytes);
 }

 String get _profilePhotoPath{
  if(!hasSession)_fail('Entre novamente.');
  return _mandate+'/members/'+_profile!.memberId+'/profile-photo';
 }
 Future<({int revision,Uint8List? bytes})> readProfilePhoto()async{
  final r=await _call('GET',_profilePhotoPath,token:_token);
  if(r['memberId']!=_profile?.memberId||r['revision'] is! int||r['hasPhoto'] is! bool||r['canEdit']!=true)_fail('Foto de perfil inválida.');
  Uint8List? bytes;
  if(r['hasPhoto']==true){
   final encoded=r['base64'];
   if(encoded is! String||encoded.length>349528)_fail('Foto de perfil inválida.');
   bytes=base64Decode(encoded);
   if(bytes.length<16||bytes.length>262144||crypto.sha256.convert(bytes).toString()!=r['sha256'])_fail('Integridade da foto não conferida.');
  }
  return (revision:r['revision'] as int,bytes:bytes);
 }
 Future<void> saveProfilePhoto(int revision,Uint8List bytes)async{
  if(revision<0||bytes.length<16||bytes.length>262144)_fail('Foto de perfil deve ter até 256 KB.');
  final r=await _call('PUT',_profilePhotoPath,token:_token,data:{'baseVersion':revision,'base64':base64Encode(bytes),'confirmed':true});
  if(r['memberId']!=_profile?.memberId||r['hasPhoto']!=true)_fail('Salvamento não confirmado.');
 }
 Future<void> removeProfilePhoto(int revision)async{
  final r=await _call('POST',_profilePhotoPath+'/remove',token:_token,data:{'baseVersion':revision,'confirmed':true});
  if(r['memberId']!=_profile?.memberId||r['hasPhoto']!=false)_fail('Remoção não confirmada.');
 }
}
