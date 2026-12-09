#!/usr/bin/env python3
"""Bind conflict review to the existing Home AppBar; no new navigation tree."""
from pathlib import Path
import re, shutil

def bind(source):
    marker="const NeonOriginalConflictButton(),"
    if marker in source:
        raise ValueError('SYNC_REVIEW_DUPLICATE')
    pattern=r'appBar:\s*AppBar\s*\([\s\S]{0,2000}?actions:\s*(?:<Widget>)?\['
    hits=list(re.finditer(pattern,source))
    if len(hits)!=1:
        raise ValueError('ORIGINAL_HOME_SYNC_REVIEW_ANCHOR_REQUIRED')
    i=hits[0].end()
    return "import 'neon_original_conflict_button.dart';\n"+source[:i]+"\n          "+marker+source[i:]

def apply(root,sources):
    screens=root/'lib/screens'
    home=screens/'home_screen.dart'
    content=bind(home.read_text(encoding='utf-8'))
    for src,dst in [
        ('neon_sync_conflict_review_v1.dart','neon_sync_conflict_review.dart'),
        ('neon_original_conflict_button_v1.dart','neon_original_conflict_button.dart')]:
        shutil.copyfile(sources/src,screens/dst)
    home.write_text(content,encoding='utf-8',newline='\n')
    print('ORIGINAL_HOME_SYNC_REVIEW_BOUND_QA_ONLY')

if __name__=='__main__':
    root=Path(__file__).resolve().parents[1]
    original=(root/'source_overrides/Auditar_SST_v1_5_dashboard/lib/screens/home_screen.dart').read_text(encoding='utf-8')
    result=bind(original)
    assert result.count('const NeonOriginalConflictButton(),')==1
    assert result.replace("import 'neon_original_conflict_button.dart';\n",'',1).replace("\n          const NeonOriginalConflictButton(),",'',1)==original
    for broken in ['class Home {}',result]:
        try: bind(broken)
        except ValueError: pass
        else: raise AssertionError('unsafe anchor accepted')
    print('SYNC_REVIEW_HOME_BIND_TEST_OK')
