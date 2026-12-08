// QA evidence input for original Ronda PDF; only verified selected images.
import 'dart:convert';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'neon_original_ronda_codec_v1.dart';
import 'neon_sync_transport_v1.dart';

typedef RondaEvidenceReader=Future<Map<int,Uint8List>> Function(String recordId,List<Map<String,dynamic>> manifest);
class RondaReportEvidence {
 final String companyId;
 final bool Function() authorized;
 final RondaEvidenceReader reader;
 RondaReportEvidence({required this.companyId,required this.authorized,required this.reader});
 void _check(String company){
  if(company!=companyId||!authorized())throw const CentralSyncException('forbidden');
 }
 Future<List<Uint8List>> read(String company,String recordId,Map<String,dynamic> payload)async{
  _check(company);
  final safe=jsonDecode(NeonOriginalRondaCodec.outbound(jsonEncode(payload))) as Map<String,dynamic>;
  final raw=safe['photoAssets'];
  if(raw==null||raw is List&&raw.isEmpty){
   if(const ['photoPath','photoPath2'].any((k)=>(payload[k]?.toString()??'').trim().isNotEmpty)){
    throw const CentralSyncException('legacy_photo_requires_review');
   }
   return const [];
  }
  final manifest=(raw as List).map((x)=>Map<String,dynamic>.from(x as Map)).toList();
  manifest.sort((a,b)=>(a['slot'] as int).compareTo(b['slot'] as int));
  final photos=await reader(recordId,manifest.map((m)=>Map<String,dynamic>.of(m)).toList());
  _check(company);
  if(photos.length!=manifest.length)throw const CentralSyncException('media_integrity_error');
  final verified=<Uint8List>[];
  for(final m in manifest){
   final bytes=photos[m['slot']];
   if(bytes==null||bytes.length!=m['size']||sha256.convert(bytes).toString()!=m['sha256']){
    throw const CentralSyncException('media_integrity_error');
   }
   verified.add(Uint8List.fromList(bytes));
  }
  return List.unmodifiable(verified);
 }
}
