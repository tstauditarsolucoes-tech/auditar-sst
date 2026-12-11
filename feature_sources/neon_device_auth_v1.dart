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

const _companyUfs=<String>{'AC','AL','AP','AM','BA','CE','DF','ES','GO','MA','MT','MS','MG','PA','PB','PR','PE','PI','RJ','RN','RS','RO','RR','SC','SP','SE','TO'};
bool _validCity(Object? v)=>v==null||(v is String&&v.trim()==v&&v.isNotEmpty&&v.length<=120&&!RegExp(r'[\x00-\x1f\x7f]').hasMatch(v));
bool _validUf(Object? v)=>v==null||_companyUfs.contains(v);
class DeviceCompany {
  final String id,name,role;
  final String? legacyId,cnpj,city,uf;
  const DeviceCompany(this.id,this.name,this.role,this.legacyId,{this.cnpj,this.city,this.uf});
}
class DeviceProfile {
  final String account,name,role;
  final bool globalAdmin;
  final String? legacyUserId;
  final List<DeviceCompany> companies;
  DeviceProfile(this.account,this.name,this.role,List<DeviceCompany> companies,{this.globalAdmin=false,this.legacyUserId})
    : companies=List.unmodifiable(companies);
  bool get needsCompanyAssignment=>companies.isEmpty;
  bool matchesLegacyUser(String id)=>id.isNotEmpty&&legacyUserId==id;
}

class NeonDeviceAuth {
  final Uri origin;
  final String epoch;
  final DeviceAuthSender _send;
  final DeviceAuthSender _aiSend;
  final CentralSender? _syncSend;
  final Future<Uint8List> Function(Uri,String) _photoSend;
  String? _token;
  DeviceProfile? _profile;
  int _generation=0;
  bool _busy=false;
  bool _refreshBusy=false;
  NeonDeviceAuth({required this.origin,required this.epoch,DeviceAuthSender? sender,DeviceAuthSender? aiSender,Future<Uint8List> Function(Uri,String)? photoSender,CentralSender? syncSender})
    : _send=sender??_https, _aiSend=aiSender??sender??_httpsAi, _photoSend=photoSender??_httpsPhoto, _syncSend=syncSender {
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
        (r['cnpj']!=null&&(r['cnpj'] is! String||!RegExp(r'^[0-9]{14}$').hasMatch(r['cnpj'] as String)))||
        !_validCity(r['city'])||!_validUf(r['uf'])||
        !ids.add(r['id'] as String)) _denied('invalid_profile');
      companies.add(DeviceCompany(r['id'] as String,r['name'] as String,r['role'] as String,r['legacyId'] as String?,cnpj:r['cnpj'] as String?,city:r['city'] as String?,uf:r['uf'] as String?));
    }
    if(p['requiresCompanyAssignment']!=companies.isEmpty) _denied('invalid_profile');
    final legacy=p['legacyUserId'];
    if(legacy!=null&&(legacy is! String||legacy.isEmpty||legacy.length>200||legacy.trim()!=legacy||RegExp(r'[\x00-\x1f\x7f]').hasMatch(legacy)))_denied('invalid_profile');
    return DeviceProfile(p['account'] as String,p['name'] as String,p['role'] as String,companies,globalAdmin:p['role']=='admin'&&p['globalLegacyAccess']==true,legacyUserId:legacy as String?);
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
  // Empty-base bootstrap uses the original verified administrative session.
  Future<DeviceCompany> createOriginalCompany(String legacyId,String name,String? cnpj,{String? city,String? uf})async{
    final t=_token,p=_profile,g=_generation;
    if(t==null||p==null||!p.globalAdmin||p.role!='admin')_denied('forbidden');
    if(!RegExp(r'^[A-Za-z0-9_-]{1,80}$').hasMatch(legacyId)||
      name.trim()!=name||name.isEmpty||name.length>200||
      (cnpj!=null&&!RegExp(r'^[0-9]{14}$').hasMatch(cnpj))||!_validCity(city)||!_validUf(uf))_denied('invalid_request');
    _claims(t);
    final r=await _request('POST','/api/v1/device/companies',t,jsonEncode({'legacyId':legacyId,'name':name,'cnpj':cnpj,if(city!=null||uf!=null)...{'city':city,'uf':uf}}),external:true);
    if(g!=_generation||_profile?.account!=p.account)_denied('session_closed');
    final c=r['company'];
    if(r['created'] is! bool||c is! Map||c['id'] is! String||!_companyUuid.hasMatch(c['id'] as String)||
      c['legacyId']!=legacyId||c['name']!=name||c['cnpj']!=cnpj||c['city']!=city||c['uf']!=uf||c['role']!='auditar_admin')_denied('invalid_response');
    final fresh=await refreshProfile();
    if(g!=_generation||fresh.account!=p.account||!fresh.globalAdmin)_denied('session_closed');
    final matches=fresh.companies.where((x)=>x.id==c['id']&&x.legacyId==legacyId&&x.role=='auditar_admin'&&x.cnpj==cnpj&&x.city==city&&x.uf==uf).toList();
    if(matches.length!=1)_denied('invalid_profile');
    return matches.single;
  }
  // Minha CIPA staff: only enumerated reads on the verified original session.
  Future<List<Map<String,dynamic>>> cipaStaffList(String originalCompany,String section,{String? mandateId})async{
    final t=_token,p=_profile,g=_generation;
    if(t==null||p==null||!const ['admin','tecnico'].contains(p.role))_denied('authentication_required');
    final matches=p.companies.where((c)=>(c.id==originalCompany||c.legacyId==originalCompany)&&const ['technician','auditar_admin'].contains(c.role)).toList();
    if(matches.length!=1)_denied('forbidden');
    if(!const ['mandates','member-profiles','meetings','work-actions','inspection-schedules'].contains(section)||
       (section=='mandates'?mandateId!=null:mandateId==null||!_companyUuid.hasMatch(mandateId)))_denied('invalid_request');
    final company=matches.single.id;
    bool stillAllowed()=>g==_generation&&_profile?.account==p.account&&(_profile?.companies.any((c)=>c.id==company&&const ['technician','auditar_admin'].contains(c.role))??false);
    _claims(t);
    try{
      final r=await _request('GET','/api/v1/cipa/staff/companies/'+company+'/'+(mandateId==null?'mandates':'mandates/'+mandateId+'/'+section),t,null,external:true);
      if(!stillAllowed())_denied('session_closed');
      final items=r['items'];
      if(items is! List||items.length>200)_denied('invalid_response');
      final result=<Map<String,dynamic>>[],ids=<String>{};
      for(final item in items){
        if(item is! Map<String,dynamic>)_denied('invalid_response');
        final id=item[section=='member-profiles'?'member_id':'id'];
        if(id is! String||!_companyUuid.hasMatch(id)||!ids.add(id)||(item['company_id']!=null&&item['company_id']!=company)||(mandateId!=null&&item['mandate_id']!=null&&item['mandate_id']!=mandateId))_denied('invalid_response');
        result.add(Map<String,dynamic>.unmodifiable(item));
      }
      return List.unmodifiable(result);
    }on CentralSyncException catch(e){
      if(g==_generation&&e.code=='authentication_required')logout();
      rethrow;
    }
  }
  Future<Map<String,dynamic>> cipaSaveMemberProfile(String originalCompany,{required String mandateId,required String memberId,required int baseVersion,required String workerId,required String representation,required String jobTitle,required bool confirmed})async{
    final t=_token,p=_profile,g=_generation;
    if(t==null||p==null||!const ['admin','tecnico'].contains(p.role))_denied('authentication_required');
    final matches=p.companies.where((c)=>(c.id==originalCompany||c.legacyId==originalCompany)&&const ['technician','auditar_admin'].contains(c.role)).toList();
    if(matches.length!=1)_denied('forbidden');
    if(!_companyUuid.hasMatch(mandateId)||!_companyUuid.hasMatch(memberId)||baseVersion<0||baseVersion>9007199254740990||!confirmed||workerId.isEmpty||workerId.length>200||workerId.trim()!=workerId||RegExp(r'[\x00-\x1f\x7f]').hasMatch(workerId)||!const ['Empregador','Empregados','Designado'].contains(representation)||jobTitle.length>160)_denied('invalid_request');
    final company=matches.single.id;
    bool stillAllowed()=>g==_generation&&_profile?.account==p.account&&(_profile?.companies.any((c)=>c.id==company&&const ['technician','auditar_admin'].contains(c.role))??false);
    _claims(t);
    try{
      // Never infer a link from the name or overwrite a changed worker.
      final list=await cipaStaffList(originalCompany,'member-profiles',mandateId:mandateId);
      if(!stillAllowed())_denied('session_closed');
      final found=list.where((r)=>r['member_id']==memberId).toList();
      if(found.length!=1||found.single['active']!=true)_denied('forbidden');
      final old=found.single;
      if(old['revision']!=baseVersion||(old['worker_id']!=null&&old['worker_id']!=workerId))_denied('operation_conflict');
      if((old['cipa_role']=='Membro designado')!=(representation=='Designado'))_denied('invalid_request');
      final body=jsonEncode({'baseVersion':baseVersion,'workerId':workerId,'representation':representation,'jobTitle':jobTitle.trim(),'confirmed':true});
      final r=await _request('PUT','/api/v1/cipa/staff/companies/'+company+'/mandates/'+mandateId+'/member-profiles/'+memberId,t,body,external:true);
      if(!stillAllowed())_denied('session_closed');
      final item=r['item'];
      if(item is! Map<String,dynamic>||item['member_id']!=memberId||item['mandate_id']!=mandateId||item['worker_id']!=workerId||item['representation']!=representation||item['job_title']!=jobTitle.trim()||item['revision'] is! int||!(item['revision']==baseVersion||item['revision']==baseVersion+1)||item['revision']==0)_denied('invalid_response');
      return Map.unmodifiable(item);
    }on CentralSyncException catch(e){
      if(g==_generation&&e.code=='authentication_required')logout();
      rethrow;
    }
  }
  static const cipaSectors=['Panificação','Cerâmica','Construção civil','Laticínios','Logística e depósitos','Limpeza urbana','Comércio e escritórios','Organização e circulação','Máquinas e equipamentos','Incêndio e emergência','Ambiente e proteção'];
  Future<Map<String,dynamic>> cipaScheduleInspection(String originalCompany,{required String mandateId,required String scheduleId,required String memberId,required String sector,required String dueOn,required String note,required bool confirmed})async{
    if(!confirmed||!_companyUuid.hasMatch(memberId)||!cipaSectors.contains(sector)||!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(dueOn)||note.length>180)_denied('invalid_request');
    final date=DateTime.tryParse(dueOn);
    if(date==null||date.toIso8601String().substring(0,10)!=dueOn)_denied('invalid_request');
    final g=_generation;
    final members=await cipaStaffList(originalCompany,'member-profiles',mandateId:mandateId);
    if(g!=_generation)_denied('session_closed');
    if(!members.any((r)=>r['member_id']==memberId&&r['active']==true&&r['profile_ready']==true))_denied('forbidden');
    return _cipaStaffWrite(originalCompany,mandateId,'inspection-schedules',scheduleId,'/create',{'baseVersion':0,'memberId':memberId,'sector':sector,'dueOn':dueOn,'note':note.trim()},'scheduled');
  }
  Future<Map<String,dynamic>> cipaCancelInspection(String originalCompany,{required String mandateId,required String scheduleId,required int baseVersion,required bool confirmed})async{
    if(!confirmed||baseVersion<1||baseVersion>9007199254740990)_denied('invalid_request');
    return _cipaStaffWrite(originalCompany,mandateId,'inspection-schedules',scheduleId,'/cancel',{'baseVersion':baseVersion},'cancelled');
  }
  Future<Map<String,dynamic>> cipaSaveMeeting(String originalCompany,{required String mandateId,required String meetingId,required int baseVersion,required String title,required String startsAt,required String endsAt,required String kind,required String format,required String location,required String meetUrl,required String agenda,required bool confirmed, bool cancel=false})async{
    final time=RegExp(r'^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(Z|[+-]\d{2}:\d{2})$');
    final start=DateTime.tryParse(startsAt),end=DateTime.tryParse(endsAt);
    if(!confirmed||baseVersion<0||baseVersion>9007199254740990||(cancel&&baseVersion==0)||title.trim().isEmpty||title.length>300||!time.hasMatch(startsAt)||!time.hasMatch(endsAt)||start==null||end==null||!end.isAfter(start)||end.difference(start)>const Duration(hours:24)||!const ['ordinary','extraordinary'].contains(kind)||!const ['in_person','online','hybrid'].contains(format)||location.length>500||agenda.length>12000||(format!='online'&&location.trim().isEmpty)||(format=='in_person'?meetUrl.isNotEmpty:!RegExp(r'^https://meet\.google\.com/[a-z]{3}-[a-z]{4}-[a-z]{3}$').hasMatch(meetUrl)))_denied('invalid_request');
    return _cipaStaffWrite(originalCompany,mandateId,'meetings',meetingId,'',{'baseVersion':baseVersion,'title':title.trim(),'startsAt':startsAt,'endsAt':endsAt,'kind':kind,'format':format,'location':location.trim(),'meetUrl':meetUrl,'agenda':agenda,'status':cancel?'cancelled':'scheduled'},cancel?'cancelled':'scheduled');
  }
  Future<Map<String,dynamic>> _cipaStaffWrite(String originalCompany,String mandateId,String section,String id,String suffix,Map<String,dynamic> data,String status)async{
    final t=_token,p=_profile,g=_generation;
    if(t==null||p==null||!const ['admin','tecnico'].contains(p.role))_denied('authentication_required');
    final companies=p.companies.where((c)=>(c.id==originalCompany||c.legacyId==originalCompany)&&const ['technician','auditar_admin'].contains(c.role)).toList();
    if(companies.length!=1)_denied('forbidden');
    if(!_companyUuid.hasMatch(mandateId)||!_companyUuid.hasMatch(id))_denied('invalid_request');
    final company=companies.single.id;
    bool active()=>g==_generation&&_profile?.account==p.account&&(_profile?.companies.any((c)=>c.id==company&&const ['technician','auditar_admin'].contains(c.role))??false);
    _claims(t);
    try{
      final rows=await cipaStaffList(originalCompany,section,mandateId:mandateId);
      if(!active())_denied('session_closed');
      final existing=rows.where((r)=>r['id']==id).toList(),base=data['baseVersion'] as int;
      if(base==0?existing.isNotEmpty:existing.length!=1||existing.single['revision']!=base)_denied('operation_conflict');
      if(base>0){
        final prior=existing.single['status'];
        if(section=='work-actions'){
          if(suffix!='/review'||!(data['decision']=='cancel'?const ['open','in_progress','review_requested'].contains(prior):prior=='review_requested'))_denied('operation_conflict');
        }else if(prior!='scheduled')_denied('operation_conflict');
      }
      final r=await _request('PUT','/api/v1/cipa/staff/companies/'+company+'/mandates/'+mandateId+'/'+section+'/'+id+suffix,t,jsonEncode(data),external:true);
      if(!active())_denied('session_closed');
      final item=r['item'];
      if(item is! Map<String,dynamic>||item['id']!=id||item['mandate_id']!=mandateId||item['status']!=status||item['revision'] is! int||!(item['revision']==base||item['revision']==base+1)||item['revision']==0)_denied('invalid_response');
      if(section=='work-actions'&&suffix=='/create'&&(item['meeting_id']!=data['meetingId']||item['minutes_revision']!=data['minutesRevision']||item['title']!=data['title']||item['description']!=data['description']||item['responsible']!=data['responsible']||item['due_on']!=data['dueOn']||item['priority']!=data['priority']))_denied('invalid_response');
      if(suffix=='/review'&&item['review_note']!=data['reviewNote'])_denied('invalid_response');
      if(section=='inspection-schedules'&&suffix=='/create'&&(item['member_id']!=data['memberId']||item['sector']!=data['sector']||item['due_on']!=data['dueOn']||item['note']!=data['note']))_denied('invalid_response');
      if(section=='meetings'&&(item['title']!=data['title']||item['kind']!=data['kind']||item['format']!=data['format']||item['location']!=data['location']||item['meet_url']!=data['meetUrl']||item['agenda']!=data['agenda']||DateTime.tryParse(item['starts_at']?.toString()??'')!=DateTime.parse(data['startsAt'] as String)||DateTime.tryParse(item['ends_at']?.toString()??'')!=DateTime.parse(data['endsAt'] as String)))_denied('invalid_response');
      return Map.unmodifiable(item);
    }on CentralSyncException catch(e){
      if(g==_generation&&e.code=='authentication_required')logout();
      rethrow;
    }
  }
  Future<Map<String,dynamic>> _cipaStaffScopedRead(String originalCompany,String tail)async{
    final t=_token,p=_profile,g=_generation;
    if(t==null||p==null||!const ['admin','tecnico'].contains(p.role))_denied('authentication_required');
    final companies=p.companies.where((c)=>(c.id==originalCompany||c.legacyId==originalCompany)&&const ['technician','auditar_admin'].contains(c.role)).toList();
    if(companies.length!=1)_denied('forbidden');
    final company=companies.single.id;
    _claims(t);
    try{
      final r=await _request('GET','/api/v1/cipa/staff/companies/'+company+'/'+tail,t,null,external:true);
      if(g!=_generation||_profile?.account!=p.account||!(_profile?.companies.any((c)=>c.id==company&&const ['technician','auditar_admin'].contains(c.role))??false))_denied('session_closed');
      return r;
    }on CentralSyncException catch(e){if(g==_generation&&e.code=='authentication_required')logout();rethrow;}
  }
  Future<Map<String,dynamic>> cipaReadAttendanceValidator(String company,{required String mandateId,required String meetingId})async{
    if(!_companyUuid.hasMatch(meetingId))_denied('invalid_request');
    final g=_generation,meetings=await cipaStaffList(company,'meetings',mandateId:mandateId);
    if(g!=_generation)_denied('session_closed');
    final meeting=meetings.where((r)=>r['id']==meetingId).toList();
    if(meeting.length!=1||meeting.single['status']!='scheduled')_denied('operation_conflict');
    final r=await _cipaStaffScopedRead(company,'meetings/'+meetingId+'/attendance-validator');
    if(g!=_generation)_denied('session_closed');
    final rev=r['revision'],member=r['memberId'];
    if(r['meetingId']!=meetingId||r['meetingStatus']!='scheduled'||rev is! int||rev<0||rev>9007199254740990||(rev==0?member!=null:member is! String||!_companyUuid.hasMatch(member)))_denied('invalid_response');
    return Map.unmodifiable(r);
  }
  Future<Map<String,dynamic>> cipaAssignAttendanceValidator(String originalCompany,{required String mandateId,required String meetingId,required String memberId,required int baseVersion,required bool confirmed})async{
    if(!confirmed||!_companyUuid.hasMatch(memberId)||baseVersion<0||baseVersion>9007199254740990)_denied('invalid_request');
    final t=_token,p=_profile,g=_generation;
    if(t==null||p==null||!const ['admin','tecnico'].contains(p.role))_denied('authentication_required');
    final companies=p.companies.where((c)=>(c.id==originalCompany||c.legacyId==originalCompany)&&const ['technician','auditar_admin'].contains(c.role)).toList();
    if(companies.length!=1)_denied('forbidden');
    final company=companies.single.id;
    _claims(t);
    try{
      final members=await cipaStaffList(originalCompany,'member-profiles',mandateId:mandateId);
      if(g!=_generation)_denied('session_closed');
      if(members.where((r)=>r['member_id']==memberId&&r['active']==true&&r['profile_ready']==true).length!=1)_denied('forbidden');
      final prior=await cipaReadAttendanceValidator(originalCompany,mandateId:mandateId,meetingId:meetingId);
      if(g!=_generation||_profile?.account!=p.account)_denied('session_closed');
      if(prior['revision']!=baseVersion)_denied('operation_conflict');
      final r=await _request('PUT','/api/v1/cipa/staff/companies/'+company+'/meetings/'+meetingId+'/attendance-validator',t,jsonEncode({'baseVersion':baseVersion,'memberId':memberId}),external:true);
      if(g!=_generation||_profile?.account!=p.account)_denied('session_closed');
      if(r['meetingId']!=meetingId||r['memberId']!=memberId||r['revision']!=(prior['memberId']==memberId?baseVersion:baseVersion+1)||r['revision']==0)_denied('invalid_response');
      return Map.unmodifiable(r);
    }on CentralSyncException catch(e){if(g==_generation&&e.code=='authentication_required')logout();rethrow;}
  }
  Future<Map<String,dynamic>> cipaReadValidatedMinutes(String company,{required String mandateId,required String meetingId})async{
    if(!_companyUuid.hasMatch(meetingId))_denied('invalid_request');
    final g=_generation,meetings=await cipaStaffList(company,'meetings',mandateId:mandateId);
    if(g!=_generation)_denied('session_closed');
    if(meetings.where((r)=>r['id']==meetingId&&r['status']=='held').length!=1)_denied('forbidden');
    final r=await _cipaStaffScopedRead(company,'meetings/'+meetingId+'/minutes');
    if(g!=_generation)_denied('session_closed');
    final item=r['item'];
    if(r['meetingId']!=meetingId||item is! Map<String,dynamic>||item['status']!='validated'||item['meeting_id']!=meetingId||item['revision'] is! int||item['revision']!=r['revision']||(item['revision'] as int)<1||item['content'] is! String||(item['content'] as String).length>20000)_denied('operation_conflict');
    return Map.unmodifiable(item);
  }
  Future<Map<String,dynamic>> cipaCreateAction(String company,{required String mandateId,required String actionId,required String meetingId,required int minutesRevision,required String title,required String description,required String responsible,required String dueOn,required String priority,required bool confirmed})async{
    final date=DateTime.tryParse(dueOn);
    if(!confirmed||minutesRevision<1||minutesRevision>9007199254740990||!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(dueOn)||date==null||date.toIso8601String().substring(0,10)!=dueOn||title.trim().isEmpty||title.length>300||description.trim().isEmpty||description.length>6000||responsible.trim().isEmpty||responsible.length>200||!const ['low','medium','high','urgent'].contains(priority))_denied('invalid_request');
    final g=_generation,minutes=await cipaReadValidatedMinutes(company,mandateId:mandateId,meetingId:meetingId);
    if(g!=_generation)_denied('session_closed');
    if(minutes['revision']!=minutesRevision)_denied('operation_conflict');
    return _cipaStaffWrite(company,mandateId,'work-actions',actionId,'/create',{'baseVersion':0,'meetingId':meetingId,'minutesRevision':minutesRevision,'title':title.trim(),'description':description.trim(),'responsible':responsible.trim(),'dueOn':dueOn,'priority':priority},'open');
  }
  Future<Map<String,Uint8List>> cipaCorrectionPhotoPair(String company,{required String mandateId,required String observationId,required String reportId})async{
    if(!_companyUuid.hasMatch(reportId))_denied('invalid_request');
    final g=_generation,rec=await cipaReadRecommendation(company,mandateId:mandateId,observationId:observationId);
    if(g!=_generation)_denied('session_closed');
    final reports=(rec['reports'] as List).whereType<Map>().where((r)=>r['id']==reportId).toList();
    if(reports.length!=1)_denied('forbidden');
    final path='observations/'+observationId+'/corrections/'+reportId+'/photos';
    final meta=await _cipaStaffScopedRead(company,path);
    if(g!=_generation)_denied('session_closed');
    final photos=meta['photos'];
    if(meta['reportId']!=reportId||meta['reviewId']!=reports.single['review_id']||photos is! List||photos.length!=2)_denied('invalid_response');
    final out=<String,Uint8List>{},hashes=<String>{};
    for(final phase in ['before','after']){
      final matches=photos.whereType<Map>().where((x)=>x['phase']==phase).toList();
      if(matches.length!=1)_denied('invalid_response');
      final m=matches.single,hash=m['sha256'],size=m['bytes'],mime=m['mime'];
      if(hash is! String||!RegExp(r'^[a-f0-9]{64}$').hasMatch(hash)||!hashes.add(hash)||size is! int||size<16||size>1048576||!const ['image/jpeg','image/png'].contains(mime))_denied('invalid_response');
      final r=await _cipaStaffScopedRead(company,path+'/'+phase+'/content');
      if(g!=_generation)_denied('session_closed');
      final encoded=r['base64'];
      if(r['reportId']!=reportId||r['phase']!=phase||r['mime']!=mime||r['sha256']!=hash||encoded is! String||encoded.length>1398104)_denied('invalid_response');
      Uint8List bytes;
      try{bytes=base64Decode(encoded);}catch(_){_denied('invalid_response');}
      if(bytes.length!=size||sha256.convert(bytes).toString()!=hash)_denied('invalid_response');
      if(mime=='image/jpeg'?(bytes[0]!=255||bytes[1]!=216||bytes[2]!=255||bytes[bytes.length-2]!=255||bytes.last!=217):base64Encode(bytes.sublist(0,8))!='iVBORw0KGgo=')_denied('invalid_response');
      out[phase]=bytes;
    }
    return Map.unmodifiable(out);
  }
  Future<Map<String,dynamic>> cipaValidateCorrection(String originalCompany,{required String mandateId,required String observationId,required String reviewId,required String reportId,required Map<String,Uint8List> viewedPhotos,required String feedback,required bool confirmed})async{
    final note=feedback.trim();
    if(!confirmed||note.length<8||note.length>1600||!_companyUuid.hasMatch(reviewId)||!_companyUuid.hasMatch(reportId)||viewedPhotos.length!=2||!viewedPhotos.containsKey('before')||!viewedPhotos.containsKey('after'))_denied('invalid_request');
    final hashes={for(final phase in ['before','after'])phase:sha256.convert(viewedPhotos[phase]!).toString()};
    if(hashes['before']==hashes['after'])_denied('invalid_request');
    final g=_generation;
    final fresh=await cipaCorrectionPhotoPair(originalCompany,mandateId:mandateId,observationId:observationId,reportId:reportId);
    if(g!=_generation)_denied('session_closed');
    if(fresh.entries.any((e)=>sha256.convert(e.value).toString()!=hashes[e.key]))_denied('operation_conflict');
    return _cipaRecommendation(originalCompany,mandateId,observationId,data:{'status':'Validado','feedback':note,'expectedReviewId':reviewId,'expectedEvidenceId':reportId,'beforeSha256':hashes['before'],'afterSha256':hashes['after'],'confirmed':true},validate:true);
  }
  Future<Map<String,dynamic>> cipaActivateMemberAccess(String originalCompany,{required String mandateId,required String memberId,required String subject,required String workerId,required String role,required String representation,required String jobTitle,required bool confirmed})async{
    if(!confirmed||!_companyUuid.hasMatch(subject)||workerId.isEmpty||workerId.length>200||workerId.trim()!=workerId||!const ['Presidente','Vice-presidente','Titular','Suplente','Secretário','Membro designado'].contains(role)||!const ['Empregador','Empregados','Designado'].contains(representation)||(role=='Membro designado')!=(representation=='Designado')||jobTitle.length>160)_denied('invalid_request');
    return _cipaMemberAccess(originalCompany,mandateId,memberId,true,{'subject':subject,'workerId':workerId,'role':role,'representation':representation,'jobTitle':jobTitle.trim(),'confirmed':true});
  }
  Future<Map<String,dynamic>> cipaRevokeMemberAccess(String originalCompany,{required String mandateId,required String memberId,required String reason,required bool confirmed})async{
    final note=reason.trim();
    if(!confirmed||note.length<8||note.length>500)_denied('invalid_request');
    return _cipaMemberAccess(originalCompany,mandateId,memberId,false,{'reason':note,'confirmed':true});
  }
  Future<Map<String,dynamic>> _cipaMemberAccess(String originalCompany,String mandateId,String memberId,bool activate,Map<String,dynamic> data)async{
    final t=_token,p=_profile,g=_generation;
    if(t==null||p==null)_denied('authentication_required');
    if(p.globalAdmin!=true)_denied('forbidden');
    final matches=p.companies.where((c)=>(c.id==originalCompany||c.legacyId==originalCompany)&&c.role=='auditar_admin').toList();
    if(matches.length!=1)_denied('forbidden');
    if(!_companyUuid.hasMatch(mandateId)||!_companyUuid.hasMatch(memberId))_denied('invalid_request');
    final company=matches.single.id;
    _claims(t);
    try{
      final r=await _request('POST','/api/v1/cipa/staff/companies/'+company+'/mandates/'+mandateId+'/member-access/'+memberId+(activate?'/activate':'/revoke'),t,jsonEncode(data),external:true);
      if(g!=_generation||_profile?.account!=p.account||_profile?.globalAdmin!=true)_denied('session_closed');
      if(r['companyId']!=company||r['mandateId']!=mandateId||r['memberId']!=memberId||r['active']!=activate)_denied('invalid_response');
      return Map.unmodifiable(r);
    }on CentralSyncException catch(e){if(g==_generation&&e.code=='authentication_required')logout();rethrow;}
  }
  // Staff review cannot impersonate a member or alter the validated minutes.
  Future<Map<String,dynamic>> cipaReviewAction(String originalCompany,{required String mandateId,required String actionId,required int baseVersion,required String decision,required String reviewNote,required bool confirmed})async{
    final note=reviewNote.trim();
    if(!confirmed||baseVersion<1||baseVersion>9007199254740990||!const ['verify','return','cancel'].contains(decision)||note.isEmpty||note.length>4000)_denied('invalid_request');
    final status=decision=='verify'?'verified':decision=='return'?'in_progress':'cancelled';
    return _cipaStaffWrite(originalCompany,mandateId,'work-actions',actionId,'/review',{'baseVersion':baseVersion,'decision':decision,'reviewNote':note},status);
  }
  Future<Map<String,dynamic>> cipaReadRecommendation(String originalCompany,{required String mandateId,required String observationId})async{
    return _cipaRecommendation(originalCompany,mandateId,observationId);
  }
  Future<Map<String,dynamic>> cipaOrientObservation(String originalCompany,{required String mandateId,required String observationId,required String? expectedReviewId,required String status,required String feedback,required bool confirmed})async{
    final note=feedback.trim();
    // Only guidance and analysis until the technical photo viewer is homologated.
    if(!confirmed||!const ['Em análise','Orientado'].contains(status)||note.length<8||note.length>1600||(expectedReviewId!=null&&!_companyUuid.hasMatch(expectedReviewId)))_denied('invalid_request');
    return _cipaRecommendation(originalCompany,mandateId,observationId,data:{'status':status,'feedback':note,'expectedReviewId':expectedReviewId});
  }
  Future<Map<String,dynamic>> _cipaRecommendation(String originalCompany,String mandateId,String observationId,{Map<String,dynamic>? data,bool validate=false})async{
    final t=_token,p=_profile,g=_generation;
    if(t==null||p==null||!const ['admin','tecnico'].contains(p.role))_denied('authentication_required');
    final companies=p.companies.where((c)=>(c.id==originalCompany||c.legacyId==originalCompany)&&const ['technician','auditar_admin'].contains(c.role)).toList();
    if(companies.length!=1)_denied('forbidden');
    if(!_companyUuid.hasMatch(mandateId)||!_companyUuid.hasMatch(observationId))_denied('invalid_request');
    final company=companies.single.id;
    bool active()=>g==_generation&&_profile?.account==p.account&&(_profile?.companies.any((c)=>c.id==company&&const ['technician','auditar_admin'].contains(c.role))??false);
    _claims(t);
    try{
      final schedules=await cipaStaffList(originalCompany,'inspection-schedules',mandateId:mandateId);
      if(!active())_denied('session_closed');
      if(schedules.where((r)=>r['observation_id']==observationId&&r['status']=='submitted').length!=1)_denied('forbidden');
      final path='/api/v1/cipa/staff/companies/'+company+'/observations/'+observationId+'/recommendation';
      final result=await _request('GET',path,t,null,external:true);
      if(!active())_denied('session_closed');
      final o=result['observation'],reports=result['reports'],history=result['history'];
      if(o is! Map<String,dynamic>||o['id']!=observationId||o['company_id']!=company||o['mandate_id']!=mandateId||!const ['Recebido','Em análise','Orientado','Validado'].contains(o['status'])||result['canReview']!=true||reports is! List||reports.length>200||history is! List||history.length>200||(o['review_id']!=null&&(o['review_id'] is! String||!_companyUuid.hasMatch(o['review_id'] as String))))_denied('invalid_response');
      if(data==null)return result;
      if(o['review_id']!=data['expectedReviewId'])_denied('operation_conflict');
      if(validate){
        if(o['status']!='Orientado'||reports.whereType<Map>().where((r)=>r['id']==data['expectedEvidenceId']&&r['review_id']==o['review_id']).length!=1)_denied('operation_conflict');
      }else if(!(o['status']=='Recebido'||(const ['Em análise','Orientado'].contains(o['status'])&&data['status']=='Orientado')))_denied('operation_conflict');
      final saved=await _request('POST',path+(validate?'/validate':'/review'),t,jsonEncode(data),external:true);
      if(!active())_denied('session_closed');
      if(saved['id']!=observationId||saved['status']!=data['status']||saved['reviewId'] is! String||!_companyUuid.hasMatch(saved['reviewId'] as String)||saved['reviewId']==data['expectedReviewId'])_denied('invalid_response');
      return saved;
    }on CentralSyncException catch(e){
      if(g==_generation&&e.code=='authentication_required')logout();
      rethrow;
    }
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
    if(![companyId,findingId,operationId].every(_companyUuid.hasMatch)||baseRevision<1||responsible.trim().isEmpty||responsible.length>120||action.trim().isEmpty||action.length>2000||reason.trim().length<5||reason.length>500||!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(dueDate)||parsed==null||parsed.toIso8601String().split('T').first!=dueDate||parsed.year<1990||parsed.year>2100||!confirmed)_denied('invalid_request');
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
        if(res.headers.contentType?.mimeType!='application/octet-stream'||length<16||length>524288||hash==null||!RegExp(r'^[a-f0-9]{64}$').hasMatch(hash))_denied('invalid_response');
        final bytes=BytesBuilder(copy:false);
        await for(final part in res){if(bytes.length+part.length>length)_denied('invalid_response');bytes.add(part);}
        final data=bytes.takeBytes();
        if(data.length!=length||!_validJpeg(data)||sha256.convert(data).toString()!=hash)_denied('invalid_response');
        return data;
      })().timeout(const Duration(seconds:25));
    }finally{client.close(force:true);}
  }
  bool _agendaTaskValid(dynamic x,String companyId){
    return x is Map&&x['companyId']==companyId&&x['id'] is String&&_companyUuid.hasMatch(x['id'] as String)&&x['technicianId'] is String&&_companyUuid.hasMatch(x['technicianId'] as String)&&x['title'] is String&&x['description'] is String&&x['scheduledAt'] is String&&DateTime.tryParse(x['scheduledAt'] as String)!=null&&x['dueAt'] is String&&((x['dueAt'] as String).isEmpty||DateTime.tryParse(x['dueAt'] as String)!=null)&&const ['planned','in_progress','blocked','done','cancelled'].contains(x['status']);
  }
  Future<Map<String,dynamic>> companyAgenda(String companyId)async{
    final d=await _agendaRequest(companyId);
    final tasks=d['tasks'];
    if(tasks is! List||tasks.length>300||tasks.any((x)=>!_agendaTaskValid(x,companyId))||d['truncated'] is! bool||d['generatedAt'] is! String)_denied('invalid_response');
    return d;
  }
  Future<Map<String,dynamic>> createVisit(String companyId,{required String technicianId,required String title,required String description,required DateTime scheduledAt,DateTime? dueAt,required String requestId,required bool confirmed})async{
    if(_profile?.globalAdmin!=true)_denied('forbidden');
    if(!_companyUuid.hasMatch(technicianId)||title.trim().length<4||title.length>140||description.length>1800||!RegExp(r'^[A-Za-z0-9_-]{8,120}$').hasMatch(requestId)||(dueAt!=null&&dueAt.isBefore(scheduledAt))||!confirmed)_denied('invalid_request');
    final d=await _agendaRequest(companyId,data:{'operation':'create','companyId':companyId,'technicianId':technicianId,'title':title.trim(),'description':description.trim(),'scheduledAt':scheduledAt.toUtc().toIso8601String(),if(dueAt!=null)'dueAt':dueAt.toUtc().toIso8601String(),'requestId':requestId},adminOnly:true);
    final task=d['task'];
    if(!_agendaTaskValid(task,companyId)||task['technicianId']!=technicianId||task['title']!=title.trim())_denied('invalid_response');
    return Map<String,dynamic>.from(task as Map);
  }
  Future<Map<String,dynamic>> updateVisitStatus(String companyId,String taskId,{required String status,required String reason,required bool confirmed})async{
    if(!_companyUuid.hasMatch(taskId)||!const ['in_progress','blocked','done','cancelled'].contains(status)||reason.length>500||(const ['blocked','done'].contains(status)&&reason.trim().length<5)||!confirmed)_denied('invalid_request');
    if(status=='cancelled'&&_profile?.globalAdmin!=true)_denied('forbidden');
    final generation=_generation;
    final current=await companyAgenda(companyId);
    if(generation!=_generation)_denied('session_closed');
    final matches=(current['tasks'] as List).where((x)=>x['id']==taskId);
    if(matches.length!=1)_denied('forbidden');
    final prior=matches.single['status'];
    if(!const ['planned','in_progress','blocked'].contains(prior)||prior==status)_denied('invalid_request');
    final d=await _agendaRequest(companyId,data:{'operation':'status','taskId':taskId,'status':status,'reason':reason.trim()},adminOnly:status=='cancelled');
    final task=d['task'];
    if(!_agendaTaskValid(task,companyId)||task['id']!=taskId||task['status']!=status)_denied('invalid_response');
    return Map<String,dynamic>.from(task as Map);
  }
  Future<Map<String,dynamic>> _agendaRequest(String companyId,{Map<String,dynamic>? data,bool adminOnly=false})async{
    final t=_token,p=_profile,g=_generation;
    bool allowed(DeviceProfile? x)=>x!=null&&(!adminOnly||x.globalAdmin)&&const ['admin','tecnico'].contains(x.role)&&x.companies.any((c)=>c.id==companyId&&const ['technician','auditar_admin'].contains(c.role));
    if(t==null||p==null||!_companyUuid.hasMatch(companyId)||!allowed(p))_denied('forbidden');
    try{
      _claims(t);
      final r=await _request(data==null?'GET':'POST','/api/v1/operations/agenda',t,data==null?null:jsonEncode(data),external:true,query:data==null?{'companyId':companyId}:null);
      if(g!=_generation||_profile?.account!=p.account||!allowed(_profile))_denied('session_closed');
      final d=r['data'];
      if(d is! Map<String,dynamic>||d['ok']!=true)_denied('invalid_response');
      return d;
    }on CentralSyncException catch(e){
      if(g==_generation&&const ['authentication_required','forbidden'].contains(e.code))logout();
      rethrow;
    }
  }
  // Manual homologation bridge. Never read local history or trigger sync itself.
  // Only accepts a snapshot prepared and reviewed for the new central database.
  Map<String,dynamic> prepareManagementSnapshot(String companyId,Map<String,dynamic> source){
    final p=_profile;
    if(p==null||!_companyUuid.hasMatch(companyId))_denied('forbidden');
    final matches=p.companies.where((c)=>c.id==companyId&&const ['technician','auditar_admin'].contains(c.role)).toList();
    if(matches.length!=1)_denied('forbidden');
    final original=source['company'];
    if(original is! Map||original['id'] is! String)_denied('invalid_request');
    final originalId=original['id'] as String;
    final target=matches.single;
    if(originalId!=companyId){
      if(target.legacyId==null||target.legacyId!.isEmpty||target.legacyId!=originalId||
         p.companies.where((c)=>c.legacyId==originalId||c.id==originalId).length!=1)_denied('invalid_request');
    }
    final Map<String,dynamic> copy;
    try{
      final raw=jsonEncode(source);
      if(utf8.encode(raw).length>2097152)_denied('invalid_request');
      copy=Map<String,dynamic>.from(jsonDecode(raw) as Map);
    }on CentralSyncException{rethrow;}catch(_){_denied('invalid_request');}
    for(final k in const ['accessToken','syncKey','authToken','sessionToken','notifications','medicalExams','medicalAlerts','workforceDetails','apiKey','credentials']){copy.remove(k);}
    final company=copy['company'] as Map;
    company['id']=companyId;
    for(final k in const ['email','phone','contactEmail','contactPhone','medicalAlertsEnabled']){company.remove(k);}
    final workforce=copy['workforceSummary'];
    if(workforce is Map){for(final k in const ['medicalRegular','medicalDueSoon','medicalExpired','medicalNoDate']){workforce.remove(k);}}
    if(_managementRestricted(copy))_denied('invalid_request');
    return copy;
  }
  static bool _managementRestricted(dynamic x,[int depth=0]){
    if(depth>20)return true;
    if(x is List)return x.any((v)=>_managementRestricted(v,depth+1));
    if(x is! Map)return false;
    final restricted=RegExp(r'^(?:accessToken|syncKey|authToken|sessionToken|token|password|apiKey|cpf|nextExamDate|medicalStatus|medicalExams|medicalAlerts|medicalRegular|medicalDueSoon|medicalExpired|medicalNoDate|medicalAlertsEnabled|workforceDetails|credentials|notifications)$',caseSensitive:false);
    return x.entries.any((e)=>restricted.hasMatch(e.key.toString())||_managementRestricted(e.value,depth+1));
  }
  Future<Map<String,dynamic>> managementDraftMetadata(String companyId)async{
    final r=await _companyRead(companyId,'/management-snapshot/draft');
    _validateManagementDraft(r,companyId);
    if(r['revision']==0?r['sha256']!=null:r['sha256'] is! String||!RegExp(r'^[a-f0-9]{64}$').hasMatch(r['sha256'] as String))_denied('invalid_response');
    if(r.containsKey('snapshot'))_denied('invalid_response');
    return r;
  }
  void _validateManagementDraft(Map<String,dynamic> r,String c){
    if(r['companyId']!=c||r['published']!=false||r['revision'] is! int||(r['revision'] as int)<0||(r['revision'] as int)>9007199254740991)_denied('invalid_response');
  }
  Future<Map<String,dynamic>> saveManagementDraft(String companyId,{required Map<String,dynamic> snapshot,required int baseRevision,required bool confirmed,required bool reviewedForPrivacy,required bool newOperationalDataOnly})async{
    final t=_token,p=_profile,g=_generation;
    bool allowed(DeviceProfile? x)=>x!=null&&const ['admin','tecnico'].contains(x.role)&&x.companies.any((c)=>c.id==companyId&&const ['technician','auditar_admin'].contains(c.role));
    if(t==null||p==null||!_companyUuid.hasMatch(companyId)||!allowed(p))_denied('forbidden');
    if(!confirmed||!reviewedForPrivacy||!newOperationalDataOnly||baseRevision<0||baseRevision>=9007199254740991||snapshot['company'] is! Map||snapshot['company']['id']!=companyId||_managementRestricted(snapshot))_denied('invalid_request');
    final body=jsonEncode({'snapshot':snapshot,'baseRevision':baseRevision,'confirmed':true,'reviewedForPrivacy':true});
    if(utf8.encode(body).length>2097152)_denied('invalid_request');
    try{
      _claims(t);
      final r=await _request('PUT','/api/v1/companies/'+companyId+'/management-snapshot/draft',t,body,external:true);
      if(g!=_generation||_profile?.account!=p.account||!allowed(_profile))_denied('session_closed');
      _validateManagementDraft(r,companyId);
      if(r['stored']!=true||r['validation']!='minimum_contract_only'||(r['revision'] as int)<1||r['sha256'] is! String||!RegExp(r'^[a-f0-9]{64}$').hasMatch(r['sha256'] as String)||r['size'] is! int||(r['size'] as int)<2||(r['size'] as int)>2097152||r.containsKey('snapshot'))_denied('invalid_response');
      return r;
    }on CentralSyncException catch(e){
      if(g==_generation&&const ['authentication_required','forbidden'].contains(e.code))logout();
      rethrow;
    }
  }
  // Administrative registration reuses only the verified individual session.
  Future<Map<String,dynamic>> _registration(String method,String suffix,Map<String,dynamic>? body,{Map<String,String>? query})async{
    final t=_token,p=_profile,g=_generation;
    if(t==null||p==null||!p.globalAdmin||p.role!='admin')_denied('forbidden');
    _claims(t);
    try{
      final r=await _request(method,'/api/v1/device/'+suffix,t,body==null?null:jsonEncode(body),external:true,query:query);
      if(g!=_generation||_profile?.account!=p.account||_profile?.globalAdmin!=true)_denied('session_closed');
      return r;
    }on CentralSyncException catch(e){
      if(g==_generation&&e.code=='authentication_required')logout();
      rethrow;
    }
  }
  bool _registrationCompanies(Object? value)=>value is List&&value.isNotEmpty&&value.length<=100&&
    value.every((x)=>x is String&&_companyUuid.hasMatch(x))&&value.toSet().length==value.length;
  bool _registrationName(String name,int min)=>name.trim()==name&&name.length>=min&&name.length<=200&&!RegExp(r'[\x00-\x1f\x7f]').hasMatch(name);
  void _validateTechnician(Map<String,dynamic> r,{String? id,List<String>? companies,bool? active}){
    final actual=r['companyIds'];
    if(r['id'] is! String||!_companyUuid.hasMatch(r['id'] as String)||(id!=null&&r['id']!=id)||
      r['role']!='tecnico'||r['active'] is! bool||(active!=null&&r['active']!=active)||
      !_registrationCompanies(actual)||(companies!=null&&((actual as List).length!=companies.length||!actual.toSet().containsAll(companies))))_denied('invalid_response');
  }
  Future<Map<String,dynamic>> prepareOriginalTechnician(String email,String name,List<String> companies)async{
    email=email.trim().toLowerCase();name=name.trim();
    if(email.length>254||!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email)||!_registrationName(name,3)||!_registrationCompanies(companies))_denied('invalid_request');
    final r=await _registration('POST','admin/technicians/by-email',{'email':email,'name':name,'companyIds':companies});
    _validateTechnician(r,companies:companies,active:false);
    if(r['created'] is! bool||r['activationRequired']!=true)_denied('invalid_response');
    return r;
  }
  bool _invitationEmail(Object? v)=>v is String&&v.length<=254&&v==v.trim().toLowerCase()&&RegExp(r'^[^\s@\x00-\x1f\x7f]+@[^\s@\x00-\x1f\x7f]+\.[^\s@\x00-\x1f\x7f]+$').hasMatch(v);
  bool _invitationDate(Object? v)=>v is String&&DateTime.tryParse(v)!=null;
  void _validateInvite(Map row){
    if(row['id'] is! String||!_companyUuid.hasMatch(row['id'] as String)||!_invitationEmail(row['email'])||
      row['name'] is! String||!_registrationName(row['name'] as String,3)||!_registrationCompanies(row['companyIds'])||
      !_invitationDate(row['expiresAt'])||!const ['pending','completed','cancelled','expired'].contains(row['status']))_denied('invalid_response');
  }
  Future<Map<String,dynamic>> createTechnicianInvitation(String email,String name,List<String> companies)async{
    email=email.trim().toLowerCase();name=name.trim();
    if(!_invitationEmail(email)||!_registrationName(name,3)||!_registrationCompanies(companies))_denied('invalid_request');
    final r=await _registration('POST','admin/technician-invites',{'email':email,'name':name,'companyIds':companies});
    _validateInvite(r);
    final ids=r['companyIds'] as List;
    if(r['status']!='pending'||r['emailSent']!=false||r['email']!=email||r['name']!=name||ids.length!=companies.length||!ids.toSet().containsAll(companies))_denied('invalid_response');
    return r;
  }
  Future<List<Map<String,dynamic>>> technicianInvitations({int limit=50,int offset=0})async{
    if(limit<1||limit>100||offset<0||offset>100000)_denied('invalid_request');
    final r=await _registration('GET','admin/technician-invites',null,query:{'limit':limit.toString(),'offset':offset.toString()});
    final rows=r['items'];
    if(r['limit']!=limit||r['offset']!=offset||rows is! List||rows.length>limit)_denied('invalid_response');
    final seen=<String>{};
    for(final row in rows){
      if(row is! Map)_denied('invalid_response');
      _validateInvite(row);
      final identity=row['identityId'];
      if(!seen.add(row['id'] as String)||(row['status']=='completed'?(identity is! String||!_companyUuid.hasMatch(identity)):identity!=null))_denied('invalid_response');
    }
    return rows.map((x)=>Map<String,dynamic>.from(x as Map)).toList(growable:false);
  }
  Future<void> finishTechnicianInvitation(String id,String action)async{
    if(!_companyUuid.hasMatch(id)||!const ['complete','cancel'].contains(action))_denied('invalid_request');
    final r=await _registration('POST','admin/technician-invites/'+id,{'action':action});
    final identity=r['identityId'];
    if(r['id']!=id||(action=='complete'?(r['status']!='completed'||identity is! String||!_companyUuid.hasMatch(identity)):(r['status']!='cancelled'||identity!=null)))_denied('invalid_response');
  }
  Future<Map<String,dynamic>> originalTechnicianDetail(String id)async{
    if(!_companyUuid.hasMatch(id))_denied('invalid_request');
    final r=await _registration('GET','admin/technicians/'+id,null);
    if(r['id']!=id||r['editable'] is! bool)_denied('invalid_response');
    if(r['editable']==true){
      _validateTechnician(r,id:id);
      if(r['name'] is! String)_denied('invalid_response');
    }
    return r;
  }
  Future<void> editOriginalTechnician(String id,String name,List<String> companies,bool active)async{
    name=name.trim();
    if(!_companyUuid.hasMatch(id)||!_registrationName(name,3)||!_registrationCompanies(companies))_denied('invalid_request');
    final r=await _registration('PUT','admin/technicians/'+id,{'name':name,'companyIds':companies,'active':active});
    _validateTechnician(r,id:id,companies:companies,active:active);
    if(r['name']!=name)_denied('invalid_response');
  }
  Future<DeviceCompany> editOriginalCompany(String id,String name,String? cnpj,{String? city,String? uf})async{
    final current=_profile?.companies.where((c)=>c.id==id&&c.role=='auditar_admin').toList();
    if(current==null||current.length!=1)_denied('forbidden');
    if(!_registrationName(name,1)||(cnpj!=null&&!RegExp(r'^[0-9]{14}$').hasMatch(cnpj))||!_validCity(city)||!_validUf(uf))_denied('invalid_request');
    final legacy=current.single.legacyId;
    final r=await _registration('PUT','companies/'+id,{'name':name,'cnpj':cnpj,'city':city,'uf':uf});
    final c=r['company'];
    if(c is! Map||c['id']!=id||c['legacyId']!=legacy||c['name']!=name||c['cnpj']!=cnpj||c['city']!=city||c['uf']!=uf||c['role']!='auditar_admin')_denied('invalid_response');
    final fresh=await refreshProfile();
    final matches=fresh.companies.where((x)=>x.id==id&&x.legacyId==legacy&&x.name==name&&x.cnpj==cnpj&&x.city==city&&x.uf==uf&&x.role=='auditar_admin').toList();
    if(!fresh.globalAdmin||matches.length!=1)_denied('invalid_profile');
    return matches.single;
  }
  // Administrative directory includes archived *new* companies only.
  Future<List<Map<String,dynamic>>> originalCompanyDirectory({int limit=50,int offset=0})async{
    if(limit<1||limit>100||offset<0||offset>100000)_denied('invalid_request');
    final r=await _registration('GET','admin/company-directory',null,query:{'limit':limit.toString(),'offset':offset.toString()});
    final rows=r['items'];
    if(r['limit']!=limit||r['offset']!=offset||rows is! List||rows.length>limit)_denied('invalid_response');
    final seen=<String>{};
    for(final row in rows){
      if(row is! Map||row['id'] is! String||!_companyUuid.hasMatch(row['id'] as String)||!seen.add(row['id'] as String)||
        row['name'] is! String||row['active'] is! bool||row['lifecycleEligible'] is! bool||
        (row['active']==false&&row['lifecycleEligible']!=true)||
        (row['legacyId']!=null&&row['legacyId'] is! String)||
        (row['cnpj']!=null&&(row['cnpj'] is! String||!RegExp(r'^[0-9]{14}$').hasMatch(row['cnpj'] as String)))||
        !_validCity(row['city'])||!_validUf(row['uf']))_denied('invalid_response');
    }
    return rows.map((x)=>Map<String,dynamic>.from(x as Map)).toList(growable:false);
  }
  // Not wired to the UI until local archived data isolation is homologated.
  Future<void> setOriginalCompanyActive(String id,bool active)async{
    if(!_companyUuid.hasMatch(id))_denied('invalid_request');
    final r=await _registration('PUT','admin/company-directory/'+id+'/status',{'active':active});
    if(r['id']!=id||r['active']!=active)_denied('invalid_response');
    final fresh=await refreshProfile();
    if(!fresh.globalAdmin||fresh.companies.any((c)=>c.id==id)!=active)_denied('invalid_profile');
  }
  // Read-only directory from the original individual admin session.
  Future<List<Map<String,dynamic>>> originalAdminUsers({int limit=50,int offset=0})async{
    final t=_token,p=_profile,g=_generation;
    if(t==null||p==null||!p.globalAdmin||p.role!='admin')_denied('forbidden');
    if(limit<1||limit>100||offset<0||offset>100000)_denied('invalid_request');
    _claims(t);
    try{
      final r=await _request('GET','/api/v1/device/admin/users',t,null,external:true,query:{'limit':limit.toString(),'offset':offset.toString()});
      if(g!=_generation||_profile?.account!=p.account||_profile?.globalAdmin!=true)_denied('session_closed');
      final rows=r['items'];
      if(r['readOnly']!=true||r['limit']!=limit||r['offset']!=offset||rows is! List||rows.length>limit||
        rows.any((x)=>x is! Map||x['id'] is! String||!_companyUuid.hasMatch(x['id'] as String)||x['name'] is! String||x['active'] is! bool||x['legacyActive'] is! bool||x['allCompanies'] is! bool||(x['role']!=null&&!const ['admin','tecnico','cliente'].contains(x['role']))))_denied('invalid_response');
      return rows.map((x)=>Map<String,dynamic>.from(x as Map)).toList(growable:false);
    }on CentralSyncException catch(e){
      if(g==_generation&&const ['authentication_required','forbidden'].contains(e.code))logout();
      rethrow;
    }
  }
  Future<Map<String,dynamic>> adminOverview()async{
    final d=await _adminRead('overview');
    const keys=['users','activeUsers','companies','pendingCorrections','inspections','verifiedDocuments','syncRecords'];
    if(keys.any((k)=>d[k] is! int||(d[k] as int)<0))_denied('invalid_response');
    return d;
  }
  Future<Map<String,dynamic>> technicianSupervision({int days=30,int limit=50})async{
    if(days<1||days>90||limit<1||limit>200)_denied('invalid_request');
    final d=await _adminRead('supervision',query:{'days':days.toString(),'limit':limit.toString()});
    final t=d['technicians'],events=d['events'],summary=d['summary'];
    if(d['ok']!=true||t is! List||t.length>10000||events is! List||events.length>limit||summary is! Map||summary['technicians']!=t.length||summary['recent'] is! int||(summary['recent'] as int)<0||(summary['recent'] as int)>t.length||d['generatedAt'] is! String||d['info'] is! String)_denied('invalid_response');
    const keys=['inspections','nonConformities','actionPlans','photos','other'];
    if(t.any((x)=>x is! Map||x['id'] is! String||!_companyUuid.hasMatch(x['id'] as String)||x['name'] is! String||x['active'] is! bool||x['status'] is! String||x['lastActivityAt'] is! String||x['platforms'] is! List||x['productivity'] is! Map||keys.any((k)=>x['productivity'][k] is! int||x['productivity'][k]<0)))_denied('invalid_response');
    if(events.any((x)=>x is! Map||x['userName'] is! String||x['at'] is! String||!const ['record_sync','record_delete'].contains(x['action'])||x['entityType'] is! String))_denied('invalid_response');
    return d;
  }

  Future<List<Map<String,dynamic>>> originalReportEmailHistory(String selectedCompanyId)async{
    final p=_profile;
    if(p==null||!const ['admin','tecnico'].contains(p.role))_denied('authentication_required');
    final matches=p.companies.where((c)=>c.id==selectedCompanyId||c.legacyId==selectedCompanyId).toList();
    if(matches.length!=1)_denied('forbidden');
    final company=matches.single.id;
    final r=await _companyRead(company,'/reports/email/history');
    final rows=r['items'];
    if(r['companyId']!=company||rows is! List||rows.length>50||rows.any((x)=>x is! Map||
      !const ['requestId','inspectionId','to','cc','fileName','createdAt'].every((k)=>x[k] is String)||
      !const ['SENT','SENDING','UNKNOWN'].contains(x['status'])||
      DateTime.tryParse(x['createdAt'] as String)==null||
      (x['finishedAt']!=null&&(x['finishedAt'] is! String||DateTime.tryParse(x['finishedAt'] as String)==null))))_denied('invalid_response');
    return rows.map((x)=>Map<String,dynamic>.from(x as Map)).toList();
  }

  // Original report dispatch, through the authenticated central only.
  // Identical bytes/recipients/inspection produce the same request ID even
  // after a restart or on another platform. No automatic retry or fallback.
  Future<Map<String,dynamic>> originalReportEmail(String selectedCompanyId,{
    required String inspectionId,required String to,required String cc,
    required String fileName,required Uint8List bytes})async{
    final t=_token,p=_profile,g=_generation;
    if(t==null||p==null||!const ['admin','tecnico'].contains(p.role))_denied('authentication_required');
    final matches=p.companies.where((c)=>(c.id==selectedCompanyId||c.legacyId==selectedCompanyId)&&const ['technician','auditar_admin'].contains(c.role)).toList();
    if(selectedCompanyId.isEmpty||matches.length!=1)_denied('forbidden');
    final company=matches.single;
    final recipient=to.trim().toLowerCase(),copy=cc.trim().toLowerCase();
    final normalizedCopy=copy==recipient?'':copy;
    final email=RegExp(r'^[^\s@,;<>]+@[^\s@,;<>]+\.[^\s@,;<>]+$');
    if(inspectionId.trim()!=inspectionId||inspectionId.isEmpty||inspectionId.length>120||
       recipient.length>254||!email.hasMatch(recipient)||normalizedCopy.length>254||(normalizedCopy.isNotEmpty&&!email.hasMatch(normalizedCopy))||
       fileName.trim()!=fileName||fileName.length>164||RegExp(r'[/\\\x00-\x1f\x7f]').hasMatch(fileName)||!fileName.toLowerCase().endsWith('.pdf')||
       bytes.length<75||bytes.length>7500000||ascii.decode(bytes.sublist(0,5),allowInvalid:true)!='%PDF-')_denied('invalid_request');
    _claims(t);
    final frozen=Uint8List.fromList(bytes);
    final requestId='report-'+sha256.convert(utf8.encode(jsonEncode([company.id,inspectionId,recipient,normalizedCopy,fileName,sha256.convert(frozen).toString()]))).toString();
    final body=jsonEncode({'companyId':company.id,'inspectionId':inspectionId,'requestId':requestId,'to':recipient,'cc':normalizedCopy,'fileName':fileName,'pdfBase64':base64Encode(frozen)});
    CentralResponse res;
    // The existing extended-duration HTTPS sender is also suitable for a PDF.
    // This does not change or call any AI operation.
    try{res=await _aiSend('POST',origin.replace(path:'/api/v1/companies/'+company.id+'/reports/email'),t,body).timeout(const Duration(seconds:75));}
    catch(_){_denied('email_unconfirmed_check_history');}
    if(g!=_generation||_profile?.account!=p.account||!(_profile?.companies.any((c)=>c.id==company.id)??false))_denied('session_closed');
    if(res.status==401){logout();_denied('authentication_required');}
    if(res.status==403)_denied('forbidden');
    if(res.status==400)_denied('invalid_request');
    if(res.status==409||res.status>=500)_denied('email_unconfirmed_check_history');
    if(res.status!=200)_denied('request_failed');
    try{
      final d=jsonDecode(res.body);
      if(d is! Map<String,dynamic>||d['ok']!=true||d['message'] is! String||(d.containsKey('duplicate')&&d['duplicate'] is! bool)||(d.containsKey('historyPending')&&d['historyPending'] is! bool))_denied('email_unconfirmed_check_history');
      return d;
    }on CentralSyncException{rethrow;}catch(_){_denied('email_unconfirmed_check_history');}
  }

  // Original GS AI: preserve its fields; resolve local company IDs against the
  // current individual session. Never silently retry or use the old endpoint.
  Future<Map<String,dynamic>> originalAi(String selectedCompanyId,Map<String,dynamic> payload)async{
    final t=_token,p=_profile,g=_generation;
    if(t==null||p==null||!const ['admin','tecnico'].contains(p.role))_denied('authentication_required');
    final matches=p.companies.where((c)=>c.id==selectedCompanyId||c.legacyId==selectedCompanyId).toList();
    if(selectedCompanyId.trim().isEmpty||matches.length!=1)_denied('forbidden');
    final company=matches.single;
    if(payload.containsKey('companyId')&&(payload['companyId'] is! String||
       (payload['companyId']!=selectedCompanyId&&payload['companyId']!=company.id&&payload['companyId']!=company.legacyId)))_denied('forbidden');
    if(!const ['checklist_photo','safety_observation_photo','report_conclusion','report_review_chat','report_template_import','company_priorities','training_management','training_document_import','employee_pdf_import','medical_pdf_import','pgr_extract','pgr_question','checklist_builder','dds_suggestions','dds_generate','prevention_suggestions'].contains(payload['mode']))_denied('invalid_request');
    if(payload.keys.any((k)=>const ['authToken','sessionToken','accessToken','syncKey','apiKey','password','authorization','token'].contains(k)))_denied('invalid_request');
    _claims(t);
    final encoded=jsonEncode({...payload,'companyId':company.id});
    if(utf8.encode(encoded).length>18050000)_denied('invalid_request');
    CentralResponse res;
    try{res=await _aiSend('POST',origin.replace(path:'/api/v1/companies/'+company.id+'/ai/assistant'),t,encoded).timeout(const Duration(seconds:75));}
    catch(_){_denied('connection_unavailable');}
    if(g!=_generation||_profile?.account!=p.account||!(_profile?.companies.any((c)=>c.id==company.id)??false))_denied('session_closed');
    _claims(t);
    if(res.status==401){logout();_denied('authentication_required');}
    if(res.status==403)_denied('forbidden');
    if(res.status==429)_denied('ai_rate_limit');
    if(res.status==503)_denied('central_not_ready');
    if(res.status!=200)_denied('request_failed');
    try{
      final d=jsonDecode(res.body);
      if(d is! Map<String,dynamic>||d['ok'] is! bool||
         (d['ok']==true&&(d['result'] is! Map||d['model'] is! String))||
         (d['ok']==false&&d['message'] is! String&&d['code'] is! String))_denied('invalid_response');
      return d;
    }on CentralSyncException{rethrow;}catch(_){_denied('invalid_response');}
  }
  static Future<CentralResponse> _httpsAi(String method,Uri uri,String? bearer,String? body)async{
    final client=HttpClient()..connectionTimeout=const Duration(seconds:10);
    try{return await (()async{
      final req=await client.openUrl(method,uri);
      req.followRedirects=false;
      req.headers.set(HttpHeaders.acceptHeader,'application/json');
      req.headers.set(HttpHeaders.authorizationHeader,'Bearer $bearer');
      req.headers.contentType=ContentType.json;
      req.write(body);
      final res=await req.close();
      if(res.statusCode!=200)return CentralResponse(res.statusCode,'');
      final bytes=<int>[];
      await for(final chunk in res){
        if(bytes.length+chunk.length>2000000)_denied('response_too_large');
        bytes.addAll(chunk);
      }
      return CentralResponse(res.statusCode,utf8.decode(bytes));
    })().timeout(const Duration(seconds:70));}
    finally{client.close(force:true);}
  }
  // Same shared technical library used by the original field assistant.
  // Read-only: never drains the legacy learning queue or imports its history.
  // A verified server identity, not email or display name, binds the original cache.
  Future<Map<String,dynamic>> knowledgeModelsForLegacyUser(String localUserId,{int cursor=0,int limit=80})async{
    if(_profile?.matchesLegacyUser(localUserId)!=true)_denied('forbidden');
    final g=_generation;
    final data=await knowledgeModels(cursor:cursor,limit:limit);
    if(g!=_generation||_profile?.matchesLegacyUser(localUserId)!=true)_denied('session_closed');
    return data;
  }
  Future<Map<String,dynamic>> knowledgeModels({int cursor=0,int limit=80})async{
    if(cursor<0||cursor>10000||limit<1||limit>80)_denied('invalid_request');
    final t=_token,p=_profile,g=_generation;
    if(t==null||p==null||!const ['admin','tecnico'].contains(p.role))_denied('forbidden');
    try{
      _claims(t);
      final r=await _request('GET','/api/v1/knowledge/models',t,null,external:true,
        query:{'cursor':cursor.toString(),'limit':limit.toString()});
      if(g!=_generation||_profile?.account!=p.account||
        !const ['admin','tecnico'].contains(_profile?.role))_denied('session_closed');
      final d=r['data'];
      if(d is! Map<String,dynamic>||d['ok']!=true||d['items'] is! List||
        (d['items'] as List).length>limit||d['accepted'] is! List||
        (d['accepted'] as List).isNotEmpty||d['conflicts'] is! List||
        (d['conflicts'] as List).isNotEmpty||
        (d['nextCursor']!=null&&(d['nextCursor'] is! int||
          (d['nextCursor'] as int)<=cursor||(d['nextCursor'] as int)>10000)))_denied('invalid_response');
      final seen=<String>{};
      for(final row in d['items'] as List){
        if(row is! Map||row['id'] is! String||
          !RegExp(r'^auto-[A-Za-z0-9_-]{10,180}$').hasMatch(row['id'] as String)||
          !seen.add(row['id'] as String)||row['ruleId'] is! String||
          row['version'] is! int||(row['version'] as int)<1||
          !const ['Baixa','Média','Alta','Crítica'].contains(row['priority'])||
          const ['title','description','risk','recommendation'].any((k)=>row[k] is! String||(row[k] as String).trim().isEmpty))_denied('invalid_response');
      }
      return d;
    }on CentralSyncException catch(e){
      if(g==_generation&&const ['authentication_required','forbidden'].contains(e.code))logout();
      rethrow;
    }
  }
  Future<Map<String,dynamic>> _adminRead(String suffix,{Map<String,String>? query})async{
    final t=_token,p=_profile,g=_generation;
    if(t==null||p==null||!p.globalAdmin||p.role!='admin')_denied('forbidden');
    try{
      _claims(t);
      final r=await _request('GET','/api/v1/panels/admin/'+suffix,t,null,external:true,query:query);
      if(g!=_generation||_profile?.account!=p.account||_profile?.globalAdmin!=true)_denied('session_closed');
      final data=r['data'];
      if(data is! Map<String,dynamic>)_denied('invalid_response');
      return data;
    }on CentralSyncException catch(e){
      if(g==_generation&&const ['authentication_required','forbidden'].contains(e.code))logout();
      rethrow;
    }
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
    return NeonSyncTransport(origin:origin,expectedEpoch:epoch,expectedAccount:p.account,expectedCompany:companyId,sender:sender??_syncSend,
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
