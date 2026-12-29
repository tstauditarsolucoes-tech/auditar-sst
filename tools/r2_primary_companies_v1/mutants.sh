#!/usr/bin/env bash
# Mutation run: each mutant changes one rule of the generated promotion; the checks must fail.
set -uo pipefail
cd "$(dirname "$0")/../.."
W=$(mktemp -d /tmp/r2m.XXXX)
python3 - "$W" <<'PY'
import pathlib, sys
w = pathlib.Path(sys.argv[1])
src = pathlib.Path('central_neon/migrations/20261229-r2-primary-companies.sql').read_text(encoding='utf-8')
cut = src.index('CREATE OR REPLACE FUNCTION auditar_sst.r2_primary_internal_v1(')
head, tail = src[:cut], src[cut:]
rb = tail.index('CREATE OR REPLACE FUNCTION auditar_sst.r2_primary_internal_restore_v1(')
fa, fb = tail[:rb], tail[rb:]
M = {
 'list-not-checked': ('a', "FOR SHARE;\n  IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;\n", 'FOR SHARE;\n'),
 'no-total-cap': ('a', ' OR total+n>cap', ''),
 'no-used-check': ('a', 'used+n>quota OR ', ''),
 'no-receipts-check': ('a', ' OR company_total+n>quota', ''),
 'used-boundary': ('a', 'used+n>quota', 'used+n>=quota'),
 'total-boundary': ('a', 'total+n>cap', 'total+n>=cap'),
 'missing-settings-tolerated': ('a', "  IF NOT FOUND THEN RAISE EXCEPTION 'media quota reached' USING ERRCODE='54000'; END IF;\n", ''),
 'list-gates-repeat': ('a', " SELECT * INTO src FROM", " IF NOT EXISTS(SELECT 1 FROM auditar_sst.r2_primary_companies_v1 WHERE company_id=c) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;\n SELECT * INTO src FROM"),
 'restore-needs-list': ('b', " IF NOT FOUND OR NOT coalesce(auditar_sst.company_role(c)='auditar_admin',false)", " IF NOT FOUND OR NOT EXISTS(SELECT 1 FROM auditar_sst.r2_primary_companies_v1 WHERE company_id=c) OR NOT coalesce(auditar_sst.company_role(c)='auditar_admin',false)"),
 'restore-without-admin': ('b*', "coalesce(auditar_sst.company_role(c)='auditar_admin',false)", 'true'),
 'enabled-without-access': ('b', " SELECT coalesce(auditar_sst.staff_access(auditar_sst.actor_id(),c),false)\n  AND EXISTS", ' SELECT EXISTS'),
 'enabled-not-granted': ('b', 'GRANT EXECUTE ON FUNCTION auditar_sst.r2_primary_enabled_v1(uuid) TO auditar_sst_api;\n', ''),
 'qa-seed-1gib': ('h', "SELECT id,31457280,'QA", "SELECT id,1073741824,'QA"),
 'settings-9gib': ('h', 'VALUES(true,536870912)', 'VALUES(true,9663676416)'),
 'tables-open': ('h', 'FROM PUBLIC, auditar_sst_api;\n', 'FROM PUBLIC;\nGRANT SELECT ON auditar_sst.r2_primary_companies_v1 TO auditar_sst_api;\n'),
}
for name, (part, old, new) in M.items():
    h, a, b = head, fa, fb
    if part == 'h':
        assert h.count(old) == 1, name; h = h.replace(old, new)
    elif part == 'a':
        assert a.count(old) == 1, name; a = a.replace(old, new)
    elif part == 'b':
        assert b.count(old) == 1, name; b = b.replace(old, new)
    else:
        assert b.count(old) == 2, name; b = b.replace(old, new)
    (w / (name + '.sql')).write_text(h + a + b, encoding='utf-8')
PY
killed=0; survived=""
for f in "$W"/*.sql; do
 n=$(basename "$f" .sql)
 if MUTANT=1 tools/r2_primary_companies_v1/run.sh "$f" > "$W/$n.log" 2>&1; then survived="$survived $n"; else killed=$((killed+1)); fi
done
total=$(ls "$W"/*.sql | wc -l)
echo "MUTANTS killed $killed/$total; survived:${survived:- none}"
rm -rf "$W"
