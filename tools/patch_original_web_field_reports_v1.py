#!/usr/bin/env python3
"""Adapt the assembled original technical reports to browser-local evidence.
Never run on native release branches. All new media paths are explicitly Web-only.
"""
from pathlib import Path
import sys

root=Path(sys.argv[1]); source=Path(__file__).resolve().parent/'web_field_reports_v1'
if not (root/'lib/screens/sst_report_center_screen.dart').is_file(): raise SystemExit('Original report center missing')
changes={}
def replace(file, old, new):
    path=root/'lib'/file
    s=changes.get(path,path.read_text(encoding='utf-8'))
    if s.count(old)!=1: raise SystemExit(f'Unexpected anchor {file}: {old[:85]} ({s.count(old)})')
    changes[path]=s.replace(old,new,1)
def add_import(file, anchor, imp): replace(file,anchor,anchor+'\n'+imp)
report='screens/sst_report_center_screen.dart'
add_import(report,"import 'dart:io';", "import '../services/sst_field_web_media_v1.dart';\nimport '../neon_pilot/neon_external_photo_prepare_v1.dart';")
replace(report,'  bool get canEdit=>authorized&&!archiving;', '''  bool get canEdit=>authorized&&!archiving;
  SstFieldWebMedia get _webMedia=>SstFieldWebMedia(ownerUser!,widget.company.id,widget.model.kind.name);''')
replace(report,'      final folder=await _mediaFolder();\n      final timestamp=', '''      if(sstWebFoundation.kIsWeb){
        if(await file.length()>12*1024*1024)throw StateError('Selecione uma imagem de até 12 MB.');
        final bytes=await sstWebFoundation.compute(prepareExternalPhoto,await file.readAsBytes());
        if(!mounted||!canEdit||draft.answer(question.id).photoPaths.length>=2)return;
        final path=await _webMedia.save(bytes);
        if(!mounted||!canEdit)return;
        final now=draft.answer(question.id);
        if(now.photoPaths.length>=2)return;
        _update(draft.update(question.id,now.copyWith(photoPaths:[...now.photoPaths,path])));
        return;
      }
      final folder=await _mediaFolder();
      final timestamp=''')
replace(report,"        final folder=await _mediaFolder();\n        final path=folder.path+'/assinatura_'+", """        if(sstWebFoundation.kIsWeb){
          final path=await _webMedia.save(bytes);
          if(mounted&&canEdit)_update(draft.copyWith(signaturePath:path));
          return;
        }
        final folder=await _mediaFolder();
        final path=folder.path+'/assinatura_'+""")
replace(report,'        companyId:widget.company.id,draft:draft);','        companyId:widget.company.id,draft:draft,webOwnerUser:ownerUser);')
replace(report,'child:Image.file(File(path),fit:BoxFit.cover,','child:sstWebFoundation.kIsWeb?_webMedia.preview(path):Image.file(File(path),fit:BoxFit.cover,')
# Make the existing report centre discoverable directly from the Web home: no new report format.
replace(report,'/// Entrada única, vinculada à empresa atual, sem criar base de dados paralela.', '''/// Web shortcut to the existing company-scoped report centre.
class SstFieldReportCompanyPicker extends StatefulWidget {
 const SstFieldReportCompanyPicker({super.key});
 @override State<SstFieldReportCompanyPicker> createState()=>_SstFieldReportCompanyPickerState();
}
class _SstFieldReportCompanyPickerState extends State<SstFieldReportCompanyPicker>{
 late final String user=AppDatabase.activeUserId;
 late final Future<List<Company>> companies=AppDatabase.instance.getCompanies();
 bool get authorized=>user.isNotEmpty&&user==AppDatabase.activeUserId&&AuthService.isSignedIn
   &&(AuthService.isAdmin||AuthService.currentUser?.role.toLowerCase()=='tecnico');
 @override Widget build(BuildContext context)=>Scaffold(
  appBar:AppBar(title:const Text('Central de Relatórios SST')),
  body:FutureBuilder<List<Company>>(future:companies,builder:(context,snapshot){
   if(!authorized)return const Center(child:Text('Entre novamente na sua conta.'));
   if(snapshot.hasError)return const Center(child:Text('Não foi possível listar as empresas.'));
   if(!snapshot.hasData)return const Center(child:CircularProgressIndicator());
   final list=snapshot.data!.where((c)=>AuthService.canAccessCompany(c.id)).toList();
   if(list.isEmpty)return const Center(child:Text('Nenhuma empresa disponível neste acesso.'));
   return ListView(padding:const EdgeInsets.all(16),children:[
    const Text('Escolha a empresa'),
    for(final company in list)Card(child:ListTile(leading:const Icon(Icons.business_outlined),title:Text(company.name),trailing:const Icon(Icons.chevron_right),onTap:(){
     if(authorized&&AuthService.canAccessCompany(company.id))Navigator.of(context).push(MaterialPageRoute<void>(builder:(_)=>SstReportCenterScreen(company:company)));
    })),
   ]);
  }));
}

/// Entrada única, vinculada à empresa atual, sem criar base de dados paralela.''')
home='screens/home_screen.dart'
add_import(home,"import 'quick_visit_screen.dart';","import 'sst_report_center_screen.dart';")
replace(home,"  List<_ModuleData> get _modules => [", """  bool get _showWebFieldReports=>sstWebFoundation.kIsWeb&&AuthService.isSignedIn
      &&(AuthService.isAdmin||AuthService.currentUser?.role.toLowerCase()=='tecnico');

  List<_ModuleData> get _modules => [""")
# Append the new module: keep every original tile at its existing index in
# the scrollable sidebar, and never push checklist/history tiles further down.
replace(home,"  ];\n\n  List<_ModuleData> get _desktopMainModules", """    if(_showWebFieldReports)
      _ModuleData(title:'Central de Relatórios SST',tutorialId:'structured_reports',
        subtitle:'Modelos técnicos, investigação guiada e documentos operacionais',
        icon:Icons.library_books_outlined,color:AuditarBrand.greenDark,
        page:()=>const SstFieldReportCompanyPicker()),
  ];

  List<_ModuleData> get _desktopMainModules""")
# In the compact/mobile workspace give a visible, independent route to the
# picker without inserting an item into the old navigation sequence.
replace(home,"        Card(\n          child: ListTile(\n            leading: const Icon(Icons.forum_outlined),", """        if(_showWebFieldReports)
          Card(child:ListTile(
            leading:const Icon(Icons.library_books_outlined),
            title:const Text('Central de Relatórios SST'),
            subtitle:const Text('Modelos técnicos e investigação guiada'),
            trailing:const Icon(Icons.chevron_right),
            onTap:()=>_open(const SstFieldReportCompanyPicker()),
          )),
        Card(
          child: ListTile(
            leading: const Icon(Icons.forum_outlined),""")
# Desktop: independent accessible action inside the existing main banner.
# The sidebar stays at its original height and order.
replace(home,"                          const Text(\n                            'Carteira geral com prioridades de todas as empresas',", """                          if(_showWebFieldReports)...[
                            FilledButton.tonalIcon(
                              onPressed:()=>_open(const SstFieldReportCompanyPicker()),
                              icon:const Icon(Icons.library_books_outlined),
                              label:const Text('Central de Relatórios SST'),
                            ),
                            const SizedBox(height:8),
                          ],
                          const Text(
                            'Carteira geral com prioridades de todas as empresas',""")
pdf='services/sst_report_center_pdf.dart'
add_import(pdf,"import 'dart:typed_data';","import 'package:flutter/foundation.dart' show kIsWeb;\nimport 'sst_field_web_media_v1.dart';")
replace(pdf,'static Future<pw.MemoryImage?> _storedImage(String path) async {','static Future<pw.MemoryImage?> _storedImage(String path,SstFieldWebMedia? webMedia) async {')
replace(pdf,'      final file=File(path);','      if(kIsWeb){\n        if(webMedia==null)return null;\n        return pw.MemoryImage(await webMedia.read(path));\n      }\n      final file=File(path);')
replace(pdf,'    required SstFieldDraft draft,\n  }) async {','    required SstFieldDraft draft,\n    String? webOwnerUser,\n  }) async {\n    final webMedia=kIsWeb?SstFieldWebMedia(webOwnerUser??\'\',companyId,draft.kind.name):null;\n    if(webMedia!=null&&!webMedia.authorized)throw StateError(\'Conta ou empresa não autorizada.\');')
replace(pdf,'_storedImage(p);','_storedImage(p,webMedia);')
replace(pdf,'_storedImage(draft.signaturePath);','_storedImage(draft.signaturePath,webMedia);')
history='screens/sst_report_center_history_screen.dart'
add_import(history,"import 'dart:io';","import 'package:flutter/foundation.dart' show kIsWeb;\nimport '../services/sst_field_web_media_v1.dart';")
replace(history,'companyId:widget.company.id,draft:value);','companyId:widget.company.id,draft:value,webOwnerUser:widget.userId);')
replace(history,'child:Image.file(File(path),fit:BoxFit.contain,','child:kIsWeb?SstFieldWebMedia(widget.userId,widget.company.id,widget.kind.name).preview(path,fit:BoxFit.contain):Image.file(File(path),fit:BoxFit.contain,')
ai='screens/sst_accident_photo_ai.dart'
add_import(ai,"import 'dart:io';","import '../services/sst_field_web_media_v1.dart';\nimport 'dart:typed_data';")
replace(ai,'      for (final path in photos) {\n        final file = File(path);','''      final webPhotos=<Uint8List>[];
      for (final path in photos) {
        if(sstWebFoundation.kIsWeb){
          webPhotos.add(await SstFieldWebMedia(account,companyId,'incident').read(path));
          continue;
        }
        final file = File(path);''')
replace(ai,'        secondPhotoPath: photos.length > 1 ? photos[1] : null,','''        secondPhotoPath: photos.length > 1 ? photos[1] : null,
        neonPhotoBytes: webPhotos.isEmpty?null:webPhotos.first,
        neonSecondPhotoBytes: webPhotos.length>1?webPhotos[1]:null,''')
replace(ai,'                  secondary: Image.file(\n                    File(widget.photoPaths[index]),','''                  secondary: sstWebFoundation.kIsWeb?SizedBox(width:72,height:60,child:SstFieldWebMedia(_boundUserId,widget.company.id,'incident').preview(widget.photoPaths[index])):Image.file(
                    File(widget.photoPaths[index]),''')
replace(ai,'    if (!authorized || busy || !privacyAccepted || photos.isEmpty) return;', '''    if (!authorized || busy || !privacyAccepted || photos.isEmpty) return;
    if(sstWebFoundation.kIsWeb&&!const bool.fromEnvironment('SST_WEB_FIELD_REPORT_AI_QA'))return;''')
replace(ai,'            FilledButton.icon(\n              onPressed: authorized && !busy && privacyAccepted &&', '''            if(sstWebFoundation.kIsWeb&&!const bool.fromEnvironment('SST_WEB_FIELD_REPORT_AI_QA'))
              const Text('Análise online ainda não habilitada neste ambiente. Continue a investigação manualmente.'),
            FilledButton.icon(
              onPressed: (!sstWebFoundation.kIsWeb||const bool.fromEnvironment('SST_WEB_FIELD_REPORT_AI_QA'))&&authorized && !busy && privacyAccepted &&''')
# Apply only after every source anchor has passed. Copy the independent adapter and test.
for path,content in changes.items():path.write_text(content,encoding='utf-8')
for src,dst in [('sst_field_web_media_v1.dart','lib/services/sst_field_web_media_v1.dart'),('sst_field_web_media_v1_test.dart','test/sst_field_web_media_v1_test.dart')]:
    (root/dst).write_text((source/src).read_text(encoding='utf-8'),encoding='utf-8')
print('WEB_FIELD_REPORTS_PATCH_OK',len(changes))
