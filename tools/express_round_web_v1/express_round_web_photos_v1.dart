// Ronda Expressa na Web (Fly QA, 20261229). O navegador não tem os arquivos do
// aparelho: as fotos da Ronda ficam no armazenamento local da Web desta conta e
// empresa (o mesmo dos relatórios de campo, tipo 'ronda') e o rascunho fica no
// banco local do navegador. Nos aplicativos Android e Windows tudo continua com
// arquivos, exatamente como antes.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/foundation.dart' show kIsWeb, compute;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../database.dart';
import '../neon_pilot/neon_external_photo_prepare_v1.dart';
import 'sst_field_web_media_v1.dart';
import 'storage_service.dart';

final _webRef = RegExp(r'^sst-field-local-v1:[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$');
bool expressRoundIsWebPhoto(String path) => _webRef.hasMatch(path.trim());

SstFieldWebMedia _media(String companyId) =>
    SstFieldWebMedia(AppDatabase.activeUserId.toString(), companyId, 'ronda');

/// The photo exists on this device (native: the file exists).
bool expressRoundPhotoExists(String path, {bool web = kIsWeb}) {
  final value = path.trim();
  if (value.isEmpty) return false;
  return web ? expressRoundIsWebPhoto(value) : File(value).existsSync();
}

/// The photo exists and has content (native: the file exists and is not empty).
bool expressRoundPhotoUsable(String path, {bool web = kIsWeb}) {
  final value = path.trim();
  if (value.isEmpty) return false;
  if (web) return expressRoundIsWebPhoto(value);
  final file = File(value);
  return file.existsSync() && file.lengthSync() > 0;
}

Widget expressRoundPhotoImage(String path, String companyId,
    {double? width, double? height, BoxFit fit = BoxFit.cover}) {
  if (!kIsWeb) return Image.file(File(path), width: width, height: height, fit: fit);
  return SizedBox(width: width, height: height, child: _media(companyId).preview(path.trim(), fit: fit));
}

/// Bytes of a photo, or null when it cannot be read on this device.
Future<Uint8List?> expressRoundPhotoBytesOrNull(String path, String companyId) async {
  final value = path.trim();
  if (value.isEmpty) return null;
  try {
    if (kIsWeb) return expressRoundIsWebPhoto(value) ? await _media(companyId).read(value) : null;
    return await File(value).readAsBytes();
  } catch (_) {
    return null;
  }
}

/// Keeps the picked photo on this device and returns its path or Web reference.
Future<String> persistExpressRoundPhoto(XFile image, String companyId) async {
  if (!kIsWeb) return StorageService.persistImage(image.path, folder: 'rondas_expressas');
  final raw = await image.readAsBytes();
  if (raw.length > 12 * 1024 * 1024) throw StateError('Selecione uma imagem de até 12 MB.');
  final prepared = await compute(prepareExternalPhoto, raw);
  return _media(companyId).save(prepared);
}

// Photos read once before a PDF is built, so the PDF code can stay synchronous.
final Map<String, Uint8List> _pdfPhotos = {};
Uint8List? expressRoundCachedPhoto(String path) => _pdfPhotos[path.trim()];
Future<int> preloadExpressRoundWebPhotos(Iterable<Map<String, dynamic>> payloads, String companyId,
    {Future<Uint8List?> Function(String path)? read, int limit = 120}) async {
  _pdfPhotos.clear();
  final reader = read ?? ((String path) => expressRoundPhotoBytesOrNull(path, companyId));
  for (final payload in payloads) {
    for (final field in const ['photoPath', 'photoPath2']) {
      final path = '${payload[field] ?? ''}'.trim();
      if (!expressRoundIsWebPhoto(path) || _pdfPhotos.containsKey(path) || _pdfPhotos.length >= limit) continue;
      final bytes = await reader(path);
      if (bytes != null && bytes.isNotEmpty) _pdfPhotos[path] = bytes;
    }
  }
  return _pdfPhotos.length;
}
void clearExpressRoundWebPhotos() => _pdfPhotos.clear();

/// Web draft of a round: the same JSON document the files kept, in the browser's
/// local database of this account, with the same company and round checks.
class ExpressRoundWebDraftStore {
  const ExpressRoundWebDraftStore(this.read, this.write);
  final Future<String> Function(String key) read;
  final Future<void> Function(String key, String value) write;
  static String _safe(String value) => value.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
  static String key(String companyId, String roundId) =>
      'express_round_draft_web_v1_' + _safe(companyId) + '_' + _safe(roundId);
  static void _ids(String companyId, String roundId) {
    if (companyId.trim().isEmpty || roundId.trim().isEmpty) {
      throw ArgumentError('Company and round must be identified.');
    }
  }
  Future<void> save(String companyId, String roundId, Map<String, dynamic> draft) async {
    _ids(companyId, roundId);
    await write(key(companyId, roundId), jsonEncode(<String, dynamic>{
      ...draft,
      'draftSchema': 1,
      'companyId': companyId,
      'roundId': roundId,
      'savedAt': DateTime.now().toUtc().toIso8601String(),
    }));
  }
  Future<Map<String, dynamic>?> load(String companyId, String roundId) async {
    _ids(companyId, roundId);
    final raw = (await read(key(companyId, roundId))).trim();
    if (raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final draft = Map<String, dynamic>.from(decoded);
      if (draft['draftSchema'] != 1 || draft['companyId'] != companyId || draft['roundId'] != roundId) return null;
      return draft;
    } catch (_) {
      return null;
    }
  }
  Future<void> clear(String companyId, String roundId) async {
    _ids(companyId, roundId);
    await write(key(companyId, roundId), '');
  }
  static ExpressRoundWebDraftStore get local => ExpressRoundWebDraftStore(
      (k) => AppDatabase.instance.getSetting(k), (k, v) => AppDatabase.instance.setSetting(k, v));
}
