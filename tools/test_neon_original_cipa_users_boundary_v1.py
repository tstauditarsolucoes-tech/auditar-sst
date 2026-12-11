"""Regression for the shared original users-screen QA assembly boundary."""
from pathlib import Path
import re
from patch_neon_original_entry_qa_v1 import inject

root=Path(__file__).resolve().parents[1]
source=(root/'source_overrides/Auditar_SST_v1_5_dashboard/lib/screens/users_screen.dart').read_text(encoding='utf-8')
patch=(root/'tools/patch_neon_original_entry_qa_v1.py').read_text(encoding='utf-8')
start=patch.index('    pos=us.index(')
end=patch.index('    us="import',start)
ns={'us':source,'re':re,'inject':inject}
exec(compile(patch[start:end].replace('\n    ','\n').lstrip(),'users-state-boundary','exec'),ns)
result=ns['prefix']+ns['body']
assert result.count('if(neonOriginalQa)return;')==1
assert result.count('if(neonOriginalQa)return const NeonOriginalUserDirectory();')==1
dialog='class _UserEditorDialog extends'
assert result.split(dialog,1)[1]==source.split(dialog,1)[1], 'Editor dialog must remain unchanged'
print('ORIGINAL_USERS_STATE_BOUNDARY_OK')
