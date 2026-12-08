import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'neon_ronda_report_evidence_v1.dart';
import 'neon_sync_transport_v1.dart';
void main(){
 test('PDF evidence ordered, exact integrity and no silent omission',()async{
  final a=Uint8List.fromList([255,216,255,1,255,217]),b=Uint8List.fromList([137,80,78,71,13,10,26,10,1]);
  Map<String,dynamic> m(int slot,Uint8List bytes)=>{'slot':slot,'assetId':slot==1?'aaaaaaaa-aaaa-8aaa-8aaa-aaaaaaaaaaaa':'bbbbbbbb-bbbb-8bbb-8bbb-bbbbbbbbbbbb','sha256':sha256.convert(bytes).toString(),'size':bytes.length,'mime':slot==1?'image/jpeg':'image/png'};
  final payload={'roundType':'RONDA_EXPRESSA','photoAssets':[m(2,b),m(1,a)]};
  var allowed=true,missing=false,corrupt=false,calls=0;
  final e=RondaReportEvidence(companyId:'qa',authorized:()=>allowed,reader:(id,rows)async{
   calls++;expect(id,'record');expect(rows.first['slot'],1);
   return {1:corrupt?Uint8List(a.length):a,if(!missing)2:b};
  });
  final images=await e.read('qa','record',payload);
  expect(images,[a,b]);images.first[0]=0;expect(a.first,255);
  missing=true;await expectLater(e.read('qa','record',payload),throwsA(isA<CentralSyncException>()));
  missing=false;corrupt=true;await expectLater(e.read('qa','record',payload),throwsA(isA<CentralSyncException>()));
  allowed=false;await expectLater(e.read('qa','record',payload),throwsA(isA<CentralSyncException>()));
  expect(calls,3);
  allowed=true;await expectLater(e.read('qa','record',{'roundType':'RONDA_EXPRESSA','photoPath':'old.jpg'}),throwsA(isA<CentralSyncException>()));
  expect(calls,3);
 });
}
