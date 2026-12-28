#!/usr/bin/env python3
"""Sync the technician's documents (APR, PT, AR, PET NR-33, field reports,
drawn signatures and the activity plan) between the devices of one account.

Applies to the assembled original app (Web and native homologation builds).
Inert unless built with --dart-define=SST_TECH_DOCUMENTS_SYNC=true and signed
in to the Central. Every anchor must match exactly once, or nothing is written.
"""
from pathlib import Path
import shutil
import sys

root = Path(sys.argv[1])
here = Path(__file__).resolve().parent / 'technical_documents_v1' / 'app'
lib = root / 'lib'
if not (lib / 'services/sst_risk_documents_models.dart').is_file():
    raise SystemExit('Original documents missing')
changes = {}


def replace(file, old, new):
    path = lib / file
    s = changes.get(path, path.read_text(encoding='utf-8'))
    if s.count(old) != 1:
        raise SystemExit(f'Unexpected anchor {file}: {old[:80]!r} ({s.count(old)})')
    changes[path] = s.replace(old, new, 1)


def after(file, anchor, text):
    replace(file, anchor, anchor + text)


IMPORT = "\nimport '../services/sst_document_sync_app_v1.dart';"

# Session client: one closed method for the technician's own documents.
replace('neon_pilot/neon_device_auth_v1.dart',
        '  // Unified company follow-up and existing treatment history; read-only.\n',
        r'''  // Documentos técnicos do próprio técnico entre os seus aparelhos.
  Future<Map<String,dynamic>> technicalDocuments(String companyId,String mode,{int? since,Map<String,dynamic>? data,String? sha256})async{
    final t=_token,p=_profile,g=_generation;
    bool allowed(DeviceProfile? profile)=>profile!=null&&const ['admin','tecnico'].contains(profile.role)&&
      profile.companies.any((c)=>c.id==companyId&&const ['technician','auditar_admin'].contains(c.role));
    if(t==null||p==null||!allowed(p))_denied('forbidden');
    if(!_companyUuid.hasMatch(companyId)||!const ['pull','push','upload','download'].contains(mode)||
      (mode=='pull')!=(since!=null)||(mode=='push'||mode=='upload')!=(data!=null)||(mode=='download')!=(sha256!=null)||
      (since!=null&&(since<0||since>9007199254740991))||(sha256!=null&&!RegExp(r'^[0-9a-f]{64}$').hasMatch(sha256)))_denied('invalid_request');
    _claims(t);
    final base='/api/v1/technical-documents/companies/'+companyId;
    final path=mode=='pull'||mode=='push'?base+'/entries':mode=='upload'?base+'/media':base+'/media/'+sha256!;
    final body=data==null?null:jsonEncode(data);
    if(body!=null&&utf8.encode(body).length>(mode=='upload'?1900000:1048576))_denied('invalid_request');
    try{
      final r=await _request(mode=='pull'||mode=='download'?'GET':'POST',path,t,body,external:true,query:mode=='pull'?{'since':since.toString()}:null);
      if(g!=_generation||_profile?.account!=p.account||!allowed(_profile))_denied('session_closed');
      return r;
    }on CentralSyncException catch(e){
      if(g==_generation&&e.code=='authentication_required')logout();
      rethrow;
    }
  }
  // Unified company follow-up and existing treatment history; read-only.
''')

# Every local save of these documents is noted for sending (never blocks the save).
after('database.dart', "import 'package:sqflite/sqflite.dart';", "\nimport 'services/sst_document_sync_app_v1.dart';")
replace('database.dart', """  Future<void> setSetting(String key, String value) async {
    final db = await database;
    await db.insert('app_settings', {
      'key': key,
      'value': value,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }""", """  Future<void> setSetting(String key, String value) async {
    final db = await database;
    await db.insert('app_settings', {
      'key': key,
      'value': value,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    await SstDocumentSyncApp.afterLocalWrite(db, key);
  }""")

# Before each document screen reads its local copy: send, receive, apply.
risk = 'screens/sst_risk_documents_screen.dart'
after(risk, "import '../services/sst_document_signature_models.dart';", IMPORT)
replace(risk, """    final uid = AppDatabase.activeUserId.toString();
    try {
      final current = await store.load(uid, widget.company.id, widget.kind);""",
        """    await SstDocumentSyncApp.beforeOpen(widget.company.id, [
      'risk/' + widget.kind.name + '/', 'sign/risk_' + widget.kind.name + '/', 'plan/']);
    if (!mounted) return;
    final uid = AppDatabase.activeUserId.toString();
    try {
      final current = await store.load(uid, widget.company.id, widget.kind);""")
pet = 'screens/sst_pet_nr33_screen.dart'
after(pet, "import '../services/sst_document_signature_models.dart';", IMPORT)
replace(pet, """    final uid = AppDatabase.activeUserId.toString();
    try {
      final value = await store.load(uid, widget.company.id);""",
        """    await SstDocumentSyncApp.beforeOpen(widget.company.id, const ['pet/', 'sign/pet_nr33/', 'plan/']);
    if (!mounted) return;
    final uid = AppDatabase.activeUserId.toString();
    try {
      final value = await store.load(uid, widget.company.id);""")
guide = 'screens/sst_activity_guide_screen.dart'
after(guide, "import '../services/sst_activity_guide_models.dart';", IMPORT)
replace(guide, """    final uid = AppDatabase.activeUserId.toString();
    try {
      final saved = await store.load(uid, widget.company.id);""",
        """    await SstDocumentSyncApp.beforeOpen(widget.company.id, const ['plan/']);
    if (!mounted) return;
    final uid = AppDatabase.activeUserId.toString();
    try {
      final saved = await store.load(uid, widget.company.id);""")
report = 'screens/sst_report_center_screen.dart'
after(report, "import 'sst_accident_photo_ai.dart';", IMPORT)
replace(report, """    final uid=AppDatabase.activeUserId.toString();
    try {
      final current=await SstFieldDraftStore.load(""",
        """    await SstDocumentSyncApp.beforeOpen(widget.company.id,['field/'+widget.model.kind.name+'/']);
    if(!mounted)return;
    final uid=AppDatabase.activeUserId.toString();
    try {
      final current=await SstFieldDraftStore.load(""")
# The texts that said these documents never leave the device.
replace(report, """          'Fotos arquivadas permanecem neste dispositivo. '
          'Nenhuma informação será enviada à Central Online.'),""",
        """          'Fotos e assinatura seguem com a visita para os outros '
          'aparelhos da sua conta. Nada é publicado para o cliente.'),""")
replace('screens/sst_document_signature_panel.dart', """        const Text('A assinatura manual fica apenas neste dispositivo. '
          'Não há certificação ICP-Brasil, trilha de auditoria confiável '
          'ou sincronização neste protótipo.',""",
        """        const Text('A assinatura manual acompanha o documento nos aparelhos '
          'da sua conta. Não há certificação ICP-Brasil nem trilha de '
          'auditoria confiável neste protótipo.',""")

for path, text in changes.items():
    path.write_text(text, encoding='utf-8')
services = lib / 'services'
for name in ['sst_document_sync_v1.dart', 'sst_document_sync_app_v1.dart']:
    shutil.copyfile(here / name, services / name)
# Web keeps field-report images in the browser store of the Web reports patch.
web = (services / 'sst_field_web_media_v1.dart').is_file()
shutil.copyfile(here / ('sst_document_sync_web_media_v1.dart' if web else 'sst_document_sync_native_media_v1.dart'),
                services / 'sst_document_sync_web_media_v1.dart')
(root / 'test').mkdir(exist_ok=True)
shutil.copyfile(here / 'sst_document_sync_v1_test.dart', root / 'test/sst_document_sync_v1_test.dart')
print(f'technical documents sync applied ({"web" if web else "native"} media)')
