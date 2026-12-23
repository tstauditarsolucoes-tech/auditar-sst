// Auditar SST: candidate transport for Android and Windows.
// Not wired into the existing SQLite queue. No automatic legacy fallback.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

typedef SessionToken = Future<String?> Function();
typedef CentralSender = Future<CentralResponse> Function(
    String method, Uri uri, String token, String? body);

class CentralResponse {
  final int status;
  final String body;
  const CentralResponse(this.status, this.body);
}

class CentralSyncException implements Exception {
  final String code;
  const CentralSyncException(this.code);
  @override
  String toString() => 'Central SST: $code';
}

/// Continue independent company queues even when one has a rejected or
/// interrupted request. A session change stops the round before another
/// company starts. Report the first failure after giving other scopes a turn.
Future<bool> runScopedSyncRound<T>(Iterable<T> scopes,{
  required bool Function() isCurrent,
  required Future<bool> Function(T scope) synchronize,
}) async {
  var worked=false;
  Object? failure;
  StackTrace? trace;
  for(final scope in scopes){
    if(!isCurrent()) break;
    try{
      final result=await synchronize(scope);
      worked=worked||result;
    }catch(error,stack){
      failure??=error;
      trace??=stack;
    }
  }
  if(failure!=null) Error.throwWithStackTrace(failure,trace!);
  return worked;
}

final _uuid = RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$', caseSensitive: false);
final _epoch = RegExp(r'^[A-Za-z0-9_-]{16,100}$');
const _maxVersion = 9007199254740991;
const _tables = <String>{
  'companies','company_units','worksites','sectors','workers',
  'training_controls','training_requirements','pgr_documents','company_roles',
  'checklist_templates','checklist_items','cipa_elections','cipa_candidates',
  'cipa_voters','inspections','answers','non_conformities','action_plans',
  'sst_records','evidence_photos','completion_photos','media_assets'
};
bool _version(Object? value) => value is int && value >= 0 && value <= _maxVersion;
bool _id(Object? value) => value is String && value.trim().isNotEmpty && value.length <= 200;
String _recordKey(Map row) => jsonEncode([row['table'], row['id']]);
Never _bad([String code = 'invalid_response']) => throw CentralSyncException(code);

/// A batch is frozen before network I/O. Persist [body] and operation ID
/// with the company and account in a dedicated durable outbox before sending.
class CentralBatch {
  final String companyId;
  final String epoch;
  final String body;
  final Map<String, int> localVersions;
  CentralBatch._(this.companyId, this.epoch, this.body, Map<String,int> versions)
      : localVersions = Map.unmodifiable(versions);

  factory CentralBatch({
    required String companyId, required String epoch,
    required String operationId, required String deviceId,
    required String platform, required List<Map<String,dynamic>> changes,
  }) {
    if (!_uuid.hasMatch(companyId) || !_epoch.hasMatch(epoch) ||
        !_uuid.hasMatch(operationId) || !_id(deviceId) ||
        (!const ['android','windows'].contains(platform) && !(platform=='web' && (const bool.fromEnvironment('SST_NEON_ORIGINAL_WEB_PRODUCTION') ? epoch=='sst-producao-limpa-20261222' : (epoch.startsWith('sst-qa-') || epoch=='sst-homologacao-20261208-v1')))) ||
        changes.isEmpty || changes.length > 250) _bad('invalid_batch');
    final versions = <String,int>{};
    for (final row in changes) {
      if (!_tables.contains(row['table']) || !_id(row['id']) ||
          row['deleted'] is! bool || !_version(row['baseServerVersion']) ||
          !_version(row['localVersion']) || row['companyId'] != companyId) {
        _bad('invalid_change');
      }
      final payload = row['payload'];
      if (row['deleted'] == false) {
        if (payload is! Map<String,dynamic> ||
            utf8.encode(jsonEncode(payload)).length > 45000) _bad('invalid_payload');
        for (final key in ['companyId','company_id']) {
          if (payload.containsKey(key) && payload[key] != companyId) _bad('scope_mismatch');
        }
      } else if (payload != null) {
        _bad('invalid_tombstone');
      }
      final key = _recordKey(row);
      if (versions.containsKey(key)) _bad('duplicate_change');
      versions[key] = row['localVersion'] as int;
    }
    final body = jsonEncode({
      'operation_id':operationId,'deviceId':deviceId,'platform':platform,'changes':changes
    });
    if (utf8.encode(body).length > 900000) _bad('batch_too_large');
    return CentralBatch._(companyId,epoch,body,versions);
  }
}

/// No refresh token or shared key is stored here. The caller supplies a
/// short-lived token from the verified session. The expected epoch is provisioned
/// explicitly, not adopted automatically from a server response.
class NeonSyncTransport {
  final Uri origin;
  final String expectedEpoch;
  final String expectedAccount;
  final String? expectedCompany;
  final SessionToken token;
  final CentralSender _send;
  NeonSyncTransport({required this.origin,required this.expectedEpoch,
    required this.expectedAccount,this.expectedCompany,required this.token,CentralSender? sender})
    : _send = sender ?? _https {
    if (origin.scheme != 'https' || origin.host.isEmpty ||
        origin.userInfo.isNotEmpty || origin.hasQuery || origin.hasFragment ||
        (origin.path.isNotEmpty && origin.path != '/') ||
        !_epoch.hasMatch(expectedEpoch) || expectedAccount.trim().isEmpty ||
        expectedAccount.length>512 || (expectedCompany!=null && !_uuid.hasMatch(expectedCompany!))) _bad('invalid_configuration');
  }

  Future<Map<String,dynamic>> _request(String method,String path,
      {Map<String,String>? query,String? body}) async {
    final session = await token();
    if (session == null || session.isEmpty || session.length > 8192 ||
        !RegExp(r'^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$').hasMatch(session)) {
      _bad('authentication_required');
    }
    // Check the token subject locally to prevent switching accounts mid-batch.
    // This is only a routing guard: signature and authority are verified by API.
    try {
      final claims=jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(session.split('.')[1]))));
      if(claims is! Map || claims['sub']!=expectedAccount) _bad('session_account_mismatch');
    } on CentralSyncException { rethrow; }
      catch (_) { _bad('authentication_required'); }
    final uri = origin.replace(path:path,queryParameters:query);
    CentralResponse response;
    try {
      response = await _send(method,uri,session,body).timeout(const Duration(seconds:30));
    } on CentralSyncException { rethrow; }
      catch (_) { _bad('connection_unavailable'); }
    if (response.status != 200) {
      _bad(switch(response.status) {
        401 => 'authentication_required', 403 => 'forbidden',
        409 => 'sync_conflict', 413 => 'batch_too_large',
        503 => 'central_not_ready', _ => 'request_failed'
      });
    }
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String,dynamic> || decoded['ok'] != true) _bad();
      return decoded;
    } on CentralSyncException { rethrow; }
      catch (_) { _bad(); }
  }

  Future<void> verifyEpoch() async {
    final r = await _request('GET','/api/v1/sync/capabilities');
    if (r['protocol'] != 'sst-sync-v1' || r['epoch'] != expectedEpoch) {
      _bad('epoch_mismatch');
    }
  }

  Future<Map<String,dynamic>> push(CentralBatch batch) async {
    if (batch.epoch != expectedEpoch) _bad('epoch_mismatch');
    if(expectedCompany!=null && batch.companyId!=expectedCompany) _bad('scope_mismatch');
    await verifyEpoch();
    final r = await _request('POST','/api/v1/companies/${batch.companyId}/sync/push',
        query:{'epoch':expectedEpoch},body:batch.body);
    final accepted = r['acceptedChanges'], conflicts = r['conflicts'];
    if (accepted is! List || conflicts is! List || !_version(r['version']) ||
        r['processed'] != batch.localVersions.length ||
        r['accepted'] != accepted.length) _bad();
    final seen = <String>{};
    for (final row in [...accepted,...conflicts]) {
      if (row is! Map || !_version(row['serverVersion']) ||
          (row['serverVersion'] as int) > (r['version'] as int)) _bad();
      final key = _recordKey(row);
      if (!batch.localVersions.containsKey(key) ||
          row['localVersion'] != batch.localVersions[key] ||
          !seen.add(key)) _bad();
    }
    if (seen.length != batch.localVersions.length) _bad();
    // Only acceptedChanges may be acknowledged by the local transaction.
    // Conflicts and newer local edits must remain dirty.
    return r;
  }

  /// Only explicit, frozen publication requests; retry the identical body.
  Future<Map<String,dynamic>> publishInspection(String companyId,String body) async {
    if(expectedCompany!=null&&companyId!=expectedCompany) _bad('scope_mismatch');
    if(!_uuid.hasMatch(companyId)||body.isEmpty||utf8.encode(body).length>490000) _bad('invalid_publication');
    await verifyEpoch();
    final r=await _request('POST','/api/v1/companies/$companyId/sync/publish-inspection',
      query:{'epoch':expectedEpoch},body:body);
    if(r['status']!='published'||r['inspectionId'] is! String||
      !_uuid.hasMatch(r['inspectionId'] as String)||r['findings'] is! int||
      (r['findings'] as int)<0||(r['findings'] as int)>100) _bad();
    return r;
  }

  Future<Map<String,dynamic>> pull(String companyId,int since,{int limit=100}) async {
    if(expectedCompany!=null && companyId!=expectedCompany) _bad('scope_mismatch');
    if (!_uuid.hasMatch(companyId) || !_version(since) || limit<1 || limit>500) _bad('invalid_cursor');
    await verifyEpoch();
    final r = await _request('GET','/api/v1/companies/$companyId/sync/pull',
        query:{'epoch':expectedEpoch,'sinceVersion':'$since','limit':'$limit'});
    final rows = r['changes'], next = r['nextSinceVersion'], version = r['version'];
    if (rows is! List || rows.length > limit || !_version(next) || !_version(version) ||
        (next as int) < since || next > (version as int) ||
        r['hasMore'] != (next < version)) _bad();
    var last = since;
    for (final row in rows) {
      if (row is! Map || row['companyId'] != companyId || !_tables.contains(row['table']) ||
          !_id(row['id']) || !_version(row['serverVersion']) ||
          (row['serverVersion'] as int) <= last || row['deleted'] is! bool ||
          (row['deleted']==false && row['payload'] is! Map)) _bad();
      last = row['serverVersion'] as int;
    }
    if (last != next) _bad();
    // Commit validated changes and cursor together, never overwrite dirty local data.
    return r;
  }

  static Future<CentralResponse> _https(String method,Uri uri,String token,String? body) async {
    final client = HttpClient()..connectionTimeout=const Duration(seconds:10);
    try {
      return await (() async {
        final req = await client.openUrl(method,uri);
        req.followRedirects=false;
        req.headers.set(HttpHeaders.authorizationHeader,'Bearer $token');
        req.headers.set(HttpHeaders.acceptHeader,'application/json');
        if (body != null) {
          req.headers.contentType=ContentType.json;
          req.write(body);
        }
        final res=await req.close();
        if (res.statusCode != 200) return CentralResponse(res.statusCode,'');
        final buffer=<int>[];
        await for(final chunk in res) {
          if (buffer.length+chunk.length>25000000) _bad('response_too_large');
          buffer.addAll(chunk);
        }
        return CentralResponse(res.statusCode,utf8.decode(buffer));
      })().timeout(const Duration(seconds:25));
    } finally { client.close(force:true); }
  }
}
