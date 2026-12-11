from pathlib import Path
import tempfile
from patch_neon_original_cipa_member_v1 import apply,bind_login,FILES,MARKER
sample="""import 'package:flutter/material.dart';
class _LoginScreenState extends State<LoginScreen> {
 bool busy=false;
 Widget build(BuildContext context) {return const Scaffold();}
}
"""
bound=bind_login(sample)
assert bound.count(MARKER)==1
assert "busy || NeonOriginalSession.signedIn" in bound
assert "SST_CIPA_MEMBER_ORIGINAL_QA" in bound
assert "NeonCipaMemberEntry(endpoint: neonOriginalOrigin)" in bound
assert "Widget _buildOriginalLogin(BuildContext context) {return const Scaffold();}" in bound
for invalid in (bound,sample.replace('bool busy','bool unknown'),sample.replace('class _LoginScreenState','class Other')):
    try: bind_login(invalid)
    except ValueError: pass
    else: raise AssertionError('unexpected patch')
with tempfile.TemporaryDirectory() as d:
    root=Path(d);login=root/'lib/screens/login_screen.dart';login.parent.mkdir(parents=True)
    login.write_text(sample,encoding='utf-8')
    pub=root/'pubspec.yaml';pub.write_text('name: auditar_sst\ndependencies:\n  http: ^1.3.0\n',encoding='utf-8')
    apply(root,Path(__file__).resolve().parents[1]/'feature_sources')
    assert all((root/'lib/neon_cipa_member'/dest).is_file() for dest in FILES.values())
    assert pub.read_text().count('  http:')==1
print('ORIGINAL_CIPA_MEMBER_PATCH_TEST_OK')

# Regression: the assembled QA artifacts must actually expose the member
# entry. A compiled but disabled feature does not qualify for member QA.
workflow=(Path(__file__).resolve().parents[1]/'.github/workflows/test-neon-assembled-v1.yml').read_text(encoding='utf-8')
for platform in ('apk','windows','web'):
    builds=[line.strip().split() for line in workflow.splitlines()
            if line.strip().startswith('flutter build '+platform+' ')]
    if platform == 'web':
        assert len(builds)==2, 'Expected isolated Web smoke and separate Vercel candidate'
        candidates=[flags for flags in builds if '--dart-define=SST_WEB_SQLITE_SMOKE=false' in flags]
        assert len(candidates)==1, 'Missing isolated Vercel candidate'
        assert not any(flag.startswith('--dart-define=SST_CIPA_MEMBER_ORIGINAL_QA=') for flag in candidates[0]), 'Vercel candidate must not expose member entry before validation'
        assert '--dart-define=SST_CIPA_ACCOUNT_UI_QA=true' not in candidates[0]
        builds=[flags for flags in builds if '--dart-define=SST_WEB_SQLITE_SMOKE=true' in flags]
    assert len(builds)==1, f'Unexpected {platform} QA build count'
    flags=builds[0]
    for define in ('SST_NEON_ORIGINAL_QA=true','SST_CIPA_MEMBER_ORIGINAL_QA=true'):
        name=define.split('=')[0]
        assert [flag for flag in flags if flag.startswith('--dart-define='+name+'=')]==['--dart-define='+define], f'{platform}: {name} missing or ambiguous'
    assert '--dart-define=SST_CIPA_ACCOUNT_UI_QA=true' not in flags, f'{platform}: account activation must remain closed'
print('ORIGINAL_CIPA_MEMBER_FULL_QA_FLAGS_OK')
