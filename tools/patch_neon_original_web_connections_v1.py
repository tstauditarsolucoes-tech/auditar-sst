#!/usr/bin/env python3
"""Correct the original Web settings and connectivity badge, without native changes.

Apply to the verified assembled source checkpoint before compiling the Web.
The two exact source hashes prevent accidental edits to a different version.
"""
import argparse
import hashlib
from pathlib import Path

SETTINGS = 'lib/screens/settings_screen.dart'
BADGE = 'lib/widgets/field_connectivity_badge.dart'
EXPECTED = {
    SETTINGS: '10b6dafe87b4cbc50fabee5ec6b57751634f713e587f18d09f650aedd725dc52',
    BADGE: '2cd81b84c82d08cb81117e89d6d537a965bdb2f7fe28705dfcda12ad8182bfe1',
}

def once(s, old, new):
    if s.count(old) != 1:
        raise ValueError(f'Unexpected anchor ({s.count(old)}): {old[:120]}')
    return s.replace(old, new, 1)

def settings(s):
    s = once(s, "import '../database.dart';",
        "import '../database.dart';\n"
        "import '../neon_pilot/neon_original_session_v1.dart' show neonOriginalWebProduction;\n"
        "import '../widgets/field_connectivity_badge.dart';\n")
    s = once(s, 'class _SettingsScreenState extends State<SettingsScreen> {',
        'class _SettingsScreenState extends State<SettingsScreen> {\n'
        '  static const _centralWeb = sstWebFoundation.kIsWeb && neonOriginalWebProduction;')
    s = once(s, '''    _deviceSyncSubscription = DeviceSyncService.events.listen((_) {
      if (mounted && !deviceSyncBusy) _loadSyncStatus();
    });''', '''    if (!_centralWeb) {
      _deviceSyncSubscription = DeviceSyncService.events.listen((_) {
        if (mounted && !deviceSyncBusy) _loadSyncStatus();
      });
    }''')
    s = once(s, '  Future<void> _loadSyncStatus() async {\n',
        '  Future<void> _loadSyncStatus() async {\n    if (_centralWeb) return;\n')
    for key, fallback, web in [
        ('management_panel_endpoint', '', ''),
        ('management_panel_sync_key', '', ''),
        ('drive_enabled', 'false', 'false'),
        ('drive_auto_upload', 'true', 'false'),
        ('drive_account_email', '', ''),
    ]:
        old=f"        db.getSetting('{key}', fallback: '{fallback}'),"
        s=once(s, old, f"        _centralWeb ? Future<String>.value('{web}') : db.getSetting('{key}', fallback: '{fallback}'),")
    s=once(s, 'final endpointError = _appsScriptUrlError(panelEndpoint.text);',
        'final endpointError = _centralWeb ? null : _appsScriptUrlError(panelEndpoint.text);')
    old='''    await db.setSetting(
      'drive_auto_upload',
      driveAutoUpload ? 'true' : 'false',
    );

    await db.setSetting('management_panel_endpoint', panelEndpoint.text.trim());
    await db.setSetting('management_panel_sync_key', panelSyncKey.text.trim());
    await db.setSetting('last_automatic_panel_sync', '');'''
    new='''    if (!_centralWeb) {
      await db.setSetting(
        'drive_auto_upload',
        driveAutoUpload ? 'true' : 'false',
      );
      await db.setSetting('management_panel_endpoint', panelEndpoint.text.trim());
      await db.setSetting('management_panel_sync_key', panelSyncKey.text.trim());
      await db.setSetting('last_automatic_panel_sync', '');
    }'''
    s=once(s,old,new)
    begin="""                const SizedBox(height: 28),
                Text(
                  'Google Drive',"""
    end="""                const SizedBox(height: 28),
                Text(
                  'Segurança dos dados',"""
    if s.count(begin)!=1 or s.count(end)!=1 or s.index(begin)>=s.index(end):
        raise ValueError('Unexpected legacy settings block')
    a,b=s.index(begin),s.index(end)
    original=s[a:b]
    replacement="""                if (_centralWeb) ...[
                  const SizedBox(height: 28),
                  Text(
                    'Conexões do sistema',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Card(
                    child: Padding(
                      padding: EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(children: [
                            Expanded(child: Text(
                              'Servidor único Auditar SST',
                              style: TextStyle(fontWeight: FontWeight.w800),
                            )),
                            FieldConnectivityBadge(),
                          ]),
                          SizedBox(height: 6),
                          Text('O endereço da Central vem configurado no Web. Não é necessário informar URL do Apps Script, chave de sincronização ou conectar o Google Drive.'),
                          SizedBox(height: 6),
                          Text('Toque na nuvem para conferir se o servidor e o banco respondem. Essa indicação não confirma o envio de todas as suas vistorias.'),
                          SizedBox(height: 6),
                          Text('Integração em homologação: recursos ainda não validados permanecem pendentes.'),
                        ],
                      ),
                    ),
                  ),
                ] else ...[
"""
    s=s[:a]+replacement+original+"                ],\n"+s[b:]
    return s

def badge(s):
    s=once(s, "import 'dart:io';",
        "import 'dart:io';\n"
        "import 'dart:convert';\n"
        "import 'package:flutter/foundation.dart' show kIsWeb;\n"
        "import 'package:http/http.dart' as http;\n"
        "import '../neon_pilot/neon_original_session_v1.dart' show neonOriginalWebProduction, neonWebProductionOrigin;")
    s=once(s, '  bool? online;', '''  static const _centralWeb = kIsWeb && neonOriginalWebProduction;
  bool? online;
  int _probeGeneration = 0;

  Future<bool> _checkCentral() async {
    if (Uri.base.scheme != 'https' || Uri.base.origin != neonWebProductionOrigin) {
      return false;
    }
    final client = http.Client();
    try {
      return await (() async {
        final request = http.Request('GET', Uri.base.resolve('/api/health'))
          ..followRedirects = false
          ..headers['Accept'] = 'application/json';
        final response = await client.send(request);
        if (response.statusCode != 200 ||
            response.headers['content-type']?.split(';').first.trim() != 'application/json') {
          return false;
        }
        final bytes = <int>[];
        await for (final part in response.stream) {
          if (bytes.length + part.length > 4096) return false;
          bytes.addAll(part);
        }
        final data = jsonDecode(utf8.decode(bytes));
        // Readiness only: no token, no legacy request, no claim of completed sync.
        return data is Map && data['ok'] == true &&
            data['service'] == 'auditar-sst-prod' &&
            data['environment'] == 'producao' &&
            data['database'] == 'ready' && data['apiEnabled'] == true;
      })().timeout(const Duration(seconds: 8));
    } catch (_) {
      return false;
    } finally {
      client.close();
    }
  }''')
    s=once(s, '''  Future<void> _check() async {
    if (mounted) setState(() => online = null);''', '''  Future<void> _check() async {
    if (_centralWeb) {
      final generation = ++_probeGeneration;
      if (mounted) setState(() => online = null);
      final connected = await _checkCentral();
      if (mounted && generation == _probeGeneration) {
        setState(() => online = connected);
      }
      return;
    }
    if (mounted) setState(() => online = null);''')
    s=once(s, """    final label =
        value == null ? 'Conferindo conexão' : (value ? 'Online' : 'Offline');""", """    final label = _centralWeb
        ? (value == null ? 'Conferindo Central' : (value ? 'Central acessível' : 'Central indisponível'))
        : (value == null ? 'Conferindo conexão' : (value ? 'Online' : 'Offline'));""")
    return s

def transform(root, write):
    transforms={SETTINGS: settings,BADGE:badge}
    output={}
    for name,fn in transforms.items():
        p=root/name
        raw=p.read_bytes()
        if hashlib.sha256(raw).hexdigest()!=EXPECTED[name]:
            raise ValueError('Source checkpoint mismatch: '+name)
        # Preserve the line-ending convention of each original file.
        s=raw.decode('utf-8').replace('\r\n','\n')
        result=fn(s)
        assert result!=s
        assert '_centralWeb' in result
        if name==SETTINGS:
            a=result.index('if (_centralWeb) ...[')
            b=result.index('] else ...[',a)
            assert 'Servidor único Auditar SST' in result[a:b]
            assert "labelText: 'URL do Google Apps Script'" not in result[a:b]
            assert "labelText: 'URL do Google Apps Script'" in result[b:]
            assert "if (!_centralWeb) {\n      await db.setSetting(" in result
        else:
            assert "Uri.base.resolve('/api/health')" in result
            assert "data['database'] == 'ready'" in result
            assert 'followRedirects = false' in result
            assert "script.google.com" in result
            assert 'generation == _probeGeneration' in result
        if b'\r\n' in raw:
            result=result.replace('\n','\r\n')
        output[p]=result.encode('utf-8')
    if write:
        for p,raw in output.items():p.write_bytes(raw)
    print('WEB_CONNECTIONS_CHECKPOINT_OK: '+', '.join(p.name for p in output))

if __name__=='__main__':
    parser=argparse.ArgumentParser()
    parser.add_argument('root',type=Path)
    parser.add_argument('--check',action='store_true',help='Validate exact source and transformation without changing files.')
    args=parser.parse_args()
    transform(args.root,not args.check)
