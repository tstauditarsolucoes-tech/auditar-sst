#!/usr/bin/env python3
"""Minha CIPA on the Fly homologation (20261228).

Applies to the assembled original app (Web chain, after the technical documents
patch). Adds to the technician's CIPA consultation a new mandate and the member
invitations; opens the member entry directly at /minha-cipa in the browser; and
links the member entry to the first-access page. Every anchor must match once.

With --staff-only (native Android and Windows technician apps), only the
technician part is applied: the device session methods, the consultation screen
and its test. The native apps keep their own entry and login screens.
"""
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent / 'minha_cipa_fly_v1'


def replace_once(path: Path, old: str, new: str) -> None:
    # Keep each file's own line endings (some original files use CRLF).
    raw = path.read_bytes().decode('utf-8')
    crlf = '\r\n' in raw
    text = raw.replace('\r\n', '\n') if crlf else raw
    count = text.count(old)
    if count != 1:
        raise SystemExit(f'{path}: expected one anchor, found {count}: {old[:80]!r}')
    text = text.replace(old, new)
    path.write_bytes((text.replace('\n', '\r\n') if crlf else text).encode('utf-8'))


def main(root: Path, staff_only: bool = False) -> None:
    lib = root / 'lib'
    auth = lib / 'neon_pilot' / 'neon_device_auth_v1.dart'
    replace_once(auth, '  // Staff review cannot impersonate a member or alter the validated minutes.\n',
                 (HERE / 'device_auth_methods.dart.txt').read_text(encoding='utf-8') +
                 '  // Staff review cannot impersonate a member or alter the validated minutes.\n')

    screen = lib / 'screens' / 'neon_cipa_staff_consultation.dart'
    replace_once(screen, "import '../neon_pilot/neon_device_auth_v1.dart';\n",
                 "import '../neon_pilot/neon_device_auth_v1.dart';\n"
                 "import '../neon_pilot/neon_sync_transport_v1.dart' show CentralSyncException;\n"
                 "import '../database.dart' show AppDatabase;\n"
                 "import '../models.dart' show Worker;\n")
    replace_once(screen,
                 " void clearEditor(){editing=null;worker.clear();job.clear();confirmed=false;clearCalendar();clearReview();clearAction();clearAccess();clearDelegation();}\n",
                 (HERE / 'consultation_state.dart.txt').read_text(encoding='utf-8') +
                 " void clearEditor(){editing=null;worker.clear();job.clear();confirmed=false;clearCalendar();clearReview();clearAction();clearAccess();clearDelegation();clearInvite();clearMandate();}\n")
    replace_once(screen, 'worker.dispose();job.dispose();',
                 'worker.dispose();job.dispose();for(final c in [inviteEmail,inviteJob,mandateTitle,mandateStart,mandateEnd]){c.dispose();}')
    replace_once(screen, "clearEditor();records={};if(selected==null){mandates=[];mandate=null;}",
                 "clearEditor();records={};invites=[];if(selected==null){mandates=[];mandate=null;}")
    replace_once(screen, "    if(allowed&&generation==current)setState(()=>records=result);\n",
                 "    if(allowed&&generation==current)setState(()=>records=result);\n"
                 "    if(canInvite&&allowed&&generation==current){\n"
                 "     try{final list=await session.cipaMemberInvites(widget.companyId,mandateId:selected);if(allowed&&generation==current)setState(()=>invites=list);}\n"
                 "     catch(_){if(allowed&&generation==current)setState(()=>invites=[]);}\n"
                 "    }\n")
    replace_once(screen,
                 "label:const Text('Ativar integrante (QA)')),\n",
                 "label:const Text('Ativar integrante (QA)')),\n"
                 "   if(key=='member-profiles'&&canInvite)...inviteRows(),\n")
    replace_once(screen,
                 "label:const Text('Consultar mandatos')),\n",
                 "label:const Text('Consultar mandatos')),\n"
                 "    if(canInvite)TextButton.icon(onPressed:busy||mandateUncertain?null:openMandate,icon:const Icon(Icons.add_task),label:const Text('Novo mandato')),\n")
    replace_once(screen,
                 "    if(delegationMeeting!=null)delegationEditor(),\n",
                 "    if(delegationMeeting!=null)delegationEditor(),\n"
                 "    if(mandateOpen)mandateEditor(),\n"
                 "    if(inviteOpen)inviteEditor(),\n")

    test_dir = root / 'test'
    test_dir.mkdir(exist_ok=True)
    (test_dir / 'sst_minha_cipa_fly_v1_test.dart').write_text(
        (HERE / 'sst_minha_cipa_fly_v1_test.dart').read_text(encoding='utf-8'), encoding='utf-8')
    if staff_only:
        return

    app = lib / 'main.dart'
    replace_once(app, "import 'neon_pilot/neon_integrated_entry_v1.dart';\n",
                 "import 'neon_pilot/neon_integrated_entry_v1.dart';\n"
                 "import 'neon_cipa_member/neon_cipa_member_entry.dart';\n")
    replace_once(app, 'Future<void> main() async {\n',
                 '// Minha CIPA (Fly QA, 20261228): the same web app opened at /minha-cipa goes\n'
                 '// straight to the member entry. In the browser Uri.base is the page address.\n'
                 "bool get sstMinhaCipaWebEntry=>kIsWeb&&neonOriginalQa&&const bool.fromEnvironment('SST_CIPA_MEMBER_ORIGINAL_QA')&&\n"
                 "  const ['/minha-cipa','/minha-cipa/'].contains(Uri.base.path);\n\n"
                 'Future<void> main() async {\n')
    replace_once(app, "      title: 'Auditar SST',\n",
                 "      title: sstMinhaCipaWebEntry ? 'Minha CIPA • Auditar' : 'Auditar SST',\n")
    replace_once(app, '      home: const SplashScreen(),\n',
                 '      home: sstMinhaCipaWebEntry ? const NeonCipaMemberEntry(endpoint: neonOriginalOrigin) : const SplashScreen(),\n')

    entry = lib / 'neon_cipa_member' / 'neon_cipa_member_entry.dart'
    replace_once(entry, "import 'package:flutter/material.dart';\n",
                 "import 'package:flutter/material.dart';\n"
                 "import 'package:url_launcher/url_launcher.dart';\n")
    replace_once(entry, "const Text('Acesso individual — homologação Neon',textAlign:TextAlign.center),",
                 "const Text('Acesso individual do integrante da CIPA',textAlign:TextAlign.center),")
    replace_once(entry, "      FilledButton(onPressed:busy||!api.configured?null:login,child:const Text('Entrar')),\n",
                 "      FilledButton(onPressed:busy||!api.configured?null:login,child:const Text('Entrar')),\n"
                 "      // Minha CIPA (Fly QA, 20261228): invited members create their own password.\n"
                 "      if(const bool.fromEnvironment('SST_CIPA_MEMBER_INVITE_QA'))TextButton(onPressed:busy||!api.configured?null:()=>launchUrl(\n"
                 "        Uri.parse(widget.endpoint.trim()).replace(path:'/minha-cipa/primeiro-acesso'),webOnlyWindowName:'_self'),\n"
                 "       child:const Text('Primeiro acesso: criar minha senha')),\n")


if __name__ == '__main__':
    args = sys.argv[1:]
    staff = args[1:] == ['--staff-only']
    if len(args) not in (1, 2) or (len(args) == 2 and not staff):
        raise SystemExit('usage: patch_original_minha_cipa_fly_v1.py APP_ROOT [--staff-only]')
    main(Path(args[0]), staff)
