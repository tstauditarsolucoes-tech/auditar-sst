#!/usr/bin/env python3
"""Mutation check for the treatment migration: every mutant must make checks.sql fail.
Usage: python3 mutants.py  (needs the local Postgres of run.sh)."""
import pathlib, subprocess, sys, tempfile
HERE = pathlib.Path(__file__).resolve().parent
MIG = HERE.parent.parent / 'central_neon/migrations/20261229-technician-treatment.sql'
SRC = MIG.read_text(encoding='utf-8')
# Equivalent mutants left out on purpose: staff_access already requires an active
# company, and treatment_post refuses a record that is not an object, so the
# active filter of the inbox companies and the record check are defence in depth.
MUTANTS = [
 ('clients pass the team gate', "AND l.legacy_role IN ('admin','tecnico');", "AND l.legacy_role IN ('admin','tecnico','cliente');"),
 ('company access not checked', "IF c IS NULL OR NOT coalesce(auditar_sst.staff_access(a,c),false) THEN RETURN denied; END IF;", "IF c IS NULL THEN RETURN denied; END IF;"),
 ('inbox ignores company access', "WHERE co.active AND (c IS NULL OR co.id=c) AND coalesce(auditar_sst.staff_access(a,co.id),false)", "WHERE co.active AND (c IS NULL OR co.id=c)"),
 ('inbox ignores the company filter', "WHERE co.active AND (c IS NULL OR co.id=c) AND", "WHERE co.active AND"),
 ('archived findings in the inbox', "   WHERE f.status<>'archived' AND i.status='published'\n  ), ev AS (", "   WHERE i.status='published'\n  ), ev AS ("),
 ('closed status wrong', "WHEN l.typ='eficacia_confirmada' THEN 'Concluída'", "WHEN l.typ='eficacia_confirmada' THEN 'Concluído'"),
 ('client last ignored', "WHEN l.actor_role='cliente' THEN 'Aguardando Auditar'", "WHEN l.actor_role='xcliente' THEN 'Aguardando Auditar'"),
 ('verification ignored', "WHEN l.typ='solicitar_verificacao' THEN 'Aguardando verificação'", "WHEN l.typ='xsolicitar' THEN 'Aguardando verificação'"),
 ('client deadline counts', "WHERE actor_role<>'cliente' AND coalesce(event->>'dueDate','')<>''", "WHERE coalesce(event->>'dueDate','')<>''"),
 ('closed still overdue', "l.typ<>'eficacia_confirmada' AND coalesce(d.due_date,'')<>''", "coalesce(d.due_date,'')<>''"),
 ('newest last', "ORDER BY r.created_at DESC,r.company_id,r.topic_id)", "ORDER BY r.created_at,r.company_id,r.topic_id)"),
 ('summary verification wrong', "'awaitingVerification',(SELECT count(*) FROM rows WHERE status='Aguardando verificação')", "'awaitingVerification',0"),
 ('topics include archived', "WHERE f.company_id=c AND f.status<>'archived' AND i.status='published' ORDER BY", "WHERE f.company_id=c AND i.status='published' ORDER BY"),
 ('topics without general', "jsonb_build_array(jsonb_build_object('id','GERAL','title','Comunicação geral'))||", "'[]'::jsonb||"),
 ('list keeps central id', "RETURN result||jsonb_build_object('companyId',cl);", "RETURN result;"),
 ('list error not mapped', "  EXCEPTION WHEN insufficient_privilege THEN RETURN unavailable;\n", ""),
 ('collision not mapped', "  WHEN unique_violation THEN\n", "  WHEN division_by_zero THEN\n"),
 ('date errors not mapped', "WHEN invalid_parameter_value OR invalid_datetime_format OR datetime_field_overflow THEN RETURN invalid;", "WHEN invalid_parameter_value THEN RETURN invalid;"),
 ('archived topic reported as type', "IF t<>'GERAL' AND NOT EXISTS(", "IF false AND NOT EXISTS("),
 ('api cannot execute', "GRANT EXECUTE ON FUNCTION auditar_sst.technician_treatment_v1(text,jsonb) TO auditar_sst_api;\n", ""),
]
killed = 0
for name, old, new in MUTANTS:
    if SRC.count(old) != 1:
        sys.exit(f'anchor for {name!r} found {SRC.count(old)} times')
    with tempfile.NamedTemporaryFile('w', suffix='.sql', delete=False, encoding='utf-8') as f:
        f.write(SRC.replace(old, new)); path = f.name
    r = subprocess.run([str(HERE / 'run.sh'), path, 'treatment_mut'], capture_output=True, text=True)
    pathlib.Path(path).unlink()
    if r.returncode == 0:
        print(f'SURVIVED: {name}')
    else:
        killed += 1; print(f'killed: {name}')
print(f'{killed}/{len(MUTANTS)} mutants killed')
sys.exit(0 if killed == len(MUTANTS) else 1)
