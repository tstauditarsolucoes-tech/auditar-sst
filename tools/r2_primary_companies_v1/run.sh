#!/usr/bin/env bash
# Local tests of 20261229-r2-primary-companies.sql (promotion, re-application, guards, both ways back).
# Needs the throwaway PostgreSQL 16 on /tmp:55432. Optional $1: alternative promotion file (mutants).
set -euo pipefail
cd "$(dirname "$0")/../.."
P=${1:-central_neon/migrations/20261229-r2-primary-companies.sql}
R=central_neon/migrations/20261229-r2-primary-companies-rollback.sql
RQ=central_neon/migrations/20261229-r2-primary-companies-qa-rollback.sql
T=tools/r2_primary_companies_v1
PSQL="psql -X -q -v ON_ERROR_STOP=1 -h /tmp -p 55432 -U postgres"
OFF="-c check_function_bodies=off"
W=$(mktemp -d /tmp/r2c.XXXX)
FAIL=0; PASS=0
ok(){ if [ "$2" = "t" ]; then PASS=$((PASS+1)); else FAIL=$((FAIL+1)); echo "FAIL: $1 ($2)"; fi; }
refuses(){ # name db file pattern [pgoptions]
 if PGOPTIONS="${5:-}" $PSQL -d "$2" -f "$3" >"$W/out" 2>&1; then ok "$1" "applied"; return; fi
 if grep -q "$4" "$W/out"; then ok "$1" t; else ok "$1" "$(tr '\n' ' ' <"$W/out" | cut -c1-160)"; fi
}
q(){ $PSQL -d "$1" -tAc "$2"; }

python3 $T/build.py --check > "$W/hashes.txt"
python3 - "$W" <<'EOF'
import pathlib, sys
w = pathlib.Path(sys.argv[1]); mig = pathlib.Path('central_neon/migrations')
rb = (mig / '20261228-r2-primary-internal-rollback.sql').read_text(encoding='utf-8')
(w / 'previous.sql').write_text(rb[rb.index('CREATE OR REPLACE FUNCTION auditar_sst.private_media_put_v1'):rb.index('DROP FUNCTION auditar_sst.r2_primary_internal_v1')], encoding='utf-8')
src = (mig / '20261228-r2-primary-internal.sql').read_text(encoding='utf-8')
i = src.index('CREATE OR REPLACE FUNCTION auditar_sst.original_publication_media_v1')
j = src.index('CREATE OR REPLACE FUNCTION auditar_sst.original_client_pdfs_v1')
later = src[i:j].replace('AS $function$', 'AS $function$\n-- later redefinition (test marker)', 1)
(w / 'later.sql').write_text(later, encoding='utf-8')
rows = ['CREATE TABLE public.expected(kind text, name text, md5 text);']
for line in (w / 'hashes.txt').read_text().splitlines():
    p = line.split()
    if p[0] in ('a_new', 'b_new', 'e_new'): rows.append(f"INSERT INTO public.expected VALUES('new','{p[0][0]}','{p[1]}');")
    elif p[0] in ('a_0228', 'b_0228'): rows.append(f"INSERT INTO public.expected VALUES('0228','{p[0][0]}','{p[1]}');")
    elif p[0] == 'copied': rows.append(f"INSERT INTO public.expected VALUES('after_s0','{p[1]}','{p[2]}');")
    elif p[0] == 'previous': rows.append(f"INSERT INTO public.expected VALUES('previous','{p[1]}','{p[2]}');")
(w / 'expected.sql').write_text('\n'.join(rows) + '\n')
EOF
NAMES="'private_media_put_v1','ronda_photo_put_v1','private_media_get_v1','internal_media_object_v1','r2_shadow_receipt_v1','portal_media_v1','original_publication_media_v1','original_client_pdfs_v1'"
for db in r2_s0 r2_s1 r2_tamper r2_incons; do $PSQL -d postgres -c "DROP DATABASE IF EXISTS $db"; done
for db in r2_s0 r2_s1; do
 $PSQL -d postgres -c "CREATE DATABASE $db"
 $PSQL -d $db -f $T/bed.sql
 PGOPTIONS="$OFF" $PSQL -d $db -f "$W/previous.sql"
 $PSQL -d $db -f "$W/expected.sql"
done
# Homologation-like start: QA fixture, 20261228 applied, then a later redefinition of one copied function.
$PSQL -d r2_s1 -c "INSERT INTO auditar_sst.companies VALUES('edc46cd9-3b25-4b80-9a01-21218d7def89','QA FICTÍCIA B — NÃO OPERACIONAL')"
PGOPTIONS="$OFF" $PSQL -d r2_s1 -f central_neon/migrations/20261228-r2-primary-internal.sql
PGOPTIONS="$OFF" $PSQL -d r2_s1 -f "$W/later.sql"
$PSQL -d r2_s1 -c "INSERT INTO public.expected SELECT 'after_s1',proname,md5(prosrc) FROM pg_proc WHERE pronamespace='auditar_sst'::regnamespace AND proname IN ($NAMES)"
ok "homologation start has the 20261228 functions" "$(q r2_s1 "SELECT md5(prosrc)='2e59cac3cd9938e0dc02a071060e380f' FROM pg_proc WHERE proname='r2_primary_internal_v1'")"
ok "production start has the functions before 20261228" "$(q r2_s0 "SELECT count(*)=8 FROM public.expected e JOIN pg_proc p ON p.proname=e.name AND md5(p.prosrc)=e.md5 WHERE e.kind='previous'")"

# Guards before promotion.
$PSQL -d postgres -c "CREATE DATABASE r2_incons TEMPLATE r2_s0"
$PSQL -d r2_incons -c "CREATE FUNCTION auditar_sst.r2_primary_internal_v1(c uuid, r text, k text, aid uuid, m text, h text, n integer, mode text) RETURNS jsonb LANGUAGE sql AS 'SELECT NULL::jsonb'"
refuses "promotion refuses functions without the storage column" r2_incons "$P" "unexpected R2 primary state" "$OFF"

# Promotion and checks.
PGOPTIONS="$OFF" $PSQL -d r2_s0 -f "$P"
$PSQL -d r2_s1 -f "$P"
for s in s0 s1; do
 $PSQL -d r2_$s -v state=$s -v mutant="${MUTANT:-0}" -f $T/checks.sql > "$W/checks_$s.txt"
 r=$(grep -o 'RESULT [0-9]*/[0-9]*' "$W/checks_$s.txt"); n=${r#RESULT }; good=${n%/*}; all=${n#*/}
 if [ "$good" = "$all" ]; then ok "checks $s ($n)" t; else ok "checks $s ($n)" "$(grep '|' "$W/checks_$s.txt" | head -5 | tr '\n' ' ')"; fi
done

if [ "${MUTANT:-0}" = 1 ]; then echo "RUN $PASS/$((PASS+FAIL))"; rm -rf "$W"; [ $FAIL -eq 0 ]; exit; fi
# Re-application changes nothing.
for s in s0 s1; do
 before=$(q r2_$s "SELECT string_agg(proname||md5(prosrc),',' ORDER BY proname) FROM pg_proc WHERE pronamespace='auditar_sst'::regnamespace")
 lists=$(q r2_$s "SELECT (SELECT string_agg(company_id||':'||quota_bytes,',' ORDER BY company_id) FROM auditar_sst.r2_primary_companies_v1)||'|'||(SELECT total_quota_bytes FROM auditar_sst.r2_primary_settings_v1)")
 if [ $s = s0 ]; then PGOPTIONS="$OFF" $PSQL -d r2_$s -f "$P"; else $PSQL -d r2_$s -f "$P"; fi
 after=$(q r2_$s "SELECT string_agg(proname||md5(prosrc),',' ORDER BY proname) FROM pg_proc WHERE pronamespace='auditar_sst'::regnamespace")
 lists2=$(q r2_$s "SELECT (SELECT string_agg(company_id||':'||quota_bytes,',' ORDER BY company_id) FROM auditar_sst.r2_primary_companies_v1)||'|'||(SELECT total_quota_bytes FROM auditar_sst.r2_primary_settings_v1)")
 [ "$before" = "$after" ] && ok "re-application keeps functions $s" t || ok "re-application keeps functions $s" changed
 [ "$lists" = "$lists2" ] && ok "re-application keeps list and total $s ($lists)" t || ok "re-application keeps list and total $s" "$lists -> $lists2"
done
ok "later redefinition kept on homologation" "$(q r2_s1 "SELECT position('test marker' in prosrc)>0 FROM pg_proc WHERE proname='original_publication_media_v1'")"
$PSQL -d postgres -c "CREATE DATABASE r2_tamper TEMPLATE r2_s1"
q r2_tamper "SELECT pg_get_functiondef('auditar_sst.r2_primary_internal_v1(uuid,text,text,uuid,text,text,integer,text)'::regprocedure)" | sed 's/^BEGIN$/BEGIN -- changed/' > "$W/tamper.sql"
echo ";" >> "$W/tamper.sql"; $PSQL -d r2_tamper -f "$W/tamper.sql"
refuses "promotion refuses an unknown version of the function" r2_tamper "$P" "unexpected R2 primary state"

# Restore every R2-only row (the documented first step of any way back).
REHYDRATE="SELECT set_config('test.actor','11111111-1111-4111-8111-111111111111',false), set_config('test.staff','on',false), set_config('test.media','on',false), set_config('test.role','auditar_admin',false);
SELECT bool_and(auditar_sst.r2_primary_internal_restore_v1(company_id,record_id,kind,asset_id,convert_to(rpad(asset_id::text,r2_size_bytes,'.'),'UTF8')))
 FROM auditar_sst.private_media_pilot_v1 WHERE data IS NULL;"
for s in s0 s1; do
 refuses "production way back refuses while companies are listed ($s)" r2_$s $R "remove every company"
 $PSQL -d r2_$s -c "DELETE FROM auditar_sst.r2_primary_companies_v1"
 refuses "production way back refuses R2-only rows ($s)" r2_$s $R "rehydrate all candidate rows"
 $PSQL -d r2_$s -c "$REHYDRATE" > /dev/null
 ok "every R2-only row restored ($s)" "$(q r2_$s "SELECT NOT EXISTS(SELECT 1 FROM auditar_sst.private_media_pilot_v1 WHERE data IS NULL)")"
done
refuses "production way back refuses a later redefinition (homologation)" r2_s1 $R "return later migrations"
refuses "homologation way back refuses production (no fixture)" r2_s0 $RQ "isolated QA fixture required"
PGOPTIONS="$OFF" $PSQL -d r2_s0 -f $R
ok "production way back restores the eight earlier functions" "$(q r2_s0 "SELECT count(*)=8 FROM public.expected e JOIN pg_proc p ON p.proname=e.name AND md5(p.prosrc)=e.md5 WHERE e.kind='previous'")"
ok "production way back removes the new objects" "$(q r2_s0 "SELECT to_regprocedure('auditar_sst.r2_primary_enabled_v1(uuid)') IS NULL AND to_regprocedure('auditar_sst.r2_primary_internal_v1(uuid,text,text,uuid,text,text,integer,text)') IS NULL AND to_regclass('auditar_sst.r2_primary_companies_v1') IS NULL AND to_regclass('auditar_sst.r2_primary_settings_v1') IS NULL AND NOT EXISTS(SELECT 1 FROM pg_attribute WHERE attrelid='auditar_sst.private_media_pilot_v1'::regclass AND attname='r2_size_bytes' AND NOT attisdropped) AND (SELECT attnotnull FROM pg_attribute WHERE attrelid='auditar_sst.private_media_pilot_v1'::regclass AND attname='data')")"
ok "production way back keeps every byte and receipt" "$(q r2_s0 "SELECT (SELECT count(*) FROM auditar_sst.private_media_pilot_v1)=8 AND (SELECT count(*) FROM auditar_sst.r2_shadow_receipts_v1)=8")"
PGOPTIONS="$OFF" $PSQL -d r2_s0 -f "$P"
ok "promotion again after the production way back" "$(q r2_s0 "SELECT md5(prosrc)=(SELECT md5 FROM public.expected WHERE kind='new' AND name='a') FROM pg_proc WHERE proname='r2_primary_internal_v1'")"
$PSQL -d r2_s1 -f $RQ
ok "homologation way back returns to 20261228" "$(q r2_s1 "SELECT (SELECT md5(prosrc) FROM pg_proc WHERE proname='r2_primary_internal_v1')='2e59cac3cd9938e0dc02a071060e380f' AND (SELECT md5(prosrc) FROM pg_proc WHERE proname='r2_primary_internal_restore_v1')='adcedc7d7718b6dfd48eae4199c8cc74' AND to_regprocedure('auditar_sst.r2_primary_enabled_v1(uuid)') IS NULL AND to_regclass('auditar_sst.r2_primary_companies_v1') IS NULL")"
ok "homologation way back keeps API rights" "$(q r2_s1 "SELECT bool_and(has_function_privilege('auditar_sst_api',oid,'EXECUTE') AND NOT has_function_privilege('public',oid,'EXECUTE')) FROM pg_proc WHERE proname IN ('r2_primary_internal_v1','r2_primary_internal_restore_v1')")"
$PSQL -d r2_s1 -f "$P"
ok "promotion again after the homologation way back" "$(q r2_s1 "SELECT (SELECT md5(prosrc) FROM pg_proc WHERE proname='r2_primary_internal_v1')=(SELECT md5 FROM public.expected WHERE kind='new' AND name='a') AND EXISTS(SELECT 1 FROM auditar_sst.r2_primary_companies_v1 WHERE quota_bytes=31457280)")"
echo "RUN $PASS/$((PASS+FAIL))"
rm -rf "$W"
[ $FAIL -eq 0 ]
