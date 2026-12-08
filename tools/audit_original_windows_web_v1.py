#!/usr/bin/env python3
"""Inventory browser portability against the fully assembled original Windows app.
Print only paths, line numbers, identifiers and dependency names, never credentials."""
import argparse, collections, re
from pathlib import Path

NATIVE_IMPORTS={
 'dart:io':'filesystem, platform, native HTTP',
 'dart:ffi':'native SQLite/FFI',
 'dart:isolate':'background isolate',
 'package:sqflite/':'database factory',
 'package:sqflite_common_ffi/':'native database factory',
 'package:path_provider/':'local directories',
 'package:image_picker/':'camera and photo selection',
 'package:file_picker/':'file selection',
 'package:share_plus/':'share/download',
 'package:printing/':'print/PDF',
 'package:connectivity_plus/':'connectivity state',
}
MODES={'checklist_photo','safety_observation_photo','report_conclusion','report_review_chat','report_template_import','company_priorities','training_management','training_document_import','employee_pdf_import','medical_pdf_import','pgr_extract','pgr_question','checklist_builder','dds_suggestions','dds_generate','prevention_suggestions'}
def scan(root):
    lib=root/'lib'
    assert (lib/'main.dart').is_file() and (lib/'screens/home_screen.dart').is_file()
    hits=collections.defaultdict(list); modes=set(); screens=[]; calls=collections.Counter()
    for p in sorted(lib.rglob('*.dart')):
        rel=p.relative_to(root).as_posix()
        if rel.startswith('lib/neon_pilot/'): continue
        if rel.startswith('lib/screens/'): screens.append(rel)
        source=p.read_text(encoding='utf-8')
        for i,line in enumerate(source.splitlines(),1):
            for dep,label in NATIVE_IMPORTS.items():
                if re.search(r"\b(?:import|export)\s+['\"]"+re.escape(dep),line):
                    hits[dep].append((rel,i))
            for name in ('Platform','File','Directory','HttpClient','Socket','Process'):
                if re.search(r'\b'+name+r'\s*[.(]',line): calls[name]+=1
        modes.update(re.findall(r"""['"]mode['"]\s*:\s*['"]([a-z_]+)['"]""",source))
    print('ORIGINAL_SCREENS',len(screens))
    for rel in screens: print('SCREEN',rel)
    for dep,rows in hits.items():
        print('ADAPTER_REQUIRED',dep,NATIVE_IMPORTS[dep],len(rows))
        for rel,line in rows: print(' ',rel,line)
    print('NATIVE_CALL_SITES',dict(calls))
    print('STATIC_AI_MODES_FOUND',sorted(modes&MODES))
    print('STATIC_AI_MODES_NOT_FOUND',sorted(MODES-modes))
    print('NOTE: dynamic modes may not be visible to static scan; inventory does not prove parity.')
if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('app',type=Path);a=p.parse_args();scan(a.app)
