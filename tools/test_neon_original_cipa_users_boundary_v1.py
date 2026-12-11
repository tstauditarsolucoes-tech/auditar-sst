"""Regression for the shared original users-screen QA assembly boundary."""
from pathlib import Path
from patch_neon_original_entry_qa_v1 import bind_original_users_screen

root=Path(__file__).resolve().parents[1]
source=(root/'source_overrides/Auditar_SST_v1_5_dashboard/lib/screens/users_screen.dart').read_text(encoding='utf-8')
result=bind_original_users_screen(source)
assert result.count('if(neonOriginalQa)return;')==1
assert result.count('if(neonOriginalQa)return const NeonOriginalUserDirectory();')==1
dialog='class _UserEditorDialog extends'
assert result.split(dialog,1)[1]==source.split(dialog,1)[1], 'Editor dialog must remain unchanged'
print('ORIGINAL_USERS_STATE_BOUNDARY_OK')
