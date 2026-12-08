// The existing Ronda uses sst_records.payload as a JSON string.
// Keep the original content and identifiers; remove only device-local photo
// paths from the outbound copy. Actual image transfer is a separate service.
import 'dart:convert';
import 'neon_sync_transport_v1.dart';
Never _fail(String code)=>throw CentralSyncException(code);
class NeonOriginalRondaCodec {
 static const _paths={'photoPath','photoPath2'};
 static Map<String,dynamic> _parse(Object? raw){
  if(raw is! String||utf8.encode(raw).length>45000)_fail('invalid_ronda_payload');
  try{
   final p=jsonDecode(raw);
   if(p is! Map<String,dynamic>||p['roundType']!='RONDA_EXPRESSA')_fail('invalid_ronda_payload');
   return p;
  }on CentralSyncException{rethrow;}catch(_){_fail('invalid_ronda_payload');}
 }
 static void _validate(Object? v,[int depth=0]){
  if(depth>16)_fail('invalid_ronda_payload');
  if(v is Map){
   for(final e in v.entries){
    if(e.key is! String||RegExp(r'path|base64|token|password|sync.?key|credential',caseSensitive:false).hasMatch(e.key as String))_fail('private_file_requires_upload');
    _validate(e.value,depth+1);
   }
  }else if(v is List){for(final item in v){_validate(item,depth+1);}}
  else if(v is String){
   if(RegExp(r'^(?:file:|content:|data:|[a-z]:[\\/]|/storage/|/data/user/|/Users/|/home/)',caseSensitive:false).hasMatch(v.trim()))_fail('private_file_requires_upload');
  }else if(v!=null&&v is! num&&v is! bool){_fail('invalid_ronda_payload');}
 }
 static String outbound(Object? raw){
  final p=_parse(raw);
  for(final key in _paths){p.remove(key);}
  _validate(p);
  return jsonEncode(p);
 }
 // Preserve local evidence references when an authorized remote edit updates
 // technical text. Do not accept a remote device's filesystem paths.
 static String mergeRemote(Object? raw,Object? existing){
  final p=_parse(raw);_validate(p);
  if(existing!=null){
   final local=_parse(existing);
   if(local['roundId']!=p['roundId'])_fail('scope_mismatch');
   for(final key in _paths){
    final path=local[key];
    if(path!=null&&path is! String)_fail('invalid_ronda_payload');
    if(path is String)p[key]=path;
   }
  }
  return jsonEncode(p);
 }
}
