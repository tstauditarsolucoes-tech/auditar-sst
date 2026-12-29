#!/usr/bin/env python3
"""Minha CIPA for Android (Fly homologation, 20261228): the member's own app.

Usage: stage_minha_cipa_android_fly_v1.py ASSEMBLED_ORIGINAL_APP FLUTTER_CREATE_DIR

ASSEMBLED_ORIGINAL_APP is the original source after the Web patch chain and
tools/patch_original_minha_cipa_fly_v1.py. FLUTTER_CREATE_DIR is a clean
`flutter create --platforms=android --org br.com.auditar --project-name minha_cipa`.
Copies only the original member module (lib/neon_cipa_member), the brand and
the original theme. No technician screen, local database, device session,
sync key or report code goes into this app.
"""
import re
import shutil
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent / 'minha_cipa_android_v1'
PACKAGES = ['http', 'image_picker', 'image', 'crypto', 'flutter_secure_storage', 'path_provider', 'file_picker', 'cryptography', 'url_launcher']


def once(text: str, old: str, new: str, label: str) -> str:
    if text.count(old) != 1:
        raise SystemExit(f'{label}: expected one anchor, found {text.count(old)}: {old[:70]!r}')
    return text.replace(old, new)


def main(source: Path, app: Path) -> None:
    pubspec = app / 'pubspec.yaml'
    if 'name: minha_cipa' not in pubspec.read_text(encoding='utf-8'):
        raise SystemExit('run flutter create --project-name minha_cipa first')
    original = (source / 'pubspec.yaml').read_text(encoding='utf-8').replace('\r\n', '\n')
    deps = []
    for name in PACKAGES:
        found = re.findall(r'^  ' + re.escape(name) + r': *(\S+) *$', original, flags=re.M)
        if len(found) != 1:
            raise SystemExit(f'original pubspec: {name} not pinned once')
        deps.append(f'  {name}: {found[0]}\n')
    text = pubspec.read_text(encoding='utf-8')
    text = once(text, '\ndependencies:\n', '\ndependencies:\n' + ''.join(deps), 'pubspec')
    pubspec.write_text(text, encoding='utf-8')

    # The original member module, unchanged, plus the brand colours.
    module = source / 'lib' / 'neon_cipa_member'
    shutil.copytree(module, app / 'lib' / 'neon_cipa_member', dirs_exist_ok=False)
    shutil.copy2(source / 'lib' / 'brand.dart', app / 'lib' / 'brand.dart')

    # The original theme, copied verbatim from the original app.
    main_dart = (source / 'lib' / 'main.dart').read_text(encoding='utf-8').replace('\r\n', '\n')
    start = main_dart.index('    const scheme = ColorScheme(\n')
    theme_start = main_dart.index('      theme: ThemeData(\n', start)
    theme_end = main_dart.index('      builder:\n', theme_start)
    if main_dart.count('    const scheme = ColorScheme(\n') != 1 or main_dart.count('      theme: ThemeData(\n') != 1:
        raise SystemExit('original theme anchors changed')
    scheme = main_dart[start:main_dart.index('    return MaterialApp(\n', start)]
    theme = main_dart[theme_start:theme_end]
    (app / 'lib' / 'main.dart').write_text(
        "// Minha CIPA (Android, homologação Fly, 28/12/2026): o aplicativo do integrante.\n"
        "// Mesma tela original da Minha CIPA do Auditar SST e o mesmo tema; nenhum código do técnico.\n"
        "import 'dart:io' show Platform;\n"
        "import 'package:flutter/foundation.dart' as sstWebFoundation;\n"
        "import 'package:flutter/material.dart';\n"
        "import 'brand.dart';\n"
        "import 'neon_cipa_member/neon_cipa_member_entry.dart';\n\n"
        "const minhaCipaOrigin = String.fromEnvironment('SST_NEON_ORIGIN');\n\n"
        "void main() {\n"
        "  WidgetsFlutterBinding.ensureInitialized();\n"
        "  runApp(const MinhaCipaApp());\n"
        "}\n\n"
        "class MinhaCipaApp extends StatelessWidget {\n"
        "  const MinhaCipaApp({super.key});\n\n"
        "  @override\n"
        "  Widget build(BuildContext context) {\n"
        + scheme +
        "    return MaterialApp(\n"
        "      debugShowCheckedModeBanner: false,\n"
        "      title: 'Minha CIPA • Auditar',\n"
        + theme +
        "      home: const NeonCipaMemberEntry(endpoint: minhaCipaOrigin),\n"
        "    );\n"
        "  }\n"
        "}\n", encoding='utf-8')

    template = app / 'test' / 'widget_test.dart'
    if template.exists():
        template.unlink()
    shutil.copy2(HERE / 'minha_cipa_app_test.dart', app / 'test' / 'minha_cipa_app_test.dart')

    manifest = app / 'android' / 'app' / 'src' / 'main' / 'AndroidManifest.xml'
    xml = manifest.read_text(encoding='utf-8')
    xml = once(xml, 'android:label="minha_cipa"', 'android:label="Minha CIPA"', 'manifest label')
    # Drafts stay out of cloud backups.
    xml = once(xml, '<application\n', '<application\n        android:allowBackup="false"\n        android:fullBackupContent="false"\n', 'manifest application')
    xml = once(xml, '<manifest xmlns:android="http://schemas.android.com/apk/res/android">\n',
               '<manifest xmlns:android="http://schemas.android.com/apk/res/android">\n'
               '    <uses-permission android:name="android.permission.INTERNET"/>\n', 'manifest permission')
    if '<queries>' in xml:
        xml = once(xml, '<queries>\n', '<queries>\n        <intent>\n            <action android:name="android.intent.action.VIEW"/>\n            <data android:scheme="https"/>\n        </intent>\n', 'manifest queries')
    manifest.write_text(xml, encoding='utf-8')

    gradle = app / 'android' / 'app' / 'build.gradle.kts'
    g = gradle.read_text(encoding='utf-8')
    g = once(g, 'applicationId = "br.com.auditar.minha_cipa"', 'applicationId = "br.com.auditar.minhacipa.flyqa"', 'gradle id')
    gradle.write_text(g, encoding='utf-8')

    # Nothing from the technician app may come along.
    code = '\n'.join(p.read_text(encoding='utf-8') for p in (app / 'lib').rglob('*.dart'))
    for forbidden in ["database.dart", "neon_device_auth", "AuthService", "neon_original_session", "sync_coordinator", "AUDITAR_SYNC_KEY", "device_sync"]:
        if forbidden in code:
            raise SystemExit('technician code in the member app: ' + forbidden)
    if 'NeonCipaMemberEntry(endpoint: minhaCipaOrigin)' not in code or "minha-cipa/primeiro-acesso" not in code:
        raise SystemExit('member entry or first access missing')
    print('MINHA_CIPA_ANDROID_READY')


if __name__ == '__main__':
    if len(sys.argv) != 3:
        raise SystemExit('usage: stage_minha_cipa_android_fly_v1.py ASSEMBLED_ORIGINAL_APP FLUTTER_CREATE_DIR')
    main(Path(sys.argv[1]), Path(sys.argv[2]))
