#!/usr/bin/env python3
"""QA-only photo input in original Padrão Auditar 3; layout unchanged."""
import re

def adapt_report(renderer):
    def once(s,old,new):
        if s.count(old)!=1: raise ValueError('Original report marker absent: '+old)
        return s.replace(old,new,1)
    renderer=once(renderer,"import 'report_logo_service.dart';",
        "import 'report_logo_service.dart';\nimport '../neon_pilot/neon_ronda_report_evidence_v1.dart';\nimport '../neon_pilot/neon_original_session_v1.dart';\nimport '../neon_pilot/neon_ronda_report_native_v1.dart' if (dart.library.js_interop) '../neon_pilot/neon_ronda_report_web_v1.dart';")
    renderer=once(renderer,"    String conclusion = '',",
        "    String conclusion = '',\n    RondaReportEvidence? neonEvidence,\n    Future<pw.MemoryImage?> Function(String)? neonAssetLoader,")
    renderer=once(renderer,"    final sorted = [...records]..sort((a, b) => a.date.compareTo(b.date));",
        "    final sorted = [...records]..sort((a, b) => a.date.compareTo(b.date));\n    final evidenceReader = neonEvidence ?? (neonOriginalQa ? originalReportEvidence(company.id, NeonOriginalSession.auth, () => NeonOriginalSession.auth) : null);")
    # dart format can move the first await to the next line. Match only
    # the original two branding assets, in the same fallback order.
    logo_pattern=r"(?m)^    final auditarLogo\s*=\s*await\s+_asset\(\s*'assets/branding/auditar_logo\.jpg'\s*,?\s*\)\s*\?\?\s*await\s+_asset\(\s*'assets/branding/auditar_icon\.png'\s*,?\s*\)\s*;"
    logo_replacement="    final loadAsset = neonAssetLoader ?? _asset;\n    final auditarLogo = await loadAsset('assets/branding/auditar_logo.jpg') ??\n        await loadAsset('assets/branding/auditar_icon.png');"
    renderer,n=re.subn(logo_pattern,lambda _:logo_replacement,renderer)
    if n!=1: raise ValueError('Original report branding fallback changed')
    start="      final photos = <pw.MemoryImage>[];\n"
    end="\n      for (final value in ["
    if renderer.count(start)!=1 or renderer.count(end)!=1:
        raise ValueError('Original photo block absent')
    i=renderer.index(start)+len(start); j=renderer.index(end,i)
    old=renderer[i:j]
    if "const ['photoPath', 'photoPath2']" not in old or '_fileImage(' not in old:
        raise ValueError('Original photo block changed')
    new="""      if (evidenceReader != null) {
        final verified = await evidenceReader.read(company.id, record.id, p);
        for (final bytes in verified) {
          photos.add(pw.MemoryImage(bytes));
        }
      } else {
"""+''.join('  '+line+'\n' for line in old.rstrip().splitlines())+"      }\n"
    return renderer[:i]+new+renderer[j:]
