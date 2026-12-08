from pathlib import Path
from patch_neon_ronda_report_evidence_v1 import adapt_report
root=Path(__file__).resolve().parents[1]
renderer=(root/'feature_sources/ronda_standard3_pdf_service_v329155.dart').read_text(encoding='utf-8')
r=adapt_report(renderer)
assert 'RondaReportEvidence? neonEvidence' in r
assert 'await evidenceReader.read(company.id, record.id, p)' in r
assert 'neonEvidence ?? (neonOriginalQa ? originalReportEvidence' in r
assert r[r.index('    final compactReferences ='):]==renderer[renderer.index('    final compactReferences ='):]
assert "_fileImage(" in r
assert 'final loadAsset = neonAssetLoader ?? _asset;' in r
assert "await loadAsset('assets/branding/auditar_logo.jpg')" in r
print('ORIGINAL_REPORT_RENDERER_LAYOUT_UNCHANGED_OK')
