#!/usr/bin/env python3
"""Check original source extracted from its existing assembly patch."""
import ast
from pathlib import Path
from patch_neon_ronda_ai_bytes_v1 import adapt_ronda_ai_bytes
root=Path(__file__).resolve().parents[1]
tree=ast.parse((root/'tools/patch_ronda_ai_report_busy_v329141_v33060.py').read_text(encoding='utf-8'))
original=next(ast.literal_eval(n.value) for n in tree.body if isinstance(n,ast.Assign) and any(isinstance(t,ast.Name) and t.id=='new_method' for t in n.targets))
suffix='  static Future<AiAssistantReply> reviewExpressRound('
prefix='// unchanged prefix\n'
out=adapt_ronda_ai_bytes(prefix+original+suffix)
assert out.startswith(prefix) and out.endswith(suffix)
assert out.count("'mode': 'checklist_photo'")==original.count("'mode': 'checklist_photo'")
assert out.count("'mode': 'safety_observation_photo'")==original.count("'mode': 'safety_observation_photo'")
assert "neonOriginalQa && neonPhotoBytes!=null" in out
assert "Uint8List.fromList(neonPhotoBytes!)" in out
assert "File(photoPath)" in out
assert "_prepareRoundPhotoForAi(first)" in out and "_prepareRoundPhotoForAi(second)" in out
assert "images.add('data:image/jpeg;base64,${base64Encode(bytes)}')" in out
assert "normalized['aiImageBytes'] = bytes.length;" in out
assert out[out.index('      final area = ['):]==(original+suffix)[original.index('      final area = ['):]
try:
    adapt_ronda_ai_bytes(prefix+original.replace('final file = File(photoPath);','unknown')+suffix)
except ValueError: pass
else: raise AssertionError('Unknown original source must fail closed')
print('ORIGINAL_RONDA_AI_BYTES_PATCH_OK')
