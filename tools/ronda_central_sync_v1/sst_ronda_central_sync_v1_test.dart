// Ronda Expressa na Central nova: item, manifesto, fila privada das fotos e envio.
import 'dart:convert';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import '../lib/neon_pilot/neon_device_auth_v1.dart';
import '../lib/neon_pilot/neon_original_company_map_v1.dart';
import '../lib/neon_pilot/neon_original_ronda_codec_v1.dart';
import '../lib/neon_pilot/neon_original_ronda_sync_v1.dart';
import '../lib/neon_pilot/neon_original_save_bridge_v1.dart';
import '../lib/neon_pilot/neon_sync_outbox_v1.dart';
import '../lib/neon_pilot/neon_sync_transport_v1.dart';

const central = 'aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa';
const local = 'original-company';
const epoch = 'sst-qa-original-save';
final assetPattern = RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-8[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$');

Uint8List jpeg(int seed) {
  final image = img.Image(width: 8, height: 8);
  img.fill(image, color: img.ColorRgb8(seed % 255, 40, 90));
  return Uint8List.fromList(img.encodeJpg(image, quality: 90));
}

String jwt(String sub) {
  String part(Object value) => base64Url.encode(utf8.encode(jsonEncode(value))).replaceAll('=', '');
  return '${part({'alg': 'none'})}.${part({'sub': sub})}.c2ln';
}

Map<String, Object?> rondaRow(String id, Map<String, Object?> payload, {String? sector}) => {
      'id': id,
      'company_id': local,
      'sector_id': sector,
      'type': 'OBSERVACAO_SEGURANCA',
      'title': 'Item da ronda',
      'date': '2026-12-29T09:00:00.000',
      'due_date': null,
      'status': 'Aberto',
      'priority': 'Média',
      'payload': jsonEncode({'roundType': 'RONDA_EXPRESSA', 'roundId': 'ronda-qa', ...payload}),
    };

void main() {
  sqfliteFfiInit();

  test('identificador de foto no formato exigido pela Ronda e estável', () {
    final seen = <String>{};
    for (var i = 0; i < 300; i++) {
      final sum = sha256.convert(utf8.encode('foto $i')).toString();
      final id = rondaAssetId(central, 'bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb', 1 + i % 2, sum);
      expect(assetPattern.hasMatch(id), isTrue, reason: id);
      expect(rondaAssetId(central, 'bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb', 1 + i % 2, sum), id);
      seen.add(id);
    }
    expect(seen.length, 300);
    final sum = sha256.convert(utf8.encode('x')).toString();
    final base = rondaAssetId(central, 'bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb', 1, sum);
    expect(rondaAssetId(central, 'bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb', 2, sum), isNot(base));
    expect(rondaAssetId(central, 'cccccccc-cccc-4ccc-8ccc-cccccccccccc', 1, sum), isNot(base));
    expect(rondaAssetId('dddddddd-dddd-4ddd-8ddd-dddddddddddd', 'bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb', 1, sum), isNot(base));
  });

  test('reconhece só itens da Ronda Expressa e fotos JPEG ou PNG', () {
    expect(isExpressRoundRow(rondaRow('bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb', {})), isTrue);
    expect(isExpressRoundRow({...rondaRow('bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb', {}), 'type': 'MELHORIA'}), isFalse);
    expect(isExpressRoundRow({'type': 'OBSERVACAO_SEGURANCA', 'payload': jsonEncode({'description': 'avulsa'})}), isFalse);
    expect(isExpressRoundRow({'type': 'OBSERVACAO_SEGURANCA', 'payload': '{quebrado'}), isFalse);
    expect(rondaHasLocalPhotos({'photoPath': ' '}), isFalse);
    expect(rondaHasLocalPhotos({'photoPath2': 'sst-field-local-v1:x'}), isTrue);
    expect(rondaPhotoMime(jpeg(1)), 'image/jpeg');
    final png = Uint8List.fromList(img.encodePng(img.Image(width: 2, height: 2)));
    expect(rondaPhotoMime(png), 'image/png');
    expect(rondaPhotoMime(Uint8List.fromList([1, 2, 3, 4, 5])), isNull);
  });

  test('foto em outro formato vai reduzida em JPEG; arquivo inválido é recusado', () async {
    final bmp = Uint8List.fromList(img.encodeBmp(img.Image(width: 40, height: 30)));
    final prepared = await rondaPhotoForCentral(bmp);
    expect(rondaPhotoMime(prepared), 'image/jpeg');
    final original = jpeg(7);
    expect(await rondaPhotoForCentral(original), original);
    await expectLater(rondaPhotoForCentral(Uint8List.fromList(List.filled(64, 7))), throwsStateError);
  });

  group('item e fotos pela costura da Central', () {
    late Database db;
    late NeonOutbox out;
    late NeonOriginalSaveBridge bridge;
    var allowed = true;
    var seq = 0;
    String op() => '00000000-0000-4000-8000-${(++seq).toString().padLeft(12, '0')}';
    final photos = <String, Uint8List>{'/fotos/a.jpg': jpeg(1), '/fotos/b.jpg': jpeg(2), '/fotos/c.jpg': jpeg(3)};
    Future<Uint8List?> read(String path, String company) async {
      expect(company, local);
      return photos[path];
    }

    var originalWrites = 0;
    Future<void> originalWrite(DatabaseExecutor executor, Map<String, Object?> row) async {
      originalWrites++;
      await executor.insert('sst_records', row, conflictAlgorithm: ConflictAlgorithm.replace);
    }

    Future<void> acknowledgeAll() async {
      final batch = (await out.prepare())!;
      final accepted = (jsonDecode(batch.body)['changes'] as List)
          .map((r) => {'table': r['table'], 'id': r['id'], 'localVersion': r['localVersion'], 'serverVersion': 20})
          .toList();
      await out.complete(batch, {
        'ok': true, 'processed': accepted.length, 'accepted': accepted.length, 'version': 20,
        'acceptedChanges': accepted, 'conflicts': [],
      });
    }

    NeonSyncTransport transport({String account = 'qa'}) => NeonSyncTransport(
        origin: Uri.parse('https://central.example'),
        expectedEpoch: epoch,
        expectedAccount: account,
        expectedCompany: central,
        token: () async => jwt('qa'),
        sender: (method, uri, token, body) async =>
            CentralResponse(200, jsonEncode({'ok': true, 'protocol': 'sst-sync-v1', 'epoch': epoch})));

    setUp(() async {
      db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
      for (final ddl in [
        'CREATE TABLE companies(id TEXT PRIMARY KEY,name TEXT NOT NULL,logo_path TEXT)',
        'CREATE TABLE worksites(id TEXT PRIMARY KEY,company_id TEXT NOT NULL,name TEXT NOT NULL,type TEXT NOT NULL)',
        'CREATE TABLE sectors(id TEXT PRIMARY KEY,company_id TEXT NOT NULL,name TEXT NOT NULL)',
        'CREATE TABLE workers(id TEXT PRIMARY KEY,company_id TEXT NOT NULL,name TEXT NOT NULL,aso_path TEXT)',
        'CREATE TABLE inspections(id TEXT PRIMARY KEY,company_id TEXT NOT NULL,area TEXT NOT NULL,checklist_type TEXT NOT NULL,date TEXT NOT NULL,status TEXT NOT NULL,technician_signature_path TEXT)',
        'CREATE TABLE answers(id TEXT PRIMARY KEY,inspection_id TEXT NOT NULL,question_id TEXT NOT NULL,status TEXT NOT NULL)',
        'CREATE TABLE non_conformities(id TEXT PRIMARY KEY,inspection_id TEXT NOT NULL,answer_id TEXT NOT NULL,code TEXT NOT NULL,description TEXT NOT NULL,created_at TEXT NOT NULL)',
        'CREATE TABLE action_plans(id TEXT PRIMARY KEY,inspection_id TEXT NOT NULL,answer_id TEXT NOT NULL,non_conformity TEXT NOT NULL,corrective_action TEXT NOT NULL,priority TEXT NOT NULL,status TEXT NOT NULL)',
        'CREATE TABLE sst_records(id TEXT PRIMARY KEY,company_id TEXT,sector_id TEXT,type TEXT NOT NULL,title TEXT NOT NULL,date TEXT NOT NULL,due_date TEXT,status TEXT NOT NULL,priority TEXT NOT NULL,payload TEXT)',
      ]) {
        await db.execute(ddl);
      }
      await db.insert('companies', {'id': local, 'name': 'Original'});
      await db.insert('sectors', {'id': 'setor-local', 'company_id': local, 'name': 'Produção'});
      final profile = DeviceProfile('qa', 'QA', 'tecnico', [const DeviceCompany(central, 'QA', 'technician', local)],
          legacyUserId: 'old-user');
      final map = NeonOriginalCompanyMap.fromProfile(profile, 'old-user', local);
      out = NeonOutbox(db, account: 'qa', companyId: central, epoch: epoch, deviceId: 'qa', platform: 'android', newOperationId: op);
      allowed = true;
      originalWrites = 0;
      bridge = NeonOriginalSaveBridge(mapping: map, outbox: out, authorized: () => allowed, isolatedQaCopy: true, allowRonda: true);
      await bridge.initialize();
    });

    tearDown(() async {
      bridge.close();
      await db.close();
    });

    test('item novo vai para a Central com o manifesto e sem caminho nem setor do aparelho', () async {
      const id = 'bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb';
      final row = rondaRow(id, {'description': 'Extintor obstruído', 'photoPath': '/fotos/a.jpg', 'photoPath2': '/fotos/b.jpg'},
          sector: 'setor-local');
      await NeonOriginalRondaSync.save(bridge, row, (e) => originalWrite(e, row), read: read);
      expect(originalWrites, 0);
      final saved = (await db.query('sst_records', where: 'id=?', whereArgs: [id])).single;
      expect(saved['sector_id'], 'setor-local');
      final payload = jsonDecode(saved['payload'] as String) as Map;
      expect(payload['photoPath'], '/fotos/a.jpg');
      final manifest = (payload['photoAssets'] as List).cast<Map>();
      expect(manifest.map((m) => m['slot']), [1, 2]);
      expect(manifest.first['sha256'], sha256.convert(photos['/fotos/a.jpg']!).toString());
      expect(manifest.first['size'], photos['/fotos/a.jpg']!.length);
      expect(manifest.every((m) => assetPattern.hasMatch(m['assetId'] as String) && m.length == 5), isTrue);
      final change = jsonDecode((await out.pending()).single['change_json'] as String) as Map;
      expect(change['table'], 'sst_records');
      final values = change['payload'] as Map;
      expect(values['company_id'], central);
      expect(values.containsKey('sector_id'), isFalse);
      expect(jsonEncode(change).contains('/fotos/'), isFalse);
      final outbound = jsonDecode(values['payload'] as String) as Map;
      expect(outbound['photoAssets'], manifest);
      expect(NeonOriginalRondaCodec.outbound(values['payload']), values['payload']);
      final staged = await NeonOriginalRondaSync.staged(bridge);
      expect(staged.map((r) => r['asset_id']), manifest.map((m) => m['assetId']));
    });

    test('item só com texto, foto ausente e item anterior à sincronização', () async {
      const text = 'cccccccc-cccc-4ccc-8ccc-cccccccccccc';
      final textRow = rondaRow(text, {'description': 'Só texto'});
      await NeonOriginalRondaSync.save(bridge, textRow, (e) => originalWrite(e, textRow), read: read);
      expect(jsonDecode((await db.query('sst_records', where: 'id=?', whereArgs: [text])).single['payload'] as String)['photoAssets'], isEmpty);
      expect(await NeonOriginalRondaSync.staged(bridge), isEmpty);

      const missing = 'dddddddd-dddd-4ddd-8ddd-dddddddddddd';
      final missingRow = rondaRow(missing, {'photoPath': '/fotos/sumiu.jpg'});
      await expectLater(NeonOriginalRondaSync.save(bridge, missingRow, (e) => originalWrite(e, missingRow), read: read), throwsStateError);
      expect(await db.query('sst_records', where: 'id=?', whereArgs: [missing]), isEmpty);
      expect((await out.pending()).length, 1);

      const old = 'eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee';
      final oldRow = rondaRow(old, {'description': 'Antes da sincronização', 'photoPath': '/fotos/c.jpg'});
      await db.insert('sst_records', oldRow);
      final edited = rondaRow(old, {'description': 'Editado', 'photoPath': '/fotos/c.jpg'});
      await NeonOriginalRondaSync.save(bridge, edited, (e) => originalWrite(e, edited), read: read);
      expect(originalWrites, 1);
      expect((await out.pending()).length, 1);
      expect(await NeonOriginalRondaSync.staged(bridge), isEmpty);
    });

    test('item recusado pela costura não deixa cópia de foto guardada', () async {
      const id = 'ffffffff-ffff-4fff-8fff-ffffffffffff';
      final row = rondaRow(id, {'photoPath': '/fotos/a.jpg'});
      allowed = false;
      await expectLater(NeonOriginalRondaSync.save(bridge, row, (e) => originalWrite(e, row), read: read), throwsA(anything));
      allowed = true;
      expect(await db.query('sst_records', where: 'id=?', whereArgs: [id]), isEmpty);
      expect(await NeonOriginalRondaSync.staged(bridge), isEmpty);
    });

    test('edição de item enviado mantém o manifesto e não troca fotos', () async {
      const id = 'bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb';
      final row = rondaRow(id, {'description': 'Antes', 'photoPath': '/fotos/a.jpg'});
      await NeonOriginalRondaSync.save(bridge, row, (e) => originalWrite(e, row), read: read);
      final manifest = jsonDecode((await db.query('sst_records', where: 'id=?', whereArgs: [id])).single['payload'] as String)['photoAssets'];
      await acknowledgeAll();
      final edited = rondaRow(id, {'description': 'Depois, revisado pela IA', 'aiStatus': 'CONCLUIDA', 'photoPath': '/fotos/a.jpg'});
      await NeonOriginalRondaSync.save(bridge, edited, (e) => originalWrite(e, edited), read: read);
      expect(originalWrites, 0);
      final saved = jsonDecode((await db.query('sst_records', where: 'id=?', whereArgs: [id])).single['payload'] as String) as Map;
      expect(saved['description'], 'Depois, revisado pela IA');
      expect(saved['photoAssets'], manifest);
      final change = jsonDecode((await out.pending()).single['change_json'] as String) as Map;
      expect(change['baseServerVersion'], 20);
      expect(jsonDecode((change['payload'] as Map)['payload'] as String)['photoAssets'], manifest);
      final swapped = rondaRow(id, {'description': 'Outra foto', 'photoPath': '/fotos/b.jpg'});
      await expectLater(NeonOriginalRondaSync.save(bridge, swapped, (e) => originalWrite(e, swapped), read: read), throwsStateError);
      expect(jsonDecode((await db.query('sst_records', where: 'id=?', whereArgs: [id])).single['payload'] as String)['photoPath'], '/fotos/a.jpg');
    });

    test('foto só sai depois que a Central confirma o item e sai da fila ao ser aceita', () async {
      const id = 'bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb';
      final row = rondaRow(id, {'photoPath': '/fotos/a.jpg', 'photoPath2': '/fotos/b.jpg'});
      await NeonOriginalRondaSync.save(bridge, row, (e) => originalWrite(e, row), read: read);
      final calls = <Map<String, Object>>[];
      final bodies = <Uint8List>[];
      Future<CentralResponse> accept(Uri origin, String token, Map<String, Object> meta, Uint8List bytes) async {
        expect(origin.host, 'central.example');
        expect(token, jwt('qa'));
        calls.add(meta);
        bodies.add(bytes);
        return CentralResponse(201, jsonEncode({'ok': true, 'asset': meta}));
      }

      expect(await NeonOriginalRondaSync.sendStaged(bridge, transport(), accept), isFalse);
      expect(calls, isEmpty);
      await acknowledgeAll();
      expect(await NeonOriginalRondaSync.sendStaged(bridge, transport(), accept, limit: 1), isTrue);
      expect(calls.single['recordId'], 'ronda-$id');
      expect(calls.single['kind'], 'photo');
      expect(bodies.single, photos['/fotos/a.jpg']);
      expect((await NeonOriginalRondaSync.staged(bridge)).length, 1);
      expect(await NeonOriginalRondaSync.sendStaged(bridge, transport(), accept), isTrue);
      expect(bodies.last, photos['/fotos/b.jpg']);
      expect(await NeonOriginalRondaSync.staged(bridge), isEmpty);
      expect(await NeonOriginalRondaSync.sendStaged(bridge, transport(), accept), isFalse);
      await expectLater(NeonOriginalRondaSync.sendStaged(bridge, transport(account: 'outra'), accept),
          throwsA(isA<CentralSyncException>()));
    });

    test('recusas e falhas da Central mantêm a foto guardada', () async {
      const id = 'bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb';
      final row = rondaRow(id, {'photoPath': '/fotos/a.jpg'});
      await NeonOriginalRondaSync.save(bridge, row, (e) => originalWrite(e, row), read: read);
      await acknowledgeAll();
      Future<CentralResponse> Function(Uri, String, Map<String, Object>, Uint8List) answer(int status, [String? body]) =>
          (origin, token, meta, bytes) async => CentralResponse(status, body ?? jsonEncode({'ok': true, 'asset': meta}));
      expect(await NeonOriginalRondaSync.sendStaged(bridge, transport(), answer(413, '{"ok":false}')), isFalse);
      expect(await NeonOriginalRondaSync.sendStaged(bridge, transport(), answer(403, '{"ok":false}')), isFalse);
      await expectLater(NeonOriginalRondaSync.sendStaged(bridge, transport(), answer(503, '{"ok":false}')),
          throwsA(isA<CentralSyncException>()));
      await expectLater(NeonOriginalRondaSync.sendStaged(bridge, transport(), answer(201, '{"ok":true,"asset":{}}')),
          throwsA(isA<CentralSyncException>()));
      await expectLater(NeonOriginalRondaSync.sendStaged(bridge, transport(), answer(401, '{"ok":false}')),
          throwsA(isA<CentralSyncException>()));
      expect((await NeonOriginalRondaSync.staged(bridge)).length, 1);
      await db.delete('sst_records', where: 'id=?', whereArgs: [id]);
      expect(await NeonOriginalRondaSync.sendStaged(bridge, transport(), answer(201)), isFalse);
      expect(await NeonOriginalRondaSync.staged(bridge), isEmpty);
    });
  });
}
