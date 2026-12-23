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

# These exact versions passed the previous isolated SQLite Web lifecycle lab.
# Do not allow a transitive dependency upgrade to silently alter the worker.
WEB_SQLITE_VERSIONS={
    'sqflite_common_ffi_web':'1.3.2',
    'sqflite_common_ffi':'2.4.7',
    'sqlite3':'3.9.3',
}

def pin_web_adapter(s):
    # Only the generated Web candidate is modified.
    marker='\ndependencies:\n'
    if s.count(marker)!=1:raise ValueError('Dependencies marker missing')
    start=s.index(marker)+len(marker)
    tail=s[start:]
    end_match=re.search(r'(?m)^[^ \t#\n][^\n]*:',tail)
    end=end_match.start() if end_match else len(tail)
    deps=tail[:end]
    # Never silently override a path/git/dev/override dependency.
    for package,version in WEB_SQLITE_VERSIONS.items():
        pattern=r'(?m)^  '+re.escape(package)+r':[^\n]*$'
        hits=list(re.finditer(pattern,deps))
        if len(hits)>1:raise ValueError('Duplicate SQLite Web dependency: '+package)
        if re.search(pattern, s[:start]+tail[end:]):
            raise ValueError('SQLite Web dependency outside dependencies: '+package)
        line='  '+package+': '+version
        if hits:
            value=hits[0].group(0).split(':',1)[1].strip()
            if not value or not re.fullmatch(r"['\"]?[-+^~<>=0-9.*xX \t]+['\"]?(?:\s*#.*)?",value):
                raise ValueError('Non-version SQLite Web dependency requires review: '+package)
            deps=re.sub(pattern,line,deps,count=1)
        else:
            deps=line+'\n'+deps
    return s[:start]+deps+tail[end:]

def self_test_web_adapter():
    sample="name: qa\n\ndependencies:\n  flutter:\n    sdk: flutter\n  sqflite_common_ffi: ^2.3.6\n  sqlite3: ^3.9.0\n\ndev_dependencies:\n  test: any\n"
    pinned=pin_web_adapter(sample)
    for package,version in WEB_SQLITE_VERSIONS.items():
        assert pinned.count('  '+package+': '+version+'\n')==1
    assert '\ndev_dependencies:\n  test: any\n' in pinned
    assert pin_web_adapter(pinned)==pinned
    assert pin_web_adapter(pinned.replace('2.4.7','2.4.8'))==pinned
    for invalid in (
        'name: qa\n',
        pinned.replace('  sqflite_common_ffi_web: 1.3.2\n','  sqflite_common_ffi_web:\n    path: ../adapter\n'),
        pinned+'\ndependency_overrides:\n  sqlite3: 3.10.0\n',
        pinned.replace('  sqlite3: 3.9.3\n','  sqlite3: 3.9.3\n  sqlite3: 3.9.4\n'),
        pinned.replace('  sqlite3: 3.9.3\n','  sqlite3: any\n').replace('sqlite3: any','sqlite3: {git: private}'),
    ):
        try:pin_web_adapter(invalid)
        except ValueError:pass
        else:raise AssertionError('Ambiguous dependency must fail closed')
    print('ORIGINAL_WEB_SQLITE_TRIO_PIN_OK')

def self_test_pin():
    initial='name: test\ndependencies:\n  sqflite: any\n'
    expected='name: test\ndependencies:\n  sqlite3: 3.9.3\n  sqflite_common_ffi: 2.4.7\n  sqflite_common_ffi_web: 1.3.2\n  sqflite: any\n'
    assert pin_web_adapter(initial)==expected
    assert pin_web_adapter(expected.replace('1.3.2','1.0.0'))==expected
    assert pin_web_adapter(expected)==expected
    try:
        pin_web_adapter(expected+'  sqflite_common_ffi_web: 1.0.0\n')
    except ValueError:
        pass
    else:
        raise AssertionError('Duplicate adapter accepted')
    print('ORIGINAL_WEB_ADAPTER_PIN_SELF_TEST_OK')

def trace_web_login(s):
    # Fixed, non-sensitive stages of the original QA login; no identifiers,
    # passwords, database names, tokens or exception bodies in these markers.
    stages=[
        ('final p=await NeonOriginalSession.login(username.trim(),password);','auth'),
        ('await AppDatabase.activateUser(user.id,migrateLegacy:false);','activate'),
        ('await seedOriginalQaCompanies(await AppDatabase.instance.database,p,auth.epoch,','seed'),
        ('_currentUser=user;','identity'),
        ('await _writeIdentitySettings();','settings'),
        ('NeonOriginalLibraryBinding.bind(NeonOriginalSession.auth!);','library'),
    ]
    start=s.index('final p=await NeonOriginalSession.login(username.trim(),password);')
    end=s.index('return user;',start)
    block=s[start:end]
    for marker,phase in stages:
        if block.count(marker)!=1:
            raise ValueError('Web login trace anchor missing: '+phase)
        block=block.replace(marker,"sstLoginTrace.debugPrint('ORIGINAL_WEB_LOGIN_STAGE_"+phase.upper()+"');\n        "+marker,1)
    # Split the database getter from seeding so their waits are distinguishable.
    marker='await seedOriginalQaCompanies(await AppDatabase.instance.database,p,auth.epoch,'
    if block.count(marker)!=1:
        raise ValueError('Original company seed anchor changed')
    block=block.replace(marker,
        "final webQaDb=await AppDatabase.instance.database;\n"
        "        sstLoginTrace.debugPrint('ORIGINAL_WEB_LOGIN_STAGE_DB_OPEN');\n"
        "        await seedOriginalQaCompanies(webQaDb,p,auth.epoch,",1)
    block+="sstLoginTrace.debugPrint('ORIGINAL_WEB_LOGIN_STAGE_READY');\n        "
    return "import 'package:flutter/foundation.dart' as sstLoginTrace;\n"+s[:start]+block+s[end:]

def self_test_login_trace():
    fixture="""final p=await NeonOriginalSession.login(username.trim(),password);
        await AppDatabase.activateUser(user.id,migrateLegacy:false);
        await seedOriginalQaCompanies(await AppDatabase.instance.database,p,auth.epoch,
          authorized:()=>true);
        _currentUser=user;
        await _writeIdentitySettings();
        NeonOriginalLibraryBinding.bind(NeonOriginalSession.auth!);
        return user;"""
    out=trace_web_login(fixture)
    for phase in ['AUTH','ACTIVATE','SEED','DB_OPEN','IDENTITY','SETTINGS','LIBRARY','READY']:
        assert out.count('ORIGINAL_WEB_LOGIN_STAGE_'+phase+"'")==1
    assert 'seedOriginalQaCompanies(webQaDb,p,auth.epoch,' in out
    print('ORIGINAL_WEB_LOGIN_TRACE_SELF_TEST_OK')

def trace_web_database(s):
    # Trace only the original database getter. Do not change schema,
    # callbacks, data, or authentication. Every trace contains a fixed label.
    m=re.search(r'Future<Database>\s+get\s+database\s+async\s*\{',s)
    if not m:
        raise ValueError('Original database getter missing')
    end=re.search(r'(?m)^  \}',s[m.end():])
    if not end:
        raise ValueError('Original database getter end missing')
    stop=m.end()+end.end()
    block=s[m.start():stop]
    phases=[]
    def mark(match):
        label=match.group(1).upper()
        phases.append(label)
        return match.group(0)+"\n        sstDbTrace.debugPrint('ORIGINAL_WEB_DB_STAGE_"+label+"');"
    block=re.sub(r'\b(onConfigure|onCreate|onUpgrade|onOpen)\s*:\s*\([^)]*\)\s*async\s*\{',mark,block)
    if not {'ONCONFIGURE','ONCREATE','ONOPEN'}.issubset(phases):
        raise ValueError('Original database callback anchors missing')
    names={'_createSchema','_upgradeSchema','_seedDefaultChecklist','_seedReadyChecklistLibrary',
           '_seedDefaultSettings','_ensurePerformanceIndexes','_ensureTrainingAttendanceSchema'}
    def around(match):
        indent,call,name=match.group(1,2,3)
        if name not in names:
            return match.group(0)
        phase=name[1:].upper()
        return (indent+"sstDbTrace.debugPrint('ORIGINAL_WEB_DB_STAGE_BEFORE_"+phase+"');\n"+
                indent+call+"\n"+indent+"sstDbTrace.debugPrint('ORIGINAL_WEB_DB_STAGE_AFTER_"+phase+"');")
    block=re.sub(r'(?m)^([ \t]*)(await\s+(_\w+)\([^;\n]*\);)[ \t]*$',around,block)
    return "import 'package:flutter/foundation.dart' as sstDbTrace;\n"+s[:m.start()]+block+s[stop:]

def self_test_database_trace():
    source="""class AppDatabase {
  Future<Database> get database async {
    _db = await openDatabase(path,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
      },
      onCreate: (db, version) async {
        await _createSchema(db);
        await _seedDefaultChecklist(db);
      },
      onOpen: (db) async {
        await _seedDefaultChecklist(db);
      });
    return _db!;
  }
}"""
    out=trace_web_database(source)
    assert 'ORIGINAL_WEB_DB_STAGE_ONCONFIGURE' in out
    assert 'ORIGINAL_WEB_DB_STAGE_ONCREATE' in out
    assert 'ORIGINAL_WEB_DB_STAGE_ONOPEN' in out
    assert out.count('ORIGINAL_WEB_DB_STAGE_AFTER_SEEDDEFAULTCHECKLIST')==2
    assert "await db.execute('PRAGMA foreign_keys = ON');" in out
    print('ORIGINAL_WEB_DB_TRACE_SELF_TEST_OK')

def batch_web_ready_library(s):
    # Preserve every original model, ID, conflict rule, update predicate and
    # version marker. Replace only unconsumed sequential write awaits with
    # one ordered SQLite batch, reducing worker round trips in browser.
    m=re.search(r'(?m)^  static Future<void>\s+_seedReadyChecklistLibrary\s*\(\s*Database\s+db\s*\)\s*async\s*\{',s)
    if not m:
        raise ValueError('Ready library seed signature requires review')
    tail=s[m.end():]
    end=re.search(r'(?m)^  \}',tail)
    if not end:
        raise ValueError('Ready library seed end requires review')
    body=tail[:end.start()]
    writes=list(re.finditer(r'(?m)^([ \t]*)await\s+db\.(insert|update)\s*\(',body))
    if len(writes)<2:
        raise ValueError('Ready library seed write shape requires review')
    before,after=body[:writes[0].start()],body[writes[0].start():]
    # Only the version query may precede writes. Do not batch if any later
    # read/control flow could observe uncommitted writes or return prematurely.
    if not re.search(r'\bawait\s+db\.query\s*\(',before):
        raise ValueError('Ready library version read requires review')
    if re.search(r'\breturn\b|\bcontinue\b|\bbreak\b',after):
        # Continue/break may safely control original loops, but require audit
        # rather than silently changing unfamiliar control flow.
        raise ValueError('Ready library control flow requires review')
    rewritten=re.sub(r'(?m)^([ \t]*)await\s+db\.(insert|update)\s*\(',r'\1webLibraryBatch.\2(',body)
    if re.search(r'\bdb\.',rewritten[writes[0].start():]):
        raise ValueError('Ready library interleaved database access requires review')
    if len(re.findall(r'\bwebLibraryBatch\.(?:insert|update)\(',rewritten))!=len(writes):
        raise ValueError('Ready library write count changed')
    # Instantiate outside loops, preserve version-check early return, and
    # commit once including the original version marker. Sqflite callback
    # transaction remains the owner of atomicity; no nested transaction.
    rewritten="\n    final webLibraryBatch = db.batch();"+rewritten
    rewritten+="    await webLibraryBatch.commit(noResult: true);\n"
    print('ORIGINAL_WEB_READY_LIBRARY_BATCH_BOUND',len(writes))
    return s[:m.end()]+rewritten+tail[end.start():]

def self_test_ready_library_batch():
    sample="""class AppDatabase {
  static Future<void> _seedReadyChecklistLibrary(Database db) async {
    final rows=await db.query('settings');
    if(rows.isNotEmpty)return;
    for(final model in models){
      await db.insert('templates', model);
      await db.update('templates', model);
    }
    await db.insert('settings', {'value':'version'});
  }
}"""
    out=batch_web_ready_library(sample)
    assert out.count('webLibraryBatch.insert(')==2
    assert out.count('webLibraryBatch.update(')==1
    assert out.count('await webLibraryBatch.commit(noResult: true);')==1
    assert out.index("await db.query")<out.index("webLibraryBatch.insert")
    assert out.index("webLibraryBatch.insert('settings'")<out.index('await webLibraryBatch.commit')
    try:
        batch_web_ready_library(sample.replace("await db.update('templates', model);","await db.query('templates');"))
    except ValueError:
        pass
    else:
        raise AssertionError('Interleaved read accepted')
    print('ORIGINAL_WEB_READY_LIBRARY_BATCH_SELF_TEST_OK')

def apply(root):
    main=root/'lib/main.dart'
    pub=root/'pubspec.yaml'
    changed={}
    for p in sorted((root/'lib').rglob('*.dart')):
        if 'neon_pilot' in p.relative_to(root/'lib').parts:
            continue
        original=p.read_text(encoding='utf-8')
        value=change_main(original) if p==main else original
        if p.relative_to(root/'lib').as_posix()=='services/auth_service.dart':
            value=trace_web_login(value)
        if p.relative_to(root/'lib').as_posix()=='database.dart':
            value=trace_web_database(batch_web_ready_library(value))
        ui=p.name in ('login_screen.dart','splash_screen.dart')
        value=guard_platform(value,windows_layout=ui)
        if value!=original:changed[p]=value
    print('ORIGINAL_WEB_PLATFORM_ADAPTED_FILES',len(changed))
    changed[pub]=pin_web_adapter(pub.read_text(encoding='utf-8'))
    for p,s in changed.items():p.write_text(s,encoding='utf-8',newline='\n')
    print('ORIGINAL_WEB_QA_BOOT_ADAPTED; original root/login/splash kept; runtime pending')

if __name__=='__main__':
    self_test_guards()
    self_test_pin()
    self_test_web_adapter()
    self_test_login_trace()
    self_test_database_trace()
    self_test_ready_library_batch()
    p=argparse.ArgumentParser()
    p.add_argument('app',type=Path,nargs='?')
    p.add_argument('--self-test',action='store_true')
    args=p.parse_args()
    if not args.self_test:
        if args.app is None:p.error('app is required')
        apply(args.app)

