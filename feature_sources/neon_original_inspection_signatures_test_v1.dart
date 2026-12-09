import 'dart:convert';
import 'dart:typed_data';
import 'neon_original_inspection_signatures_v1.dart';
import 'neon_sync_transport_v1.dart';
const c='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa';
void check(bool b,String m){if(!b)throw StateError(m);}
void fails(void Function() fn,String code){
 try{fn();}on CentralSyncException catch(e){check(e.code==code,'expected '+code);return;}
 throw StateError('expected '+code);
}
void main(){
 final png=Uint8List.fromList([137,80,78,71,13,10,26,10,1]);
 final s=NeonOriginalInspectionSignatures(companyId:c,recordId:'inspection-1',selected:{'responsible':png,'technician':png});
 final r=NeonOriginalInspectionSignatures(companyId:c,recordId:'inspection-1',selected:{'technician':png,'responsible':png});
 check(s.signatures.first.role=='technician','roles ordered');
 check(s.signatures.first.assetId!=s.signatures.last.assetId,'roles separate');
 check(jsonEncode(s.manifest)==jsonEncode(r.manifest),'stable retry');
 check(s.manifest.every((m)=>!m.containsKey('path')&&!m.containsKey('bytes')),'private metadata');
 png[8]=2;
 check(s.signatures.first.bytes[8]==1,'frozen copy');
 final changed=NeonOriginalInspectionSignatures(companyId:c,recordId:'inspection-1',selected:{'technician':png});
 check(changed.signatures.first.assetId!=s.signatures.first.assetId,'immutable changed signature');
 fails((){NeonOriginalInspectionSignatures(companyId:c,recordId:'inspection-1',selected:{'unknown':png});},'invalid_scope');
 fails((){NeonOriginalInspectionSignatures(companyId:c,recordId:'ronda-1',selected:{'technician':png});},'invalid_scope');
 fails((){NeonOriginalInspectionSignatures(companyId:c,recordId:'inspection-1',selected:{'technician':Uint8List.fromList([1,2,3,4])});},'invalid_media');
 print('NEON_ORIGINAL_INSPECTION_SIGNATURES_QA_OK');
}
