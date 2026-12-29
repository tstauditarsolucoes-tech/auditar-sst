#!/usr/bin/env python3
"""Ronda Expressa on the Fly homologation Web (20261229).

Web chain only, after the field-report Web patch (which installs
lib/services/sst_field_web_media_v1.dart) and before the layout patch. The
browser has no app folder: the round draft stays in the browser's local database
and the photos in the Web local media store of this account and company (kind
'ronda'); the PDF reads them from there. On Android and Windows the helpers keep
the original file calls. Every anchor must match exactly the expected times.
"""
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent / 'express_round_web_v1'


def _read(path: Path):
    raw = path.read_bytes().decode('utf-8')
    crlf = '\r\n' in raw
    return (raw.replace('\r\n', '\n') if crlf else raw), crlf


def replace(path: Path, old: str, new: str, count: int = 1) -> None:
    # Keep each file's own line endings (some original files use CRLF).
    text, crlf = _read(path)
    found = text.count(old)
    if found != count:
        raise SystemExit(f'{path}: expected {count} anchor(s), found {found}: {old[:80]!r}')
    text = text.replace(old, new)
    path.write_bytes((text.replace('\n', '\r\n') if crlf else text).encode('utf-8'))


WEB_BYTES = 'sstWebFoundation.kIsWeb ? await expressRoundPhotoBytesOrNull({path}, widget.company.id) : null'


def main(root: Path) -> None:
    lib = root / 'lib'
    helper = lib / 'services' / 'express_round_web_photos_v1.dart'
    if helper.exists():
        raise SystemExit(f'{helper}: already patched')
    media = lib / 'services' / 'sst_field_web_media_v1.dart'
    if not media.exists():
        raise SystemExit(f'{media}: run patch_original_web_field_reports_v1.py first')
    helper.write_text((HERE / 'express_round_web_photos_v1.dart').read_text(encoding='utf-8'), encoding='utf-8')
    replace(media, "const ['nr12','nr18','nr10','nr35','incident'].contains(kind)",
            "const ['nr12','nr18','nr10','nr35','incident','ronda'].contains(kind)")

    draft = lib / 'services' / 'express_round_draft_storage.dart'
    replace(draft, "import 'package:path_provider/path_provider.dart';\n",
            "import 'package:path_provider/path_provider.dart';\n"
            "import 'package:flutter/foundation.dart' show kIsWeb;\n"
            "import 'express_round_web_photos_v1.dart' show ExpressRoundWebDraftStore;\n")
    web_note = "    // Web (20261229): no app folder in the browser; same document in its local database.\n"
    replace(draft, "  }) async {\n    final target = await _file(companyId, roundId, root: root);\n    await target.parent.create(recursive: true);\n",
            "  }) async {\n" + web_note +
            "    if (kIsWeb && root == null) return ExpressRoundWebDraftStore.local.save(companyId, roundId, draft);\n"
            "    final target = await _file(companyId, roundId, root: root);\n    await target.parent.create(recursive: true);\n")
    replace(draft, "  }) async {\n    final target = await _file(companyId, roundId, root: root);\n    final backup = File(target.path + '.bak');\n",
            "  }) async {\n" + web_note +
            "    if (kIsWeb && root == null) return ExpressRoundWebDraftStore.local.load(companyId, roundId);\n"
            "    final target = await _file(companyId, roundId, root: root);\n    final backup = File(target.path + '.bak');\n")
    replace(draft, "  }) async {\n    final target = await _file(companyId, roundId, root: root);\n    for (final path in [\n",
            "  }) async {\n" + web_note +
            "    if (kIsWeb && root == null) return ExpressRoundWebDraftStore.local.clear(companyId, roundId);\n"
            "    final target = await _file(companyId, roundId, root: root);\n    for (final path in [\n")

    screen = lib / 'screens' / 'express_round_screen.dart'
    replace(screen, "import '../services/device_sync_service.dart';\n",
            "import '../services/device_sync_service.dart';\n"
            "import '../services/express_round_web_photos_v1.dart';\n")
    replace(screen, "        path.isNotEmpty &&\n        File(path).existsSync() &&\n        File(path).lengthSync() > 0;\n",
            "        path.isNotEmpty &&\n        expressRoundPhotoUsable(path);\n")
    replace(screen, "        secondPath.isNotEmpty &&\n        File(secondPath).existsSync() &&\n        File(secondPath).lengthSync() > 0;\n",
            "        secondPath.isNotEmpty &&\n        expressRoundPhotoUsable(secondPath);\n")
    replace(screen, "    final persisted = await StorageService.persistImage(\n      image.path,\n      folder: 'rondas_expressas',\n    );\n",
            "    // Web (20261229): the photo goes to this browser's local store; native keeps the file copy.\n"
            "    final String persisted;\n"
            "    try {\n"
            "      persisted = await persistExpressRoundPhoto(image, widget.company.id);\n"
            "    } catch (e) {\n"
            "      if (mounted) _message(e.toString().replaceFirst('Bad state: ', ''));\n"
            "      return;\n"
            "    }\n")
    replace(screen, "      if (!File(persisted).existsSync() || File(persisted).lengthSync() == 0) {\n",
            "      if (!expressRoundPhotoUsable(persisted)) {\n")
    replace(screen, "!File(path).existsSync()", "!expressRoundPhotoExists(path)", count=4)
    replace(screen, "path.isNotEmpty && File(path).existsSync()", "path.isNotEmpty && expressRoundPhotoExists(path)")
    replace(screen, "child: Image.file(\n                                        File(path),\n",
            "child: expressRoundPhotoImage(\n                                        path, widget.company.id,\n")
    replace(screen, "if (photoPath.isNotEmpty && File(photoPath).existsSync()) ...[",
            "if (photoPath.isNotEmpty && expressRoundPhotoExists(photoPath)) ...[")
    replace(screen, "              child: Image.file(\n                File(photoPath),\n",
            "              child: expressRoundPhotoImage(\n                photoPath, widget.company.id,\n")
    replace(screen, "              File(secondPhotoPath).existsSync()) ...[",
            "              expressRoundPhotoExists(secondPhotoPath)) ...[")
    replace(screen, "              child: Image.file(\n                File(secondPhotoPath),\n",
            "              child: expressRoundPhotoImage(\n                secondPhotoPath, widget.company.id,\n")
    # A Web reference is not a file: the old media queue would try to read it.
    replace(screen, "      if (photoPath.trim().isNotEmpty) {\n        await MediaSyncService.registerRoundPhoto(\n",
            "      if (photoPath.trim().isNotEmpty && !sstWebFoundation.kIsWeb) {\n        await MediaSyncService.registerRoundPhoto(\n")
    replace(screen, "  Future<void> _publishCloudRoundDraft({bool showMessage = false}) async {\n    _cloudDraftTimer?.cancel();\n",
            "  Future<void> _publishCloudRoundDraft({bool showMessage = false}) async {\n    _cloudDraftTimer?.cancel();\n"
            "    // Web (20261229): the draft stays in this browser; there is no cloud copy.\n"
            "    if (sstWebFoundation.kIsWeb) {\n"
            "      if (mounted && !viewingHistoricalRound) setState(() => _roundDraftStatus = 'Rascunho salvo neste navegador');\n"
            "      return;\n"
            "    }\n")
    replace(screen, "  Future<void> _openCloudRoundDrafts() async {\n    if (_cloudDraftFetching || _cloudDraftBusy || saving) return;\n",
            "  Future<void> _openCloudRoundDrafts() async {\n    if (_cloudDraftFetching || _cloudDraftBusy || saving) return;\n"
            "    if (sstWebFoundation.kIsWeb) {\n"
            "      _message('Na Web, o rascunho fica salvo neste navegador; não há rascunhos na nuvem.');\n"
            "      return;\n"
            "    }\n")
    replace(screen, "      photoPath: photoPath,\n      secondPhotoPath: secondPhotoPath,\n      technicianContext: context,\n",
            "      photoPath: photoPath,\n      secondPhotoPath: secondPhotoPath,\n"
            "      neonPhotoBytes: " + WEB_BYTES.format(path='photoPath') + ",\n"
            "      neonSecondPhotoBytes: sstWebFoundation.kIsWeb && secondPhotoPath.isNotEmpty ? await expressRoundPhotoBytesOrNull(secondPhotoPath, widget.company.id) : null,\n"
            "      technicianContext: context,\n")
    replace(screen, "          photoPath: path,\n          technicianContext: _recordTechnicianContext(record),\n",
            "          photoPath: path,\n"
            "          neonPhotoBytes: " + WEB_BYTES.format(path='path') + ",\n"
            "          technicianContext: _recordTechnicianContext(record),\n")
    replace(screen, "      final bytes = await ExpressRoundPdfService.generate(\n",
            "      if (sstWebFoundation.kIsWeb) {\n"
            "        await preloadExpressRoundWebPhotos(roundRecords.map((r) => r.payload), widget.company.id);\n"
            "      }\n"
            "      final bytes = await ExpressRoundPdfService.generate(\n")
    replace(screen, "      final safeCompany = widget.company.name\n",
            "      clearExpressRoundWebPhotos();\n      final safeCompany = widget.company.name\n")

    pdf = lib / 'services' / 'express_round_pdf_service.dart'
    replace(pdf, "import 'dart:typed_data';\n",
            "import 'dart:typed_data';\n"
            "import 'package:flutter/foundation.dart' show kIsWeb;\n"
            "import 'express_round_web_photos_v1.dart' show expressRoundCachedPhoto;\n")
    cached = ("    if (kIsWeb) {\n"
              "      final cached = expressRoundCachedPhoto(path);\n"
              "      return cached == null ? null : pw.MemoryImage(cached);\n"
              "    }\n")
    replace(pdf, "    if (path.isEmpty) return null;\n    final file = File(path);\n    if (!file.existsSync()) return null;\n",
            "    if (path.isEmpty) return null;\n" + cached + "    final file = File(path);\n    if (!file.existsSync()) return null;\n",
            count=2)
    replace(pdf, "    if (path.trim().isEmpty) return null;\n    final file = File(path);\n    if (!await file.exists()) return null;\n",
            "    if (path.trim().isEmpty) return null;\n" + cached + "    final file = File(path);\n    if (!await file.exists()) return null;\n")

    standard3 = lib / 'services' / 'ronda_standard3_pdf_service.dart'
    replace(standard3, "import 'dart:io';\n",
            "import 'dart:io';\n"
            "import 'package:flutter/foundation.dart' show kIsWeb;\n"
            "import 'express_round_web_photos_v1.dart' show expressRoundCachedPhoto;\n")
    replace(standard3, "  static Future<pw.MemoryImage?> _fileImage(String path) async {\n    if (path.trim().isEmpty) return null;\n",
            "  static Future<pw.MemoryImage?> _fileImage(String path) async {\n    if (path.trim().isEmpty) return null;\n" + cached)

    # The offline field assistant used by the Ronda keeps its library in a file;
    # in the browser it starts from the same built-in models and lives in memory.
    knowledge = lib / 'services' / 'offline_report_knowledge_service.dart'
    replace(knowledge, "import 'package:path_provider/path_provider.dart';\n",
            "import 'package:path_provider/path_provider.dart';\n"
            "import 'package:flutter/foundation.dart' show kIsWeb;\n")
    replace(knowledge, "  static Future<File> _storageFile() async {\n",
            "  // Web (20261229): no app folder; the library lives in memory for this session.\n"
            "  static List<OfflineFindingTemplate>? _webTemplates;\n"
            "  static Future<File> _storageFile() async {\n")
    replace(knowledge, "  static Future<List<OfflineFindingTemplate>> loadAll() async {\n    final file = await _storageFile();\n",
            "  static Future<List<OfflineFindingTemplate>> loadAll() async {\n"
            "    if (kIsWeb) return List.of(_webTemplates ??= _seedTemplates());\n"
            "    final file = await _storageFile();\n")
    replace(knowledge, "  static Future<void> _write(List<OfflineFindingTemplate> templates) async {\n",
            "  static Future<void> _write(List<OfflineFindingTemplate> templates) async {\n"
            "    if (kIsWeb) {\n"
            "      _webTemplates = templates.where((item) => item.id.isNotEmpty && item.title.isNotEmpty).toList();\n"
            "      return;\n"
            "    }\n")

    test_dir = root / 'test'
    test_dir.mkdir(exist_ok=True)
    (test_dir / 'sst_express_round_web_v1_test.dart').write_text(
        (HERE / 'sst_express_round_web_v1_test.dart').read_text(encoding='utf-8'), encoding='utf-8')


if __name__ == '__main__':
    if len(sys.argv) != 2:
        raise SystemExit('usage: patch_express_round_web_v1.py APP_ROOT')
    main(Path(sys.argv[1]))
