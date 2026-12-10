"""Add scoped QA read access inside the existing CIPA management screen."""
from pathlib import Path
import re
import shutil

def apply(root, sources):
    screen=root/'lib/screens/cipa_management_screen.dart'
    source=screen.read_text(encoding='utf-8')
    marker="import 'neon_cipa_staff_consultation.dart';"
    if marker in source:
        raise ValueError('CIPA staff integration already applied')
    # Match the existing AppBar, not an unrelated dialog or tab.
    pattern=r"(title:\s*const Text\('CIPA'\),\s*actions:\s*\[)"
    hits=list(re.finditer(pattern,source))
    if len(hits)!=1:
        raise ValueError('ORIGINAL_CIPA_APPBAR_REVIEW_REQUIRED')
    anchor=hits[0].end()
    addition="""
            if (neonOriginalQa)
              IconButton(
                tooltip: 'Consultar Minha CIPA no Neon',
                icon: const Icon(Icons.cloud_outlined),
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => NeonCipaStaffConsultation(companyId: widget.companyId),
                )),
              ),
"""
    source=source[:anchor]+addition+source[anchor:]
    source=marker+"\nimport '../neon_pilot/neon_original_session_v1.dart';\n"+source
    shutil.copyfile(sources/'neon_cipa_staff_consultation_v1.dart',screen.parent/'neon_cipa_staff_consultation.dart')
    screen.write_text(source,encoding='utf-8',newline='\n')
    print('ORIGINAL_CIPA_STAFF_READ_BOUND_QA_ONLY')
