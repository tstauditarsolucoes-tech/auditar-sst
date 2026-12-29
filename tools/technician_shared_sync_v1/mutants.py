#!/usr/bin/env python3
"""Mutation checks: kill only on a behavioral assertion, not broken SQL/setup."""
import argparse
from pathlib import Path
import subprocess
import tempfile

HERE = Path(__file__).resolve().parent
MIG = HERE.parent.parent / 'central_neon' / 'migrations'
MUTANTS = {
    'worksite': ('worksite-followup', [
        ('scope', 'IF matches<>1 OR NOT coalesce(auditar_sst.staff_access(a,c),false)', 'IF matches<>1'),
        ('stale', 'IF base<>current_version THEN', 'IF false THEN'),
        ('diary-max', 'IF jsonb_array_length(logs)>80 THEN', 'IF false THEN'),
        ('diary-note', 'OR char_length(note_) NOT BETWEEN 1 AND 800', 'OR false'),
        ('phase', "IF phase_ NOT IN ('Planejamento','Fundação','Estrutura','Alvenaria','Instalações','Acabamento','Entrega','Outros')", 'IF false'),
        ('rls', 'ENABLE ROW LEVEL SECURITY', 'DISABLE ROW LEVEL SECURITY'),
    ]),
    'groups': ('company-groups', [
        ('actor-role', "AND l.legacy_role IN ('admin','tecnico')", ''),
        ('stale', "IF coalesce(current_version,0)<>(item->>'version')::bigint THEN", 'IF false THEN'),
        ('duplicates', 'IF c=ANY(seen) THEN', 'IF false THEN'),
        ('batch-max', 'IF jsonb_array_length(changes)>250 THEN', 'IF false THEN'),
        ('atomicity', 'IF NOT conflict_ THEN', 'IF true THEN'),
        ('leak', 'AND coalesce(auditar_sst.staff_access(a,g.company_id),false);', ';'),
        ('rls', 'ENABLE ROW LEVEL SECURITY', 'DISABLE ROW LEVEL SECURITY'),
    ]),
}

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--anchors-only', action='store_true')
    args = ap.parse_args()
    total = 0
    for suite, (suffix, mutations) in MUTANTS.items():
        original = (MIG / f'20261229-technician-{suffix}.sql').read_text()
        for name, before, after in mutations:
            assert original.count(before) == 1, (suite, name)
            mutated = original.replace(before, after)
            total += 1
            if args.anchors_only:
                continue
            with tempfile.TemporaryDirectory() as d:
                file = Path(d) / 'mutation.sql'
                file.write_text(mutated)
                r = subprocess.run([str(HERE / 'run.sh'), suite, str(file)], capture_output=True, text=True)
                if r.returncode != 3:
                    print(r.stdout, r.stderr)
                    raise SystemExit(f'{suite}/{name}: not killed by an assertion (exit {r.returncode})')
                print(f'killed {suite}/{name}')
    print(f'{total} mutation anchors verified' if args.anchors_only else f'{total} mutants killed')

if __name__ == '__main__':
    main()
