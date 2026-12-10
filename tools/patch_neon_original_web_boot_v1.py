#!/usr/bin/env python3
"""Web-only adaptation of the existing assembled Windows QA candidate.
Run AFTER native artifact is saved. No alternate app, production login, or API.
"""
from pathlib import Path
import argparse,re

def change_main(s):
    if "import 'neon_pilot/neon_original_session_v1.dart';" not in s:
        raise ValueError('Original Neon entry missing')
    if not re.search(r'runApp\(\s*const AuditarSstApp\(\)\s*\)',s):
        raise ValueError('Original root widget changed')
    anchor='WidgetsFlutterBinding.ensureInitialized();'
    if s.count(anchor)!=1 or 'ORIGINAL_WEB_QA_BOOT' in s:
        raise ValueError('Original startup ambiguous')
    # Bypass native filesystem/platform setup, not the original root widget.
    s=s.replace(anchor,anchor+"""
  if (kIsWeb && neonOriginalQa) {
    // ORIGINAL_WEB_QA_BOOT: native directories and FFI cannot run in a browser.
    databaseFactory = databaseFactoryFfiWeb;
    debugPrint('ORIGINAL_WEB_BOOT_FACTORY_READY');
    runApp(const AuditarSstApp());
    if (const bool.fromEnvironment('SST_WEB_SQLITE_SMOKE')) {
      _originalWebSqliteSmoke();
    }
    return;
  }
""",1)
    return ("import 'package:flutter/foundation.dart' show kIsWeb, debugPrint;\n"
            "import 'package:sqflite_common_ffi_web/sqflite_ffi_web.dart' show databaseFactoryFfiWeb;\n"
            +s+"""
// Isolated CI probe. Never accesses an account or the original database.
// Disabled unless explicitly compiled with SST_WEB_SQLITE_SMOKE.
Future<void> _originalWebSqliteSmoke() async {
  final name = 'sst-web-ci-synthetic-sqlite-${DateTime.now().microsecondsSinceEpoch}.db';
  final factory = databaseFactoryFfiWeb;
  var phase = 'open';
  try {
    final db = await factory.openDatabase(name);
    try {
      phase = 'create';
      await db.execute('CREATE TABLE probe (id INTEGER PRIMARY KEY, value TEXT NOT NULL)');
      phase = 'transaction';
      await db.transaction((tx) async {
        await tx.insert('probe', {'id': 1, 'value': 'sst-ci-only'});
      });
    } finally {
      await db.close();
    }
    phase = 'reopen';
    final reopened = await factory.openDatabase(name);
    try {
      phase = 'read';
      final rows = await reopened.query('probe');
      if (rows.length != 1 || rows.single['value'] != 'sst-ci-only') {
        throw StateError('SQLite re-open check failed');
      }
    } finally {
      await reopened.close();
    }
    phase = 'delete-after';
    await factory.deleteDatabase(name);
    debugPrint('ORIGINAL_WEB_SQLITE_REOPEN_OK');
  } catch (error, stack) {
    debugPrint('ORIGINAL_WEB_SQLITE_REOPEN_FAILED: $phase: $error');
    debugPrint('ORIGINAL_WEB_SQLITE_STACK: $stack');
  }
}
""")

def guard_platform(s, *, windows_layout=False):
    # Apply only to the generated browser candidate. Native assembly is saved
    # first. Use Windows layout only in UI, not in filesystem/service code.
    # Dart IO's OS predicates throw on the browser.
    pat=r'\bPlatform\.is(Windows|Android|IOS|MacOS|Linux|Fuchsia)\b'
    def replace(m):
        value=m.group(0)
        if m.group(1)=='Windows' and windows_layout:
            return '(sstOriginalIsWeb || '+value+')'
        return '(!sstOriginalIsWeb && '+value+')'
    out=re.sub(pat,replace,s)
    out=re.sub(r'\bPlatform\.operatingSystemVersion\b',
        "(sstOriginalIsWeb ? 'browser' : Platform.operatingSystemVersion)",out)
    out=re.sub(r'\bPlatform\.operatingSystem\b',
        "(sstOriginalIsWeb ? 'web' : Platform.operatingSystem)",out)
    if out!=s:
        # Alias avoids conflicts with existing imports or local declarations.
        # Insert after a library directive if one exists.
        directive="import 'package:flutter/foundation.dart' as sstWebFoundation;\n"
        out=out.replace('sstOriginalIsWeb','sstWebFoundation.kIsWeb')
        library=re.search(r'(?m)^library\s+[^;]*;\s*',out)
        if library:out=out[:library.end()]+'\n'+directive+out[library.end():]
        else:out=directive+out
    return out

def self_test_guards():
    s="import 'dart:io';\nfinal a=Platform.isWindows; final b=Platform.isAndroid; final c=Platform.operatingSystem;"
    assert '(!sstWebFoundation.kIsWeb && Platform.isWindows)' in guard_platform(s)
    assert '(sstWebFoundation.kIsWeb || Platform.isWindows)' in guard_platform(s,windows_layout=True)
    assert "sstWebFoundation.kIsWeb ? 'web' : Platform.operatingSystem" in guard_platform(s)
    assert guard_platform("final x=42;")=="final x=42;"

WEB_SQLITE_ADAPTER='1.3.2'

def pin_web_adapter(s):
    # Browser assembly only; this combination passed the isolated Chrome lab.
    # Always enforce the validated adapter, including an existing stale pin.
    if s.count('\ndependencies:\n')!=1:
        raise ValueError('Dependencies marker missing')
    start=s.index('\ndependencies:\n')+len('\ndependencies:\n')
    end_match=re.search(r'(?m)^[^ \t#\n][^\n]*:',s[start:])
    end=start+end_match.start() if end_match else len(s)
    deps=s[start:end]
    pattern=r'(?m)^  sqflite_common_ffi_web:[^\n]*
    main=root/'lib/main.dart'
    pub=root/'pubspec.yaml'
    changed={}
    for p in sorted((root/'lib').rglob('*.dart')):
        if 'neon_pilot' in p.relative_to(root/'lib').parts:
            continue
        original=p.read_text(encoding='utf-8')
        value=change_main(original) if p==main else original
        # Only the original login and splash use Windows-style layout.
        # Other predicates remain false on Web to avoid native execution.
        ui=p.name in ('login_screen.dart','splash_screen.dart')
        value=guard_platform(value,windows_layout=ui)
        if value!=original:changed[p]=value
    print('ORIGINAL_WEB_PLATFORM_ADAPTED_FILES',len(changed))
    s=pub.read_text(encoding='utf-8')
    s=pin_web_adapter(s)
    changed[pub]=s
    for p,s in changed.items():p.write_text(s,encoding='utf-8',newline='\n')
    print('ORIGINAL_WEB_QA_BOOT_ADAPTED; original root/login/splash kept; runtime pending')

if __name__=='__main__':
    self_test_guards();self_test_web_adapter();p=argparse.ArgumentParser();p.add_argument('app',type=Path);apply(p.parse_args().app)

    hits=list(re.finditer(pattern,deps))
    if len(hits)>1:raise ValueError('Duplicate SQLite Web adapter')
    line='  sqflite_common_ffi_web: '+WEB_SQLITE_ADAPTER
    if hits:
        # Refuse multiline dependency specifications rather than corrupt YAML.
        if not hits[0].group(0).split(':',1)[1].strip():
            raise ValueError('Multiline SQLite Web adapter requires review')
        deps=re.sub(pattern,line,deps,count=1)
    else:
        deps=line+'\n'+deps
    return s[:start]+deps+s[end:]

def self_test_web_adapter():
    sample="name: qa\n\ndependencies:\n  flutter:\n    sdk: flutter\n  sqflite_common_ffi: 2.4.7\n\ndev_dependencies:\n  test: any\n"
    pinned=pin_web_adapter(sample)
    assert pinned.count('  sqflite_common_ffi_web: 1.3.2\n')==1
    assert '  sqflite_common_ffi: 2.4.7\n' in pinned
    assert '\ndev_dependencies:\n  test: any\n' in pinned
    assert pin_web_adapter(pinned)==pinned
    assert pin_web_adapter(pinned.replace('1.3.2','1.0.0'))==pinned
    for invalid in ('name: qa\n',pinned.replace('  sqflite_common_ffi_web: 1.3.2\n','  sqflite_common_ffi_web:\n    path: ../adapter\n')):
        try:pin_web_adapter(invalid)
        except ValueError:pass
        else:raise AssertionError('Ambiguous adapter must fail closed')
    print('ORIGINAL_WEB_SQLITE_ADAPTER_PIN_OK')

def apply(root):
    main=root/'lib/main.dart'
    pub=root/'pubspec.yaml'
    changed={}
    for p in sorted((root/'lib').rglob('*.dart')):
        if 'neon_pilot' in p.relative_to(root/'lib').parts:
            continue
        original=p.read_text(encoding='utf-8')
        value=change_main(original) if p==main else original
        # Only the original login and splash use Windows-style layout.
        # Other predicates remain false on Web to avoid native execution.
        ui=p.name in ('login_screen.dart','splash_screen.dart')
        value=guard_platform(value,windows_layout=ui)
        if value!=original:changed[p]=value
    print('ORIGINAL_WEB_PLATFORM_ADAPTED_FILES',len(changed))
    s=pub.read_text(encoding='utf-8')
    s=pin_web_adapter(s)
    changed[pub]=s
    for p,s in changed.items():p.write_text(s,encoding='utf-8',newline='\n')
    print('ORIGINAL_WEB_QA_BOOT_ADAPTED; original root/login/splash kept; runtime pending')

if __name__=='__main__':
    self_test_guards();p=argparse.ArgumentParser();p.add_argument('app',type=Path);apply(p.parse_args().app)
