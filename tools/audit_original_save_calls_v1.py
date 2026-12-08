#!/usr/bin/env python3
"""Read-only inventory of original assembled SST save call sites.
Print paths, identifiers, line numbers and table names only, never credentials.
"""
from pathlib import Path
import re,sys
root=Path(sys.argv[1])
files=['lib/screens/checklist_screen.dart','lib/screens/new_inspection_screen.dart',
       'lib/screens/signature_screen.dart','lib/screens/express_round_screen.dart','lib/database.dart']
for rel in files:
    p=root/rel
    if not p.is_file(): raise SystemExit('ORIGINAL_SAVE_SOURCE_MISSING '+rel)
    lines=p.read_text(encoding='utf-8').splitlines()
    print('ORIGINAL_SAVE_SOURCE',rel,len(lines))
    for number,line in enumerate(lines,1):
        signature=re.search(r'\bFuture\s*<[^>]+>\s+(\w+)\s*\(',line)
        if signature and re.search(r'save|draft|finaliz|upsert|insert|update|answer|inspection|action|conform|signature|record',signature[1],re.I):
            print('METHOD',number,signature[1])
        for match in re.finditer(r'\b(?:AppDatabase\.instance|db|tx|txn|transaction)\s*\.\s*(\w+)\s*\(',line):
            if re.search(r'save|insert|update|upsert|transaction|delete|batch|execute|answer|inspection|record|action|conform|signature',match[1],re.I):
                print('CALL',number,match[1])
        for match in re.finditer(r"""['"](inspections|answers|non_conformities|action_plans|sst_records|device_sync_changes)['"]""",line):
            print('TABLE_REFERENCE',number,match[1])
print('ORIGINAL_SAVE_CALLSITE_INVENTORY_OK')
