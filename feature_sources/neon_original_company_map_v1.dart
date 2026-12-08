// Convert only the verified company identity at the sync boundary.
// Original record IDs, inspection relationships and local file paths are
// never rewritten in the installed database. Explicit edits only.
import 'dart:convert';
import 'neon_device_auth_v1.dart';
import 'neon_original_ronda_codec_v1.dart';
import 'neon_sync_transport_v1.dart';

const _supported=<String>{'companies','worksites','sectors','workers','inspections','answers','non_conformities','action_plans','sst_records'};
const _direct=<String>{'worksites','sectors','workers','inspections','sst_records'};
const _private=<String,Set<String>>{
 'companies':{'logo_path'},
 'workers':{'aso_path'},
 'inspections':{'technician_signature_path','responsible_signature_path'},
};
Never _fail(String code)=>throw CentralSyncException(code);

class NeonOriginalCompanyMap {
 final String account,localUserId,localCompanyId,centralCompanyId;
 NeonOriginalCompanyMap._(this.account,this.localUserId,this.localCompanyId,this.centralCompanyId);
 factory NeonOriginalCompanyMap.fromProfile(DeviceProfile profile,String localUserId,String localCompanyId){
  if(!profile.matchesLegacyUser(localUserId)||localCompanyId.trim().isEmpty||localCompanyId.length>200||
     !const ['admin','tecnico'].contains(profile.role))_fail('scope_mismatch');
  final matches=profile.companies.where((c)=>c.legacyId==localCompanyId||c.id==localCompanyId).toList();
  if(matches.length!=1||matches.single.legacyId!=localCompanyId||
     !const ['technician','auditar_admin'].contains(matches.single.role)||
     !RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$').hasMatch(matches.single.id))_fail('scope_mismatch');
  return NeonOriginalCompanyMap._(profile.account,localUserId,localCompanyId,matches.single.id);
 }
 bool matches(DeviceProfile? p)=>p!=null&&p.account==account&&p.matchesLegacyUser(localUserId)&&
   p.companies.where((c)=>c.id==centralCompanyId&&c.legacyId==localCompanyId&&
     const ['technician','auditar_admin'].contains(c.role)).length==1;
 Map<String,dynamic> _convert(Map<String,dynamic> envelope,{required bool outbound}){
  final table=envelope['table'],id=envelope['id'],p=envelope['payload'];
  final from=outbound?localCompanyId:centralCompanyId,to=outbound?centralCompanyId:localCompanyId;
  if(!_supported.contains(table)||id is! String||id.isEmpty||id.length>200||
      envelope['companyId']!=from||envelope['deleted']!=false||p is! Map<String,dynamic>)_fail('unsupported_original_record');
  if(table=='companies'&&id!=from)_fail('scope_mismatch');
  final values=Map<String,dynamic>.from(p);
  if(values.containsKey('id')&&values['id']!=id)_fail('scope_mismatch');
  for(final key in ['company_id','companyId']){
   if(values.containsKey(key)){
    if(values[key]!=from)_fail('scope_mismatch');
    values[key]=to;
   }
  }
  if(_direct.contains(table)&&!values.containsKey('company_id'))_fail('scope_mismatch');
  if(table=='companies'&&values.containsKey('id'))values['id']=to;
  for(final key in _private[table]??const <String>{}){
   if(!outbound&&values[key]!=null&&values[key]!='')_fail('private_file_requires_upload');
   values.remove(key);
  }
  if(table=='sst_records'){
   if(values['type']!='OBSERVACAO_SEGURANCA')_fail('unsupported_original_record');
   values['payload']=outbound?NeonOriginalRondaCodec.outbound(values['payload']):NeonOriginalRondaCodec.mergeRemote(values['payload'],null);
  }
  // No implicit tombstones, binary fields, unknown nested data or local path fields.
  for(final e in values.entries){
   if(RegExp(r'(?:_path|_file|_base64)$',caseSensitive:false).hasMatch(e.key))_fail('private_file_requires_upload');
   if(e.value!=null&&e.value is! String&&e.value is! int&&e.value is! double)_fail('invalid_payload');
  }
  if(utf8.encode(jsonEncode(values)).length>45000)_fail('invalid_payload');
  return {...envelope,'id':table=='companies'?to:id,'companyId':to,'payload':values};
 }
 Map<String,dynamic> toCentral(Map<String,dynamic> original)=>_convert(original,outbound:true);
 Map<String,dynamic> toOriginal(Map<String,dynamic> central)=>_convert(central,outbound:false);
}
