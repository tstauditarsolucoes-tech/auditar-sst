#!/usr/bin/env python3
"""QA-only photo input in original Padrão Auditar 3; layout unchanged."""
def adapt_report(renderer):
    def once(s,old,new):
        if s.count(old)!=1: raise ValueError('Original report marker absent: '+old)
        return s.replace(old,new,1)
    renderer=once(renderer,"import 'report_logo_service.dart';",
        "import 'report_logo_service.dart';\nimport '../neon_pilot/neon_ronda_report_evidence_v1.dart';")
    renderer=once(renderer,"    String conclusion = '',",
        "    String conclusion = '',\n    RondaReportEvidence? neonEvidence,")
    start="      final photos = <pw.MemoryImage>[];\n"
    end="\n      for (final value in ["
    if renderer.count(start)!=1 or renderer.count(end)!=1:
        raise ValueError('Original photo block absent')
    i=renderer.index(start)+len(start); j=renderer.index(end,i)
    old=renderer[i:j]
    if "const ['photoPath', 'photoPath2']" not in old or '_fileImage(' not in old:
        raise ValueError('Original photo block changed')
    new="""      if (neonEvidence != null) {
        final verified = await neonEvidence.read(company.id, record.id, p);
        for (final bytes in verified) {
          photos.add(pw.MemoryImage(bytes));
        }
      } else {
"""+''.join('  '+line+'\n' for line in old.rstrip().splitlines())+"      }\n"
    return renderer[:i]+new+renderer[j:]
