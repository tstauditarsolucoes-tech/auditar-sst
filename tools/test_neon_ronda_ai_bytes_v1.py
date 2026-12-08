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
# Validate the exact newer original source, not only the superseded method.
modern_tree=ast.parse((root/'tools/patch_ai_photo_speed_v329145_v33064.py').read_text(encoding='utf-8'))
def literal(name):
    return next(ast.literal_eval(n.value) for n in modern_tree.body if isinstance(n,ast.Assign) and any(isinstance(k,ast.Name) and k.id==name for k in n.targets))
modern=literal('new_round')
updated=adapt_ronda_ai_bytes(prefix+modern+suffix)
assert 'await _preparePhotoForAiAsync(' in updated
assert updated.count('maxDimension: 720')==2 and updated.count('maxDimension: 560')==2
assert 'await file.readAsBytes()' in updated and 'await second.readAsBytes()' in updated
assert updated[updated.index('      final area = ['):]==(modern+suffix)[modern.index('      final area = ['):]
from patch_neon_ronda_ai_bytes_v1 import adapt_photo_isolate
helper=adapt_photo_isolate(literal('new_helpers'))
assert 'neonFoundation.kIsWeb' in helper and 'return Isolate.run(' in helper
print('ORIGINAL_RONDA_AI_BYTES_PATCH_OK (legacy and current async method)')

from patch_neon_ronda_ai_bytes_v1 import adapt_checklist_ai
checklist=literal('new_check')
combined=prefix+checklist+modern+suffix
changed=adapt_checklist_ai(combined)
assert changed.startswith(prefix) and changed.endswith(modern+suffix)
assert "if(neonOriginalQa) 'companyId': inspection.companyId," in changed
assert 'NeonOriginalSession.canAccess(inspection.companyId)' in changed
assert 'List<Uint8List>? neonPhotoBytes' in changed
assert 'maxDimension: single ? 720 : (index == 0 ? 640 : 560)' in changed
assert 'quality: single ? 55 : (index == 0 ? 52 : 48)' in changed
assert 'photoPaths.take(4)' in changed and 'await available[index].readAsBytes()' in changed
assert 'if (fast.success || neonOriginalQa) return fast;' in changed
assert "'rondaDeferred': true" in changed
try:
    adapt_checklist_ai(combined.replace('final single = available.length == 1;','unknown'))
except ValueError: pass
else: raise AssertionError('Unknown checklist method must fail closed')
print('ORIGINAL_CHECKLIST_AI_BYTES_AND_COMPANY_SCOPE_OK')

# The complete assembled application is formatted after earlier patches.
# Test the single-element list both with and without the trailing comma.
image_line="      final images = <String>[\n        'data:image/jpeg;base64,\${base64Encode(bytes)}',\n      ];".replace(r'\$', '$')
assert modern.count(image_line)==1
for image_variant in (
    "      final images = <String>['data:image/jpeg;base64,\${base64Encode(bytes)}'];".replace(r'\$', '$'),
    "      final images = <String>[\n        'data:image/jpeg;base64,\${base64Encode(bytes)}'\n      ];".replace(r'\$', '$'),
    "      final image = 'data:image/jpeg;base64,\${base64Encode(bytes)}';\n      final images = <String>[image];".replace(r'\$', '$'),
):
    formatted=modern.replace(image_line,image_variant,1)
    result=adapt_ronda_ai_bytes(prefix+formatted+suffix)
    assert result.count("images.add('data:image/jpeg;base64,\${base64Encode(bytes)}');".replace(r'\$', '$'))==2
    assert result[result.index('      final area = ['):]==(formatted+suffix)[formatted.index('      final area = ['):]
print('ORIGINAL_RONDA_IMAGE_LIST_FORMAT_VARIANTS_OK')
