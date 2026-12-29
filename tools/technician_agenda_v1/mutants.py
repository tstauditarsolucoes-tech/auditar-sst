#!/usr/bin/env python3
"""Mutation check for the agenda migration: every mutant must make checks.sql fail.
Usage: python3 mutants.py  (needs the local Postgres of run.sh)."""
import pathlib, subprocess, sys, tempfile
HERE = pathlib.Path(__file__).resolve().parent
MIG = HERE.parent.parent / 'central_neon/migrations/20261229-technician-agenda.sql'
SRC = MIG.read_text(encoding='utf-8')
# Equivalent mutants left out on purpose: staff_access already requires an active
# legacy access, identity and company, so the extra active filters in 'technicians'
# and the list join are defence in depth and cannot change an answer.
MUTANTS = [
 ('list shows other technicians', "WHERE (adm OR x.technician_id=a)", "WHERE (true OR x.technician_id=a)"),
 ('list ignores company access', " AND coalesce(auditar_sst.staff_access(a,x.company_id),false)\n", "\n"),
 ('technician may cancel', " OR (nst='cancelled' AND NOT adm)", ""),
 ('reason not required', "char_length(reason)<5", "char_length(reason)<0"),
 ('status on any task', "(NOT adm AND t.technician_id<>a)", "(false)"),
 ('technician may create', "IF NOT adm THEN RETURN denied; END IF;\n  IF c IS NULL", "IF c IS NULL"),
 ('technician without company', "IF tech IS NULL OR NOT coalesce(auditar_sst.staff_access(tech,c),false) THEN", "IF tech IS NULL THEN"),
 ('idempotency ignores title', " OR t.title IS DISTINCT FROM ttl", ""),
 ('technicians open to all', "IF NOT adm THEN RETURN denied; END IF;\n  SELECT coalesce(jsonb_agg", "SELECT coalesce(jsonb_agg"),
 ('technicians ignore adm scope', "co.legacy_id IS NOT NULL AND coalesce(auditar_sst.staff_access(a,co.id),false) AND", "co.legacy_id IS NOT NULL AND"),
 ('list limit 301', "LIMIT 300", "LIMIT 301"),
 ('truncated wrong', "total>300", "total>301"),
 ('truncated early', "total>300", "total>=300"),
 ('clients pass the role gate', "AND l.legacy_active AND l.legacy_role IN ('admin','tecnico');", "AND l.legacy_active;"),
 ('done not final', "ELSE ARRAY[]::text[] END", "ELSE ARRAY['in_progress','planned'] END"),
 ('title control characters', " OR ttl ~ '[[:cntrl:]]'", ""),
 ('due before start', " OR due<sched", ""),
 ('no row security', "ALTER TABLE auditar_sst.technician_agenda_v1 ENABLE ROW LEVEL SECURITY;\n", ""),
 ('api cannot execute', "GRANT EXECUTE ON FUNCTION auditar_sst.technician_agenda_v1(text,jsonb) TO auditar_sst_api;\n", ""),
 ('history without note', "VALUES(t.id,a,'status',old_status,nst,reason)", "VALUES(t.id,a,'status',old_status,nst,'')"),
 ('company filter ignored', " AND (c IS NULL OR x.company_id=c)", ""),
]
killed = 0
for name, old, new in MUTANTS:
    if SRC.count(old) != 1:
        sys.exit(f'anchor for {name!r} found {SRC.count(old)} times')
    with tempfile.NamedTemporaryFile('w', suffix='.sql', delete=False, encoding='utf-8') as f:
        f.write(SRC.replace(old, new)); path = f.name
    r = subprocess.run([str(HERE / 'run.sh'), path, 'agenda_mut'], capture_output=True, text=True)
    pathlib.Path(path).unlink()
    if r.returncode == 0:
        print(f'SURVIVED: {name}')
    else:
        killed += 1; print(f'killed: {name}')
print(f'{killed}/{len(MUTANTS)} mutants killed')
sys.exit(0 if killed == len(MUTANTS) else 1)
