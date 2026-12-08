import 'dart:convert';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:pdf/widgets.dart' as pw;
import 'package:sst_browser_contract_qa/models.dart';
import 'package:sst_browser_contract_qa/services/ronda_standard3_pdf_service.dart';
import 'package:sst_browser_contract_qa/neon_pilot/neon_ronda_report_evidence_v1.dart';
import 'package:sst_browser_contract_qa/neon_pilot/neon_sync_transport_v1.dart';

Uint8List photo(int r,int g,int b){
 final image=img.Image(width:40,height:30,numChannels:3);
 img.fill(image,color:img.ColorRgb8(r,g,b));
 return Uint8List.fromList(img.encodePng(image));
}
void main(){
 TestWidgetsFlutterBinding.ensureInitialized();
 test('original Auditar 3 emits PDF with two verified images without native files',()async{
  const company=Company('qa-company','Empresa ficticia QA',cnpj:'00.000.000/0000-00');
  final a=photo(220,30,30),b=photo(20,170,30);
  Map<String,dynamic> entry(int slot,Uint8List bytes)=>{'slot':slot,'assetId':slot==1?'aaaaaaaa-aaaa-8aaa-8aaa-aaaaaaaaaaaa':'bbbbbbbb-bbbb-8bbb-8bbb-bbbbbbbbbbbb','sha256':sha256.convert(bytes).toString(),'size':bytes.length,'mime':'image/png'};
  final record=SstRecord('qa-record','Teste de evidencia','Alta',DateTime(2026,12,8),{'roundType':'RONDA_EXPRESSA','observationKind':'Não conformidade','description':'Registro sintético.','recommendation':'Correção de teste.','photoAssets':[entry(1,a),entry(2,b)]});
  var calls=0,missing=false;
  final evidence=RondaReportEvidence(companyId:company.id,authorized:()=>true,reader:(id,manifest)async{
   calls++;expect(id,record.id);expect(manifest.length,2);return {1:a,if(!missing)2:b};
  });
  // A real deterministic synthetic logo; no missing Flutter asset channel.
  var logoReads=0;
  Future<pw.MemoryImage?> logo(String path)async{
   logoReads++;
   return pw.MemoryImage(photo(40,60,80));
  }
  print('QA_PDF_START');
  final data=await RondaStandard3PdfService.generate(company:company,records:[record],conclusion:'Conclusão de teste.',neonEvidence:evidence,neonAssetLoader:logo).timeout(const Duration(seconds:40));
  print('QA_PDF_BYTES: '+data.length.toString());
  expect(logoReads,1);
  expect(ascii.decode(data.take(5).toList()),'%PDF-');
  expect(RegExp(r'/Subtype\s*/Image\b').allMatches(latin1.decode(data)).length,greaterThanOrEqualTo(2));
  expect(calls,1);
  missing=true;
  print('QA_PDF_MISSING_EVIDENCE_START');
  await expectLater(RondaStandard3PdfService.generate(company:company,records:[record],neonEvidence:evidence,neonAssetLoader:logo).timeout(const Duration(seconds:15)),throwsA(isA<CentralSyncException>().having((e)=>e.code,'code','media_integrity_error')));
 },timeout:const Timeout(Duration(seconds:65)));
}
