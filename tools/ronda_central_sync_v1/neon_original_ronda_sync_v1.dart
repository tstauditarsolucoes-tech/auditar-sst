// Ronda Expressa na Central nova (homologação Fly, 29/12/2026).
// Liga às telas originais a costura que já existia para a Ronda:
// NeonOriginalSaveBridge.saveNewRonda (item novo com o manifesto das fotos),
// rondaAssetAccepted (foto só depois que a Central confirma o item) e o espaço
// privado de fotos 'ronda-<id>' do servidor. Vale só numa sessão da Central nova
// com SST_NEON_ORIGINAL_RONDA_SYNC_QA=true. Sem a chave, tudo como antes.
import 'dart:convert';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:sqflite_common/sqlite_api.dart';
import 'neon_external_photo_prepare_v1.dart';
import 'neon_original_save_bridge_v1.dart';
import 'neon_sync_transport_v1.dart';
import 'neon_original_ronda_photo_read_native_v1.dart'
    if (dart.library.js_interop) 'neon_original_ronda_photo_read_web_v1.dart';

const neonOriginalRondaSyncQa =
    bool.fromEnvironment('SST_NEON_ORIGINAL_RONDA_SYNC_QA', defaultValue: false);

/// Limite do servidor para uma foto (3 MB).
const rondaMaxPhotoBytes = 3145728;
const _stage = 'neon_original_ronda_photo_stage_v1';
final _uuid = RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$');

typedef RondaPhotoRead = Future<Uint8List?> Function(String path, String companyId);
typedef RondaPhotoUpload = Future<CentralResponse> Function(
    Uri origin, String token, Map<String, Object> meta, Uint8List bytes);
typedef RondaOriginalWrite = Future<void> Function(DatabaseExecutor executor);

Map<String, dynamic>? _payload(Object? raw) {
  if (raw is Map) return Map<String, dynamic>.from(raw);
  if (raw is! String) return null;
  try {
    final value = jsonDecode(raw);
    return value is Map ? Map<String, dynamic>.from(value) : null;
  } catch (_) {
    return null;
  }
}

/// Item da Ronda Expressa: observação de segurança feita dentro de uma ronda.
bool isExpressRoundRow(Map<String, Object?> row) =>
    row['type'] == 'OBSERVACAO_SEGURANCA' &&
    _payload(row['payload'])?['roundType'] == 'RONDA_EXPRESSA';

/// O item tem foto guardada neste aparelho (arquivo ou referência da Web).
bool rondaHasLocalPhotos(Map payload) => const ['photoPath', 'photoPath2']
    .any((key) => '${payload[key] ?? ''}'.trim().isNotEmpty);

String? rondaPhotoMime(Uint8List b) {
  if (b.length >= 4 && b[0] == 0xff && b[1] == 0xd8 && b[2] == 0xff &&
      b[b.length - 2] == 0xff && b[b.length - 1] == 0xd9) {
    return 'image/jpeg';
  }
  const png = [137, 80, 78, 71, 13, 10, 26, 10];
  if (b.length >= 8) {
    var same = true;
    for (var i = 0; i < png.length; i++) {
      if (b[i] != png[i]) same = false;
    }
    if (same) return 'image/png';
  }
  return null;
}

/// Identificador estável (no formato UUID v8 que a Ronda exige) de uma foto.
String rondaAssetId(String companyId, String recordId, int slot, String checksum) {
  final h = sha256
      .convert(utf8.encode('auditar-ronda-photo-v1:$companyId:$recordId:$slot:$checksum'))
      .toString();
  const variant = ['8', '9', 'a', 'b'];
  final v = variant[int.parse(h[16], radix: 16) & 3];
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-8${h.substring(13, 16)}-'
      '$v${h.substring(17, 20)}-${h.substring(20, 32)}';
}

/// A foto vai para a Central como está quando já é JPEG ou PNG de até 3 MB;
/// senão vai uma cópia reduzida em JPEG. A foto do aparelho não muda.
Future<Uint8List> rondaPhotoForCentral(Uint8List bytes) async {
  if (rondaPhotoMime(bytes) != null && bytes.length <= rondaMaxPhotoBytes) {
    return Uint8List.fromList(bytes);
  }
  try {
    return await compute(prepareExternalPhoto, Uint8List.fromList(bytes));
  } catch (_) {
    throw StateError(
        'Não foi possível preparar a foto do item para a Central. Tire a foto de novo.');
  }
}

class NeonOriginalRondaSync {
  static Future<void> _stageTable(DatabaseExecutor db) => db.execute('''
CREATE TABLE IF NOT EXISTS $_stage(
 scope TEXT NOT NULL, record_id TEXT NOT NULL, asset_id TEXT NOT NULL,
 slot INTEGER NOT NULL CHECK(slot IN (1,2)), mime TEXT NOT NULL, sha256 TEXT NOT NULL,
 size INTEGER NOT NULL, data BLOB NOT NULL, PRIMARY KEY(scope,record_id,asset_id))''');

  /// Fotos ainda guardadas para envio (para a tela de diagnóstico e os testes).
  static Future<List<Map<String, Object?>>> staged(NeonOriginalSaveBridge bridge) async {
    await _stageTable(bridge.outbox.db);
    return bridge.outbox.db.query(_stage,
        columns: ['record_id', 'asset_id', 'slot', 'mime', 'sha256', 'size'],
        where: 'scope=?',
        whereArgs: [bridge.outbox.scope],
        orderBy: 'record_id,slot');
  }

  static Future<void> _unstage(NeonOriginalSaveBridge bridge, String recordId) async {
    await _stageTable(bridge.outbox.db);
    await bridge.outbox.db.delete(_stage,
        where: 'scope=? AND record_id=?', whereArgs: [bridge.outbox.scope, recordId]);
  }

  /// Guarda uma cópia privada das fotos e devolve o manifesto do item.
  static Future<List<Map<String, dynamic>>> stage(
      NeonOriginalSaveBridge bridge, String recordId, Map<int, Uint8List> photos) async {
    if (!_uuid.hasMatch(recordId) || photos.length > 2) {
      throw const CentralSyncException('invalid_ronda_payload');
    }
    final company = bridge.mapping.centralCompanyId;
    final manifest = <Map<String, dynamic>>[];
    final rows = <Map<String, Object?>>[];
    final slots = photos.keys.toList()..sort();
    for (final slot in slots) {
      final bytes = photos[slot]!;
      final mime = rondaPhotoMime(bytes);
      if ((slot != 1 && slot != 2) || mime == null || bytes.length < 4 ||
          bytes.length > rondaMaxPhotoBytes) {
        throw const CentralSyncException('invalid_ronda_payload');
      }
      final checksum = sha256.convert(bytes).toString();
      final asset = rondaAssetId(company, recordId, slot, checksum);
      manifest.add({'slot': slot, 'assetId': asset, 'mime': mime, 'sha256': checksum, 'size': bytes.length});
      rows.add({
        'scope': bridge.outbox.scope, 'record_id': recordId, 'asset_id': asset, 'slot': slot,
        'mime': mime, 'sha256': checksum, 'size': bytes.length, 'data': Uint8List.fromList(bytes),
      });
    }
    if (rows.isNotEmpty) {
      await bridge.outbox.db.transaction((tx) async {
        await _stageTable(tx);
        for (final row in rows) {
          await tx.insert(_stage, row, conflictAlgorithm: ConflictAlgorithm.replace);
        }
      });
    }
    return manifest;
  }

  static Future<bool> _enrolled(NeonOriginalSaveBridge bridge, String id) async {
    const where = 'scope=? AND table_name=? AND record_id=?';
    final args = [bridge.outbox.scope, 'sst_records', id];
    final db = bridge.outbox.db;
    return (await db.query('neon_known_v1', where: where, whereArgs: args, limit: 1)).isNotEmpty ||
        (await db.query('neon_pending_v1', where: where, whereArgs: args, limit: 1)).isNotEmpty;
  }

  /// Item novo: vai para a Central com o manifesto das fotos. Item já enviado:
  /// atualiza o texto e mantém o manifesto. Item anterior à sincronização da
  /// Ronda: continua só neste aparelho, como sempre foi.
  static Future<void> save(
      NeonOriginalSaveBridge bridge, Map<String, Object?> row, RondaOriginalWrite originalWrite,
      {RondaPhotoRead? read}) async {
    final id = row['id'], company = row['company_id'];
    if (id is! String || !_uuid.hasMatch(id) || company is! String ||
        company != bridge.mapping.localCompanyId || row['payload'] is! String ||
        !isExpressRoundRow(row)) {
      throw StateError('Item da Ronda fora do escopo da Central.');
    }
    final db = bridge.outbox.db;
    final existing = await db.query('sst_records', where: 'id=?', whereArgs: [id], limit: 1);
    final enrolled = await _enrolled(bridge, id);
    if (existing.isNotEmpty && !enrolled) {
      await originalWrite(db);
      return;
    }
    if (existing.isEmpty) {
      if (enrolled) {
        throw StateError('Item da Ronda já enviado à Central, mas ausente neste aparelho.');
      }
      final payload = _payload(row['payload'])!;
      final photos = <int, Uint8List>{};
      for (final entry in const {1: 'photoPath', 2: 'photoPath2'}.entries) {
        final path = '${payload[entry.value] ?? ''}'.trim();
        if (path.isEmpty) continue;
        final bytes = await (read ?? readRondaPhoto)(path, company);
        if (bytes == null || bytes.isEmpty) {
          throw StateError('A foto do item não está disponível neste aparelho. Tire a foto de novo.');
        }
        photos[entry.key] = await rondaPhotoForCentral(bytes);
      }
      final manifest = await stage(bridge, id, photos);
      try {
        await bridge.saveNewRonda(
            id: id,
            originalRow: row,
            stagePhotos: manifest.isEmpty ? null : () async => manifest);
      } catch (_) {
        // O item não foi gravado: a cópia guardada não é evidência; o original fica no aparelho.
        await _unstage(bridge, id);
        rethrow;
      }
      return;
    }
    await bridge.save(
        table: 'sst_records',
        id: id,
        write: (tx) async {
          final current = await tx.query('sst_records', where: 'id=?', whereArgs: [id], limit: 1);
          if (current.length != 1 || current.single['company_id'] != company) {
            throw StateError('Item da Ronda alterado.');
          }
          final old = _payload(current.single['payload']) ?? <String, dynamic>{};
          final next = _payload(row['payload'])!;
          for (final key in const ['photoPath', 'photoPath2']) {
            if ('${old[key] ?? ''}'.trim() != '${next[key] ?? ''}'.trim()) {
              throw StateError(
                  'As fotos de um item já enviado à Central não podem ser trocadas. Registre um novo item.');
            }
          }
          if (old['photoAssets'] != null) {
            next['photoAssets'] = old['photoAssets'];
          } else {
            next.remove('photoAssets');
          }
          final values = Map<String, Object?>.of(row)..remove('id');
          values['payload'] = jsonEncode(next);
          final count = await tx.update('sst_records', values, where: 'id=?', whereArgs: [id]);
          if (count != 1) throw StateError('Item da Ronda não confirmado.');
        });
  }

  static bool _ack(String body, Map<String, Object> meta) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is! Map || decoded['ok'] != true) return false;
      final asset = decoded['asset'];
      return asset is Map &&
          const ['companyId', 'recordId', 'kind', 'assetId', 'mime', 'sha256', 'size']
              .every((key) => asset[key] == meta[key]);
    } catch (_) {
      return false;
    }
  }

  /// Envia as fotos guardadas cujo item a Central já confirmou, até [limit] por rodada.
  /// Devolve true quando enviou alguma.
  static Future<bool> sendStaged(
      NeonOriginalSaveBridge bridge, NeonSyncTransport transport, RondaPhotoUpload upload,
      {int limit = 6}) async {
    if (transport.expectedAccount != bridge.mapping.account ||
        transport.expectedCompany != bridge.mapping.centralCompanyId ||
        transport.expectedEpoch != bridge.outbox.epoch) {
      throw const CentralSyncException('scope_mismatch');
    }
    if (!bridge.authorized()) throw const CentralSyncException('session_closed');
    final db = bridge.outbox.db, scope = bridge.outbox.scope;
    await _stageTable(db);
    final rows = await db.query(_stage,
        columns: ['record_id', 'asset_id', 'mime', 'sha256', 'size'],
        where: 'scope=?',
        whereArgs: [scope],
        orderBy: 'record_id,slot',
        limit: 100);
    var sent = 0;
    var verified = false;
    for (final row in rows) {
      if (sent >= limit) break;
      final record = row['record_id'] as String, asset = row['asset_id'] as String;
      final key = [scope, record, asset];
      const where = 'scope=? AND record_id=? AND asset_id=?';
      final parent = await db.query('sst_records', columns: ['id'], where: 'id=?', whereArgs: [record], limit: 1);
      if (parent.isEmpty) {
        // O item saiu deste aparelho antes do envio: a cópia guardada não serve mais.
        await db.delete(_stage, where: where, whereArgs: key);
        continue;
      }
      final meta = <String, Object>{
        'companyId': bridge.mapping.centralCompanyId,
        'recordId': 'ronda-$record',
        'kind': 'photo',
        'assetId': asset,
        'mime': row['mime'] as String,
        'sha256': row['sha256'] as String,
        'size': row['size'] as int,
      };
      if (!await bridge.rondaAssetAccepted(meta)) continue;
      final stored = await db.query(_stage, columns: ['data'], where: where, whereArgs: key, limit: 1);
      if (stored.isEmpty) continue;
      final data = stored.single['data'];
      if (data is! Uint8List || data.length != meta['size'] ||
          sha256.convert(data).toString() != meta['sha256']) {
        throw const CentralSyncException('media_integrity_error');
      }
      if (!verified) {
        await transport.verifyEpoch();
        verified = true;
      }
      final token = await transport.token();
      if (token == null || token.isEmpty) throw const CentralSyncException('authentication_required');
      if (!bridge.authorized()) throw const CentralSyncException('session_closed');
      final response = await upload(transport.origin, token, meta, data);
      if (!bridge.authorized()) throw const CentralSyncException('session_closed');
      if (response.status == 401) throw const CentralSyncException('authentication_required');
      // Cota da empresa ou tamanho: fica guardada e tenta de novo mais tarde.
      if (response.status == 413) break;
      // Recusada pela Central (item ou manifesto diferente): fica guardada para conferência.
      if (response.status == 400 || response.status == 403 || response.status == 404 || response.status == 409) {
        continue;
      }
      if (response.status != 200 && response.status != 201) {
        throw const CentralSyncException('media_upload_failed');
      }
      if (!_ack(response.body, meta)) throw const CentralSyncException('invalid_media_ack');
      await db.delete(_stage, where: where, whereArgs: key);
      sent++;
    }
    return sent > 0;
  }
}
