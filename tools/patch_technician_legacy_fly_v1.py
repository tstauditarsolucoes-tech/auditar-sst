#!/usr/bin/env python3
"""Old technician actions on the Fly homologation (20261229).

Applies to the assembled original app (Web chain after the Minha CIPA patch and
before the layout patch). In the new central mode the old transport
(AppsScriptHttp.postJson) used to refuse every action. Now the actions that
already have a route on the new central go there, as the same JSON, signed by
the device session; every other action stays refused. First action: the
technician agenda (agenda_tecnicos_v1), whose ADM form also lists the
technicians from that route. Every anchor must match once.
"""
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent / 'technician_legacy_fly_v1'


def _read(path: Path):
    raw = path.read_bytes().decode('utf-8')
    crlf = '\r\n' in raw
    return (raw.replace('\r\n', '\n') if crlf else raw), crlf


def _write(path: Path, text: str, crlf: bool) -> None:
    path.write_bytes((text.replace('\n', '\r\n') if crlf else text).encode('utf-8'))


def replace_once(path: Path, old: str, new: str) -> None:
    # Keep each file's own line endings (some original files use CRLF).
    text, crlf = _read(path)
    count = text.count(old)
    if count != 1:
        raise SystemExit(f'{path}: expected one anchor, found {count}: {old[:80]!r}')
    _write(path, text.replace(old, new), crlf)


def append_once(path: Path, marker: str, addition: str) -> None:
    text, crlf = _read(path)
    if marker in text:
        raise SystemExit(f'{path}: already patched ({marker!r})')
    _write(path, text.rstrip('\n') + '\n' + addition, crlf)


def main(root: Path) -> None:
    lib = root / 'lib'
    auth = lib / 'neon_pilot' / 'neon_device_auth_v1.dart'
    if 'technicianLegacyActions' in _read(auth)[0]:
        raise SystemExit(f'{auth}: already patched')
    anchor = '  Future<Map<String,dynamic>> originalAi(String selectedCompanyId,Map<String,dynamic> payload)async{\n'
    replace_once(auth, anchor, (HERE / 'device_auth_methods.dart.txt').read_text(encoding='utf-8') + anchor)

    session = lib / 'neon_pilot' / 'neon_original_session_v1.dart'
    replace_once(session, '  static bool canAccess(String id)=>',
                 '  // Fly QA (20261229): old technician actions that now have a route on the central.\n'
                 '  static bool legacyActionAllowed(Object? action)=>action is String&&NeonDeviceAuth.technicianLegacyActions.contains(action);\n'
                 '  static Future<Map<String,dynamic>> legacyAction(String action,Map<String,Object?> payload)async{\n'
                 '    final session=_auth;\n'
                 "    if(session==null||session.profile==null)throw StateError('Sessão encerrada. Entre novamente.');\n"
                 '    return session.technicianLegacyAction(action,payload);\n'
                 '  }\n'
                 '  static bool canAccess(String id)=>')

    transport = lib / 'services' / 'apps_script_http.dart'
    replace_once(transport, "import '../neon_pilot/neon_original_session_v1.dart';\n",
                 "import '../neon_pilot/neon_original_session_v1.dart';\n"
                 "import '../neon_pilot/neon_sync_transport_v1.dart' show CentralSyncException;\n")
    replace_once(transport, "    if(neonOriginalQa)throw StateError('Transporte antigo desabilitado nesta homologação.');\n",
                 "    if(neonOriginalQa){\n"
                 "      // Fly QA (20261229): only the old actions that already have a route on\n"
                 "      // the new central go there, as the same JSON; the rest stays refused.\n"
                 "      final action=(payload is Map)?payload['action']:null;\n"
                 "      if(!NeonOriginalSession.legacyActionAllowed(action))throw StateError('Transporte antigo desabilitado nesta homologação.');\n"
                 "      return legacyCentralResponse(()=>NeonOriginalSession.legacyAction(action as String,Map<String,Object?>.from(payload as Map)));\n"
                 "    }\n")
    append_once(transport, 'Future<http.Response> legacyCentralResponse(',
                (HERE / 'transport_bridge.dart.txt').read_text(encoding='utf-8'))

    agenda = lib / 'screens' / 'technician_agenda_screen.dart'
    replace_once(agenda, "import '../services/web_service_config.dart';\n",
                 "import '../services/web_service_config.dart';\n"
                 "import '../neon_pilot/neon_original_session_v1.dart' show neonOriginalQa;\n")
    replace_once(agenda, "    var endpoint = WebServiceConfig.endpoint.trim();\n",
                 "    // Fly QA (20261229): in the new central the route comes from the signed-in\n"
                 "    // session and the old endpoint setting is not used; a reserved name stands in.\n"
                 "    var endpoint = neonOriginalQa ? 'https://central.invalid/' : WebServiceConfig.endpoint.trim();\n")
    replace_once(agenda, "            ? AuthService.listUsers()\n",
                 "            ? (neonOriginalQa ? _centralTechnicians() : AuthService.listUsers())\n")
    replace_once(agenda, "  Future<void> _load() async {\n",
                 "  // Fly QA (20261229): the ADM form lists the technicians from the agenda route\n"
                 "  // (legacy ids, names and shared companies); the old user list stays closed.\n"
                 "  Future<List<AuditarUser>> _centralTechnicians() async {\n"
                 "    final result = await _post({'operation': 'technicians'});\n"
                 "    final raw = result['technicians'];\n"
                 "    if (raw is! List) throw StateError('A Central retornou uma lista inválida.');\n"
                 "    return raw.whereType<Map>().map((e) => AuditarUser.fromMap(Map<String, dynamic>.from(e))).toList();\n"
                 "  }\n\n"
                 "  Future<void> _load() async {\n")

    test_dir = root / 'test'
    test_dir.mkdir(exist_ok=True)
    (test_dir / 'sst_technician_legacy_fly_v1_test.dart').write_text(
        (HERE / 'sst_technician_legacy_fly_v1_test.dart').read_text(encoding='utf-8'), encoding='utf-8')


if __name__ == '__main__':
    if len(sys.argv) != 2:
        raise SystemExit('usage: patch_technician_legacy_fly_v1.py APP_ROOT')
    main(Path(sys.argv[1]))
