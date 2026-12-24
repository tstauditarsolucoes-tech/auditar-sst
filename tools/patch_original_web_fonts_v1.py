#!/usr/bin/env python3
"""Bundle licensed Roboto locally for the assembled QA-only Flutter Web.
This keeps the original Material typography without a fonts.gstatic.com fetch.
Never run on a native release or production branch.
"""
from pathlib import Path
import hashlib
import shutil
import sys

root = Path(sys.argv[1])
source = Path(__file__).resolve().parent / 'web_fonts_v1'
expected = {
    'Roboto-Regular.ttf': '15256405ecb0d880678833a582760efad538ab2932318b52c8105b267d159459',
    'Roboto-Bold.ttf': '4aaf8c5b661a386998c2e70cf2b87e2440f5404e0b8fd81164f0413fb3435ec6',
    'OFL.txt': '061402327a96aadb0bfb694a960ed289ecd38d383e396243831ab81feb109c41',
}
for name, digest in expected.items():
    assert hashlib.sha256((source / name).read_bytes()).hexdigest() == digest, f'Unexpected font/license: {name}'
pubspec = root / 'pubspec.yaml'
main = root / 'lib/main.dart'
yaml = pubspec.read_text(encoding='utf-8')
dart = main.read_text(encoding='utf-8')
anchor = 'flutter:\n  uses-material-design: true\n'
assert yaml.count(anchor) == 1 and '\n  fonts:' not in yaml
theme = '      theme: ThemeData(\n        useMaterial3: true,'
assert dart.count(theme) == 1 and 'fontFamily:' not in dart
assert 'sstWebFoundation.kIsWeb' in dart
dst = root / 'assets/web_fonts'
assert not dst.exists()
dst.mkdir(parents=True)
for name in expected:
    if name.endswith('.ttf'):
        shutil.copyfile(source/name, dst/name)
# Flutter collects the root LICENSE into the generated assets/NOTICES.
# Preserve any project license; attach the unmodified third-party notice.
license_path = root/'LICENSE'
prior = license_path.read_text(encoding='utf-8') if license_path.exists() else ''
license_path.write_text((prior.rstrip()+'\n\n' if prior else '')+(source/'OFL.txt').read_text(encoding='utf-8'),encoding='utf-8')
pubspec.write_text(yaml.replace(anchor,anchor+'''  fonts:
    - family: Roboto
      fonts:
        - asset: assets/web_fonts/Roboto-Regular.ttf
          weight: 400
        - asset: assets/web_fonts/Roboto-Bold.ttf
          weight: 700
'''),encoding='utf-8')
main.write_text(dart.replace(theme,theme+"\n        fontFamily: sstWebFoundation.kIsWeb ? 'Roboto' : null,"),encoding='utf-8')
print('WEB_LOCAL_ROBOTO_OK regular, bold, unmodified SIL OFL')
