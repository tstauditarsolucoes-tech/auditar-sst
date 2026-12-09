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
  const name = 'sst-web-ci-synthetic-sqlite-v1.db';
  final factory = databaseFactoryFfiWeb;
  try {
    await factory.deleteDatabase(name);
    final db = await factory.openDatabase(name);
    try {
      await db.execute('CREATE TABLE probe (id INTEGER PRIMARY KEY, value TEXT NOT NULL)');
      await db.transaction((tx) async {
        await tx.insert('probe', {'id': 1, 'value': 'sst-ci-only'});
      });
    } finally {
      await db.close();
    }
    final reopened = await factory.openDatabase(name);
    try {
      final rows = await reopened.query('probe');
      if (rows.length != 1 || rows.single['value'] != 'sst-ci-only') {
        throw StateError('SQLite re-open check failed');
      }
    } finally {
      await reopened.close();
    }
    await factory.deleteDatabase(name);
    debugPrint('ORIGINAL_WEB_SQLITE_REOPEN_OK');
  } catch (error) {
    debugPrint('ORIGINAL_WEB_SQLITE_REOPEN_FAILED: ${error.runtimeType}');
  }
}
""")

def guard_platform(s):
    # Guard all OS predicates in the two original entry screens. Preserve
    # Windows layout for Web, and do not call dart:io Platform in Chrome.
    if re.search(r'\bPlatform\.isWindows\b',s):
        s=re.sub(r'\bPlatform\.isWindows\b','(kIsWeb || Platform.isWindows)',s)
    for name in ('Android','IOS','MacOS','Linux','Fuchsia'):
        s=re.sub(r'\bPlatform\.is'+name+r'\b','(!kIsWeb && Platform.is'+name+')',s)
    if "kIsWeb" in s and not re.search(r"import\s+['\"]package:flutter/foundation.dart['\"]",s):
        s="import 'package:flutter/foundation.dart' show kIsWeb;\n"+s
    return s

def apply(root):
    main=root/'lib/main.dart'
    login=root/'lib/screens/login_screen.dart'
    splash=root/'lib/screens/splash_screen.dart'
    pub=root/'pubspec.yaml'
    changed={main:change_main(main.read_text(encoding='utf-8'))}
    for p in (login,splash):
        changed[p]=guard_platform(p.read_text(encoding='utf-8'))
    s=pub.read_text(encoding='utf-8')
    if not re.search(r'(?m)^  sqflite_common_ffi_web:',s):
        if s.count('\ndependencies:\n')!=1:raise ValueError('Dependencies marker missing')
        s=s.replace('\ndependencies:\n','\ndependencies:\n  sqflite_common_ffi_web: 1.0.0\n',1)
    changed[pub]=s
    for p,s in changed.items():p.write_text(s,encoding='utf-8',newline='\n')
    print('ORIGINAL_WEB_QA_BOOT_ADAPTED; original root/login/splash kept; runtime pending')

if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('app',type=Path);apply(p.parse_args().app)
