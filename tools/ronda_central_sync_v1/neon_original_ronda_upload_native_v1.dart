// Ronda na Central (Android e Windows): envio de uma foto confirmada para o
// espaço privado 'ronda-<id>' da Central, com o mesmo cabeçalho de integridade.
import 'dart:convert';
import 'dart:io';
import 'neon_original_ronda_sync_v1.dart' show RondaPhotoUpload;
import 'neon_sync_transport_v1.dart';

RondaPhotoUpload originalRondaPhotoUpload(String epoch) => (origin, token, meta, bytes) async {
      final record = meta['recordId'] as String, asset = meta['assetId'] as String;
      if (origin.scheme != 'https' || origin.host.isEmpty || origin.userInfo.isNotEmpty ||
          origin.hasQuery || origin.hasFragment || (origin.path.isNotEmpty && origin.path != '/') ||
          !RegExp(r'^ronda-[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$').hasMatch(record) ||
          !RegExp(r'^[A-Za-z0-9_-]{16,100}$').hasMatch(epoch)) {
        throw const CentralSyncException('invalid_configuration');
      }
      if (token.length > 8192 ||
          !RegExp(r'^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$').hasMatch(token)) {
        throw const CentralSyncException('authentication_required');
      }
      final uri = origin.replace(
          pathSegments: ['api', 'v1', 'companies', meta['companyId'] as String, 'media', 'photo', record, asset],
          queryParameters: {'epoch': epoch});
      final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
      try {
        return await (() async {
          final request = await client.putUrl(uri);
          request.followRedirects = false;
          request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
          request.headers.set(HttpHeaders.acceptHeader, 'application/json');
          request.headers.set(HttpHeaders.contentTypeHeader, meta['mime'] as String);
          request.headers.set('x-content-sha256', meta['sha256'] as String);
          request.contentLength = bytes.length;
          request.add(bytes);
          final response = await request.close();
          final buffer = <int>[];
          await for (final chunk in response) {
            if (buffer.length + chunk.length > 65536) {
              throw const CentralSyncException('invalid_media_ack');
            }
            buffer.addAll(chunk);
          }
          return CentralResponse(response.statusCode, utf8.decode(buffer, allowMalformed: true));
        })()
            .timeout(const Duration(seconds: 45));
      } finally {
        client.close(force: true);
      }
    };
