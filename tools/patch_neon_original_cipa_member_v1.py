"""Integrate the already tested member portal inside the ORIGINAL login screen.
Separate session, no operational credentials. Closed by default.
"""
from pathlib import Path
import re

FILES={
 'neon_cipa_member_entry':'neon_cipa_member_entry.dart',
 'neon_cipa_member_api':'services/neon_cipa_member_api.dart',
 'cipa_member_identity':'services/cipa_member_identity.dart',
 'cipa_member_portal_policy':'services/cipa_member_portal_policy.dart',
 'cipa_member_access_header':'widgets/cipa_member_access_header.dart',
 'cipa_member_guided_inspection':'widgets/cipa_member_guided_inspection.dart',
 'cipa_member_portal_screen':'screens/cipa_member_portal_screen.dart',
 'neon_cipa_profile_photo':'screens/neon_cipa_profile_photo.dart',
 'neon_cipa_photo':'services/neon_cipa_photo.dart',
 'neon_cipa_correction_draft':'services/neon_cipa_correction_draft.dart',
 'neon_cipa_correction_file_io':'services/neon_cipa_correction_file_io.dart',
 'neon_cipa_correction_file_stub':'services/neon_cipa_correction_file_stub.dart',
 'neon_cipa_correction_editor':'screens/neon_cipa_correction_editor.dart',
 'neon_cipa_minutes_publication':'screens/neon_cipa_minutes_publication.dart',
 'neon_cipa_work_draft':'screens/neon_cipa_work_draft.dart',
 'neon_cipa_minutes_draft':'services/neon_cipa_minutes_draft.dart',
 'neon_cipa_meeting_editor':'screens/neon_cipa_meeting_editor.dart',
}
DEPS={'http':'^1.3.0','file_picker':'10.3.10','image_picker':'1.1.2','image':'4.5.4','crypto':'3.0.6','flutter_secure_storage':'9.2.4','cryptography':'2.7.0','path_provider':'2.1.5'}
MARKER='ORIGINAL_CIPA_MEMBER_ENTRY_QA'
def bind_login(s):
    if MARKER in s: raise ValueError('Member entry already installed')
    state=re.search(r'class\s+_LoginScreenState\s+extends\s+State<LoginScreen>\s*\{',s)
    if state is None: raise ValueError('Original login state changed')
    before,body=s[:state.end()],s[state.end():]
    # Existing login must provide a verified busy guard to prevent concurrent
    # technical authentication. Fail assembly on an unknown layout.
    busy=re.findall(r'\bbool\s+(busy|_busy)\s*=',body)
    if len(busy)!=1: raise ValueError('Original login busy guard requires review')
    pattern=r'Widget\s+build\(BuildContext\s+context\)\s*\{'
    hits=list(re.finditer(pattern,body))
    if len(hits)!=1: raise ValueError('Original login build changed')
    gate="""Widget build(BuildContext context) {
    final original = _buildOriginalLogin(context);
    if (!neonOriginalQa || !const bool.fromEnvironment('SST_CIPA_MEMBER_ORIGINAL_QA') ||
        NeonOriginalSession.signedIn) return original;
    // ORIGINAL_CIPA_MEMBER_ENTRY_QA: not a separate installed application.
    return Column(children: [
      Expanded(child: original),
      Material(child: SafeArea(top: false, child: Padding(
        padding: const EdgeInsets.all(8),
        child: OutlinedButton.icon(
          onPressed: BUSY || NeonOriginalSession.signedIn ? null : () {
            if (BUSY || NeonOriginalSession.signedIn) return;
            FocusScope.of(context).unfocus();
            Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => const NeonCipaMemberEntry(endpoint: neonOriginalOrigin),
            ));
          },
          icon: const Icon(Icons.groups_outlined),
          label: const Text('Minha CIPA — acesso do integrante'),
        ),
      ))),
    ]);
  }

  Widget _buildOriginalLogin(BuildContext context) {""".replace('BUSY',busy[0])
    body=body[:hits[0].start()]+gate+body[hits[0].end():]
    imports="import '../neon_cipa_member/neon_cipa_member_entry.dart';\n"
    if "import '../neon_pilot/neon_original_session_v1.dart';" not in s:
        imports+="import '../neon_pilot/neon_original_session_v1.dart';\n"
    return imports+before+body

def apply(root,sources):
    login=root/'lib/screens/login_screen.dart'
    pub=root/'pubspec.yaml'
    target=root/'lib/neon_cipa_member'
    if target.exists(): raise ValueError('Member module target exists')
    updated=bind_login(login.read_text(encoding='utf-8'))
    yaml=pub.read_text(encoding='utf-8')
    if yaml.count('\ndependencies:\n')!=1: raise ValueError('Dependency marker missing')
    additions=''.join('  '+k+': '+v+'\n' for k,v in DEPS.items() if not re.search(r'(?m)^  '+re.escape(k)+r':',yaml))
    yaml=yaml.replace('\ndependencies:\n','\ndependencies:\n'+additions,1)
    contents={dest:(sources/(src+'_v1.dart')).read_text(encoding='utf-8') for src,dest in FILES.items()}
    # No operational or legacy service imports in the member module.
    for dest,value in contents.items():
        for forbidden in ('AuthService.login(', 'AUDITAR_SYNC_KEY','device_sync_service.dart','../database.dart'):
            if forbidden in value: raise ValueError('Member boundary violated: '+dest)
    for dest,value in contents.items():
        p=target/dest;p.parent.mkdir(parents=True,exist_ok=True);p.write_text(value,encoding='utf-8',newline='\n')
    login.write_text(updated,encoding='utf-8',newline='\n')
    pub.write_text(yaml,encoding='utf-8',newline='\n')
    print(MARKER)
