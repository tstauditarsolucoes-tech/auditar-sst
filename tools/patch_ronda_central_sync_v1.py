#!/usr/bin/env python3
"""Ronda Expressa na Central nova (homologação Fly, 29/12/2026).

Liga às telas originais a costura da Ronda que já existia no app
(NeonOriginalSaveBridge.saveNewRonda e rondaAssetAccepted) e o espaço privado
de fotos 'ronda-<id>' do servidor (migrações 064 e 065):

- item novo da Ronda vai para a Central com o manifesto das fotos; as fotos
  ficam numa fila privada e só sobem depois que a Central confirma o item;
- item já enviado: o texto (inclusive a revisão da IA) é atualizado e o
  manifesto das fotos é mantido;
- item anterior à sincronização continua só no aparelho, como sempre foi;
- o setor do item é cadastro só do aparelho e não vai para a Central (o nome
  do setor já está no item);
- PDF Padrão Auditar 3: foto do aparelho primeiro; a da Central só para item
  feito em outro aparelho.

Vale para as duas montagens (Web e Android/Windows). Sem
--dart-define=SST_NEON_ORIGINAL_RONDA_SYNC_QA=true nada muda. Cada âncora tem
de aparecer exatamente uma vez; senão nada é gravado. Arquivos com CRLF
continuam com CRLF.
"""
from pathlib import Path
import shutil
import sys

root = Path(sys.argv[1])
lib = root / 'lib'
pilot = lib / 'neon_pilot'
here = Path(__file__).resolve().parent / 'ronda_central_sync_v1'

bridge = pilot / 'neon_original_save_bridge_v1.dart'
if not bridge.is_file():
    raise SystemExit('Central seam missing: ' + str(bridge))
for path, marker in [
    (bridge, 'Future<void> saveNewRonda('),
    (bridge, 'Future<bool> rondaAssetAccepted('),
    (pilot / 'neon_browser_transport_v1.dart', 'Future<CentralResponse> uploadRondaPhoto('),
    (pilot / 'neon_external_photo_prepare_v1.dart', 'Uint8List prepareExternalPhoto('),
    (pilot / 'neon_original_ronda_codec_v1.dart', 'class NeonOriginalRondaCodec'),
]:
    if marker not in path.read_text(encoding='utf-8'):
        raise SystemExit(f'Expected seam not found in {path.name}: {marker}')
if (pilot / 'neon_original_ronda_sync_v1.dart').exists():
    raise SystemExit('Ronda Central sync already applied')

changes = {}
crlf = {}


def load(path):
    if path not in changes:
        raw = path.read_bytes().decode('utf-8')
        crlf[path] = '\r\n' in raw
        changes[path] = raw.replace('\r\n', '\n')
    return changes[path]


def replace(rel, old, new):
    path = lib / rel
    s = load(path)
    if s.count(old) != 1:
        raise SystemExit(f'Unexpected anchor {rel}: {old[:90]!r} ({s.count(old)})')
    changes[path] = s.replace(old, new, 1)


def after(rel, anchor, text):
    replace(rel, anchor, anchor + text)


# 1. Gravação original do item: passa pela Central quando é item da Ronda.
after('database.dart', "import 'package:sqflite/sqflite.dart';",
      "\nimport 'neon_pilot/neon_original_ronda_sync_v1.dart';")
replace('database.dart', """  Future<void> upsertSstRecord(SstRecord record) async {
    final db = await database;
    await db.insert(
""", """  Future<void> upsertSstRecord(SstRecord record) async {
    final db = await database;
    // Ronda Expressa na Central nova (homologação): o item passa pela Central.
    final rondaRow = record.toMap();
    if (neonOriginalRondaSyncQa && isExpressRoundRow(rondaRow)) {
      await NeonOriginalInspectionInsert.saveRonda(db, rondaRow, (executor) async {
        await executor.insert('sst_records', rondaRow, conflictAlgorithm: ConflictAlgorithm.replace);
      });
      return;
    }
    await db.insert(
""")

# 2. Costura da Central: Ronda ligada, gravação do item e envio das fotos na rodada.
insert = 'neon_pilot/neon_original_inspection_insert_v1.dart'
after(insert, "import 'neon_sync_transport_v1.dart';",
      "\nimport 'neon_original_ronda_sync_v1.dart';"
      "\nimport 'neon_original_ronda_upload_native_v1.dart'"
      "\n if (dart.library.js_interop) 'neon_original_ronda_upload_web_v1.dart';")
replace(insert,
        "  return NeonOriginalSaveBridge(mapping:map,outbox:outbox,authorized:authorized,isolatedQaCopy:true);",
        "  return NeonOriginalSaveBridge(mapping:map,outbox:outbox,authorized:authorized,isolatedQaCopy:true,allowRonda:neonOriginalRondaSyncQa);")
start_anchor = "      return await bridge.synchronizeOnce(auth.transportFor(company.id),"
end_anchor = ");\n     }finally{bridge.close();}"
s = load(lib / insert)
if s.count(start_anchor) != 1 or s.count(end_anchor) != 1:
    raise SystemExit('Unexpected synchronize shape in the Central seam')
start = s.index(start_anchor)
end = s.index(end_anchor, start)
s = (s[:start] + "      final synced=await bridge.synchronizeOnce(auth.transportFor(company.id),"
     + s[start + len(start_anchor):end]
     + ");\n      // Ronda: fotos dos itens que a Central já confirmou.\n"
       "      final rondaSent=neonOriginalRondaSyncQa&&await NeonOriginalRondaSync.sendStaged(bridge,auth.transportFor(company.id),originalRondaPhotoUpload(auth.epoch));\n"
       "      return synced||rondaSent;\n     }finally{bridge.close();}"
     + s[end + len(end_anchor):])
changes[lib / insert] = s
replace(insert, " static Future<int> insert(Database db,Map<String,Object?> row,",
        """ /// Ronda Expressa (homologação): o item e as fotos passam pela Central nova.
 static Future<void> saveRonda(Database db,Map<String,Object?> row,RondaOriginalWrite originalWrite)async{
  _requireQaSave();
  if(!neonOriginalQa||!neonOriginalRondaSyncQa)return originalWrite(db);
  final auth=NeonOriginalSession.auth,company=row['company_id'];
  if(auth==null||company is! String)throw StateError('Ronda sem empresa autorizada.');
  final bridge=await _attach(db,auth,company);
  try{
   await bridge.initialize();
   await NeonOriginalRondaSync.save(bridge,row,originalWrite);
  }finally{bridge.close();}
 }
 static Future<int> insert(Database db,Map<String,Object?> row,""")

# 3. Setor do item é cadastro só do aparelho: não vai nem volta pela Central.
replace('neon_pilot/neon_original_company_map_v1.dart',
        "  if(table=='sst_records'){\n   if(values['type']!='OBSERVACAO_SEGURANCA')_fail('unsupported_original_record');\n",
        "  if(table=='sst_records'){\n   if(values['type']!='OBSERVACAO_SEGURANCA')_fail('unsupported_original_record');\n"
        "   // Ronda na Central (20261229): o setor é cadastro só do aparelho; o nome já vai no item.\n"
        "   values.remove('sector_id');\n")

# 4. PDF Padrão Auditar 3: foto do aparelho primeiro; a da Central para item de outro aparelho.
pdf = 'services/ronda_standard3_pdf_service.dart'
after(pdf, "import '../neon_pilot/neon_ronda_report_evidence_v1.dart';",
      "\nimport '../neon_pilot/neon_original_ronda_sync_v1.dart' show rondaHasLocalPhotos;")
replace(pdf, "      if (evidenceReader != null) {\n        final verified = await evidenceReader.read(company.id, record.id, p);",
        "      // Ronda na Central: foto deste aparelho primeiro; a da Central só para item de outro aparelho.\n"
        "      if (evidenceReader != null && !rondaHasLocalPhotos(p)) {\n"
        "        final verified = await evidenceReader.read(company.id, record.id, p);")

for path, text in changes.items():
    path.write_bytes((text.replace('\n', '\r\n') if crlf[path] else text).encode('utf-8'))

for name in ('neon_original_ronda_sync_v1.dart', 'neon_original_ronda_photo_read_native_v1.dart',
             'neon_original_ronda_upload_native_v1.dart', 'neon_original_ronda_upload_web_v1.dart'):
    shutil.copyfile(here / name, pilot / name)
# A Ronda da Web (patch_express_round_web_v1.py) só existe na montagem da Web.
web_photos = lib / 'services' / 'express_round_web_photos_v1.dart'
reader = 'neon_original_ronda_photo_read_web_v1.dart' if web_photos.is_file() else 'neon_original_ronda_photo_read_web_stub_v1.dart'
shutil.copyfile(here / reader, pilot / 'neon_original_ronda_photo_read_web_v1.dart')
(root / 'test').mkdir(exist_ok=True)
shutil.copyfile(here / 'sst_ronda_central_sync_v1_test.dart', root / 'test' / 'sst_ronda_central_sync_v1_test.dart')

print('RONDA_CENTRAL_SYNC_PATCHED', 'web' if web_photos.is_file() else 'native',
      ', '.join(sorted(str(p.relative_to(root)) for p in changes)))
