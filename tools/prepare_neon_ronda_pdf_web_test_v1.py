from pathlib import Path
import shutil,sys
from patch_neon_ronda_report_evidence_v1 import adapt_report
root=Path(__file__).resolve().parents[1]
out=Path(sys.argv[1])
lib=out/'lib'; svc=lib/'services'; pilot=lib/'neon_pilot'
svc.mkdir(parents=True,exist_ok=True);pilot.mkdir(exist_ok=True)
fixtures=root/'qa_fixtures/ronda_pdf_web'
for name in ('models.dart','database.dart'):shutil.copyfile(fixtures/name,lib/name)
shutil.copyfile(fixtures/'report_logo_service.dart',svc/'report_logo_service.dart')
source=(root/'feature_sources/ronda_standard3_pdf_service_v329155.dart').read_text(encoding='utf-8')
(svc/'ronda_standard3_pdf_service.dart').write_text(adapt_report(source),encoding='utf-8')
for name in ('ronda_report_evidence','ronda_report_native','ronda_report_web','original_ronda_codec','original_session','original_auth_native','original_auth_web','device_auth','browser_transport','sync_transport'):
    f='neon_'+name+'_v1.dart';shutil.copyfile(root/'feature_sources'/f,pilot/f)
shutil.copyfile(fixtures/'ronda_pdf_renderer_test.dart',out/'test/ronda_pdf_renderer_test.dart')
print('ORIGINAL_RENDERER_WITH_SYNTHETIC_DATABASE_READY')
