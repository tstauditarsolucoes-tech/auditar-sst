"""Patch only the exact assembled original app; native behavior remains unchanged."""
from pathlib import Path
import sys, hashlib

root = Path(sys.argv[1])
expected = {'lib/database.dart': '44ba5e0c2efaceed371d64561b949f93c77ca001683dff48f244d7446c730a2c', 'lib/screens/signature_screen.dart': 'a7f16db0975228c66a2ad5c260e10e27dc8f79a9f3d911c6f3e794a5b0567ec1', 'lib/services/pdf_service.dart': 'db76d75ec4c5d00f1d2bb5b5eea60e3735bb15440550cc31221f3cca71e1bfc5', 'lib/services/styled_report_pdf_service.dart': '591f2cb079717c5dbe587710d9340040008a4edbb5aa4e98ef4222b8ae8cc30b', 'lib/neon_pilot/neon_original_inspection_insert_v1.dart': 'c8d5a5141ebd4e3f5075ecb9cb006b4465e11e2bbb80f3ec18b7c213eed2492f', 'lib/neon_pilot/neon_original_save_bridge_v1.dart': '180d3d0310430f95c97f0d93c8f297b963aed6ee27b3a748d3401d672bfe0461'}
for f,h in expected.items():
    if hashlib.sha256((root/f).read_bytes()).hexdigest()!=h: raise SystemExit('Source checkpoint mismatch: '+f)
def edit(path, pairs):
    f = root / path
    s = f.read_text(encoding='utf-8')
    for old,new in pairs:
        if s.count(old) != 1: raise SystemExit(f"Unexpected source anchor: {path}: {old[:90]}")
        s=s.replace(old,new,1)
    f.write_text(s,encoding='utf-8')

edit('lib/neon_pilot/neon_original_save_bridge_v1.dart', [
(" /// Preserve selected original signature bytes atomically", """ /// Clear the manifest in the same transaction as explicit unsigned emission.
 Future<void> saveUnsignedInspection({required String id,required OriginalFormWrite write})async{
  _check();if(!_ready)_fail('not_initialized');
  await outbox.db.transaction((tx)async{
   final versions=await _versions(tx,'inspections',id);
   await write(tx);
   await _storeSignatureManifest(tx,id,'[]');
   await _enqueueSaved(tx,'inspections',id,versions);
  });
 }
 /// Preserve selected original signature bytes atomically""")
])
edit('lib/neon_pilot/neon_original_inspection_insert_v1.dart', [
("import 'package:sqflite_common/sqlite_api.dart';", "import 'dart:typed_data';\nimport 'package:sqflite_common/sqlite_api.dart';"),
(" static bool _syncing=false;", """ static bool _syncing=false;
 /// Resolve signed bytes from the account/tenant-bound manifest and staging
 /// table, or the existing authorized media download. Never use a browser file path.
 static Future<Map<String,Uint8List>> readWebSignatures(Database db,String id)async{
  if(!neonOriginalWebProduction||!neonOriginalSignatureQa)throw StateError('Assinatura Web não habilitada.');
  final auth=NeonOriginalSession.auth;
  final rows=await db.query('inspections',where:'id=?',whereArgs:[id],limit:1);
  if(auth==null||rows.length!=1||rows.single['company_id'] is! String)throw StateError('Vistoria não autorizada.');
  final bridge=await _attach(db,auth,rows.single['company_id'] as String);
  try{
   await bridge.initialize();
   return await bridge.readInspectionSignatures(id,auth.transportFor(bridge.mapping.centralCompanyId),reader:originalSignatureReader(auth.epoch));
  }finally{bridge.close();}
 }"""),
("  String? where,List<Object?>? whereArgs,ConflictAlgorithm? conflictAlgorithm,", "  String? where,List<Object?>? whereArgs,ConflictAlgorithm? conflictAlgorithm,Map<String,Uint8List>? webSignatures,"),
("   final bytes=neonOriginalSignatureQa?await readOriginalInspectionSignatures(merged):null;", """   if(webSignatures!=null){
    if(!neonOriginalWebProduction||!neonOriginalSignatureQa||!neonOriginalSignatureUploadQa||
       merged['technician_signature_path']!=null||merged['responsible_signature_path']!=null)throw StateError('Assinatura Web fora do escopo autorizado.');
    final requiresSignature=merged['report_signature_mode']=='app';
    if(requiresSignature){
     if(!webSignatures.containsKey('technician')||
        ((merged['responsible_name'] as String?)?.trim().isNotEmpty==true&&!webSignatures.containsKey('responsible')))throw StateError('Assinatura obrigatória ausente.');
     final signatures=NeonOriginalInspectionSignatures(companyId:bridge.mapping.centralCompanyId,recordId:id,selected:webSignatures);
     await bridge.saveSignedInspection(id:id,signatures:signatures,write:write);
    }else{
     if(webSignatures.isNotEmpty||!const ['none','gov'].contains(merged['report_signature_mode']))throw StateError('Modo de assinatura inválido.');
     await bridge.saveUnsignedInspection(id:id,write:write);
    }
    return count;
   }
   final bytes=neonOriginalSignatureQa?await readOriginalInspectionSignatures(merged):null;""")
])
edit('lib/database.dart', [
("import 'dart:io';", "import 'dart:io';\nimport 'dart:typed_data';"),
("  Future<void> updateInspectionFinalData({", """  Future<Map<String,Uint8List>> readOriginalWebInspectionSignatures(String id) async =>
      NeonOriginalInspectionInsert.readWebSignatures(await database,id);

  Future<void> updateInspectionFinalData({"""),
("    String reportSignatureMode = 'app',\n    bool includeActionPlan = true,\n  }) async {", "    String reportSignatureMode = 'app',\n    bool includeActionPlan = true,\n    Map<String,Uint8List>? webSignatures,\n  }) async {"),
("      whereArgs: [inspectionId],\n    );\n  }\n\n  Future<void> updateInspectionReportPreferences", "      whereArgs: [inspectionId],\n      webSignatures: webSignatures,\n    );\n  }\n\n  Future<void> updateInspectionReportPreferences")
])
edit('lib/screens/signature_screen.dart', [
("import 'dart:io';", """import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/foundation.dart' show kIsWeb;
import '../neon_pilot/neon_original_session_v1.dart';
const bool _centralWebSignatures = kIsWeb && neonOriginalWebProduction;""".replace("const bool _centralWebSignatures = kIsWeb && neonOriginalWebProduction;", "")),
("class SignatureScreen extends StatefulWidget {", "const bool _centralWebSignatures = kIsWeb && neonOriginalWebProduction;\n\nclass SignatureScreen extends StatefulWidget {"),
("  bool loading = true;", """  bool loading = true;
  bool finishing = false;
  bool signatureLoadFailed = false;
  Map<String,Uint8List> existingWebSignatures = const {};"""),
("""        existingTechnicianSignaturePath =
            header['technician_signature_path'] as String?;
        existingResponsibleSignaturePath =
            header['responsible_signature_path'] as String?;""",
"""        if (_centralWebSignatures) {
          try {
            existingWebSignatures = await AppDatabase.instance.readOriginalWebInspectionSignatures(widget.inspectionId);
          } catch (_) {
            signatureLoadFailed = true;
          }
        } else {
          existingTechnicianSignaturePath = header['technician_signature_path'] as String?;
          existingResponsibleSignaturePath = header['responsible_signature_path'] as String?;
        }"""),
("  Future<void> _finish() async {\n    final technician", """  Future<void> _finish() async {
    if (!_centralWebSignatures) return _finishOriginal();
    if(finishing) return;
    setState(()=>finishing=true);
    try {
      await _finishOriginal();
    } catch (_) {
      if(mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content:Text('Não foi possível salvar a vistoria e as assinaturas. Tente novamente.')));
    } finally {
      if(mounted) setState(()=>finishing=false);
    }
  }
  Future<void> _finishOriginal() async {
    final technician"""),
("""    final hasExistingTechnician = _validExistingSignature(
      existingTechnicianSignaturePath,
    );
    final hasExistingResponsible = _validExistingSignature(
      existingResponsibleSignaturePath,
    );""",
"""    if (_centralWebSignatures && requiresAppSignature && signatureLoadFailed) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Não foi possível conferir as assinaturas anteriores. Reabra a vistoria e tente novamente.')));
      return;
    }
    final hasExistingTechnician = _centralWebSignatures
        ? existingWebSignatures.containsKey('technician') : _validExistingSignature(existingTechnicianSignaturePath);
    final hasExistingResponsible = _centralWebSignatures
        ? existingWebSignatures.containsKey('responsible') : _validExistingSignature(existingResponsibleSignaturePath);"""),
("""    final newTechnicianPath =
        requiresAppSignature ? await _saveSignature(technicianSignature) : null;""",
"""    final selectedWeb = <String,Uint8List>{};
    if (_centralWebSignatures && requiresAppSignature) {
      Future<Uint8List?> selected(String role,SignatureController controller) async =>
          controller.isEmpty ? existingWebSignatures[role] : await controller.toPngBytes(height:320,width:900);
      final tech=await selected('technician',technicianSignature);
      if(tech==null)throw StateError('Assinatura do técnico indisponível.');
      selectedWeb['technician']=tech;
      if(responsible.isNotEmpty){
        final resp=await selected('responsible',responsibleSignature);
        if(resp==null)throw StateError('Assinatura do responsável indisponível.');
        selectedWeb['responsible']=resp;
      }
    }
    final newTechnicianPath =
        !_centralWebSignatures && requiresAppSignature ? await _saveSignature(technicianSignature) : null;"""),
("        requiresAppSignature && responsible.isNotEmpty\n            ? await _saveSignature", "        !_centralWebSignatures && requiresAppSignature && responsible.isNotEmpty\n            ? await _saveSignature"),
("      includeActionPlan: includeActionPlan,\n    );", "      includeActionPlan: includeActionPlan,\n      webSignatures: _centralWebSignatures ? selectedWeb : null,\n    );"),
("    if (!_validExistingSignature(path)) {", """    final bytes = _centralWebSignatures ? existingWebSignatures[title.contains('técnico')?'technician':'responsible'] : null;
    if (_centralWebSignatures ? bytes == null : !_validExistingSignature(path)) {"""),
("          Image.file(\n            File(path!),", "          if (_centralWebSignatures && bytes != null) Image.memory(bytes,height:80,width:double.infinity,fit:BoxFit.contain) else Image.file(\n            File(path!),"),
("              title: 'Assinatura já registrada',", "              title: _centralWebSignatures ? 'Assinatura já registrada: $title' : 'Assinatura já registrada',"),
("          onPressed: generatingConclusion ? null : _finish,", "          onPressed: generatingConclusion || finishing ? null : _finish,")
])
# Scoped retrieval used by both existing PDF engines. When a signature is
# required it must not silently turn into a blank signature in the report.
for path,tech,resp in [
 ('lib/services/pdf_service.dart',"""    final technicianSignature = await _loadImage(
      header['technician_signature_path'] as String?,
    );
    final responsibleSignature = await _loadImage(
      header['responsible_signature_path'] as String?,
    );""",('technicianSignature','responsibleSignature','_loadImage','as String?')),
 ('lib/services/styled_report_pdf_service.dart',"""    final techSignature = await _fileImage(
      '${header['technician_signature_path'] ?? ''}',
    );
    final responsibleSignature = await _fileImage(
      '${header['responsible_signature_path'] ?? ''}',
    );""",('techSignature','responsibleSignature','_fileImage','string')),
]:
    a,b,loader,cast=resp
    native=lambda role: f"header['{role}_signature_path'] as String?" if cast=='as String?' else "'${header['"+role+"_signature_path'] ?? ''}'"
    replacement=f"""    final web = kIsWeb && neonOriginalWebProduction;
    final signed = (header['report_signature_mode'] ?? 'app') == 'app';
    final signatures = web && signed
        ? await db.readOriginalWebInspectionSignatures(inspectionId)
        : <String,Uint8List>{{}};
    if (web && signed && (!signatures.containsKey('technician') ||
        ('${{header['responsible_name'] ?? ''}}'.trim().isNotEmpty && !signatures.containsKey('responsible')))) {{
      throw StateError('Assinatura da vistoria indisponível. Confira a sincronização.');
    }}
    final {a} = web ? (signatures['technician']==null ? null : pw.MemoryImage(signatures['technician']!)) : await {loader}({native('technician')});
    final {b} = web ? (signatures['responsible']==null ? null : pw.MemoryImage(signatures['responsible']!)) : await {loader}({native('responsible')});"""
    edit(path,[("import 'dart:io';", "import 'dart:io';\nimport 'package:flutter/foundation.dart' show kIsWeb;\nimport '../neon_pilot/neon_original_session_v1.dart';"),(tech,replacement)])

print('ORIGINAL_WEB_SIGNATURE_EXPLICIT_BYTES_PATCH_OK')
