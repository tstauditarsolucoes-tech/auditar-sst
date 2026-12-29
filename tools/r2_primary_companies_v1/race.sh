#!/usr/bin/env bash
# Two real sessions against the promotion: quota race and leaving the list during a reservation.
# Optional $1: alternative promotion file (mutants). Needs the throwaway PostgreSQL 16 on /tmp:55432.
set -euo pipefail
cd "$(dirname "$0")/../.."
P=${1:-central_neon/migrations/20261229-r2-primary-companies.sql}
T=tools/r2_primary_companies_v1
PSQL="psql -X -q -v ON_ERROR_STOP=1 -h /tmp -p 55432 -U postgres"
W=$(mktemp -d /tmp/r2r.XXXX); FAIL=0; PASS=0
ok(){ if [ "$2" = "t" ]; then PASS=$((PASS+1)); else FAIL=$((FAIL+1)); echo "FAIL: $1 ($2)"; fi; }
python3 - "$W" <<'EOF'
import pathlib, sys
rb = pathlib.Path('central_neon/migrations/20261228-r2-primary-internal-rollback.sql').read_text(encoding='utf-8')
pathlib.Path(sys.argv[1], 'previous.sql').write_text(rb[rb.index('CREATE OR REPLACE FUNCTION auditar_sst.private_media_put_v1'):rb.index('DROP FUNCTION auditar_sst.r2_primary_internal_v1')], encoding='utf-8')
EOF
$PSQL -d postgres -c "DROP DATABASE IF EXISTS r2_race" -c "CREATE DATABASE r2_race"
$PSQL -d r2_race -f $T/bed.sql
PGOPTIONS="-c check_function_bodies=off" $PSQL -d r2_race -f "$W/previous.sql"
PGOPTIONS="-c check_function_bodies=off" $PSQL -d r2_race -f "$P"
$PSQL -d r2_race <<'EOF'
CREATE SCHEMA t;
CREATE FUNCTION t.put(c uuid, aid uuid, n integer) RETURNS jsonb LANGUAGE sql AS
 $$ SELECT auditar_sst.r2_primary_internal_v1(c,'insp-1','photo',aid,'image/jpeg',encode(sha256(convert_to(rpad(aid::text,n,'.'),'UTF8')),'hex'),n,'reserve') $$;
UPDATE auditar_sst.r2_primary_settings_v1 SET total_quota_bytes=9663676416;
INSERT INTO auditar_sst.r2_primary_companies_v1(company_id,quota_bytes) VALUES('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',1048576);
EOF
SET="SELECT set_config('test.actor','11111111-1111-4111-8111-111111111111',false), set_config('test.staff','on',false), set_config('test.media','on',false);"
A=aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa

# 1. Two reservations that only fit one at a time.
( $PSQL -d r2_race -c "$SET" -c "BEGIN" -c "SELECT t.put('$A','d0000000-0000-4000-8000-000000000001',700000)" -c "SELECT pg_sleep(2)" -c "COMMIT" > "$W/s1.log" 2>&1; echo $? > "$W/s1.rc" ) &
sleep 0.5
( $PSQL -d r2_race -c "$SET" -c "SELECT t.put('$A','d0000000-0000-4000-8000-000000000002',700000)" > "$W/s2.log" 2>&1; echo $? > "$W/s2.rc" ) &
wait
rows=$($PSQL -d r2_race -tAc "SELECT count(*) FROM auditar_sst.private_media_pilot_v1 WHERE company_id='$A'")
ok "quota race: exactly one reservation" "$([ "$rows" = 1 ] && echo t || echo "rows=$rows")"
ok "quota race: the second waits and is refused by the quota" "$(grep -q 'media quota reached' "$W/s2.log" && echo t || tr '\n' ' ' < "$W/s2.log" | cut -c1-120)"

# 2. Leaving the list while another session reserves.
( $PSQL -d r2_race -c "BEGIN" -c "DELETE FROM auditar_sst.r2_primary_companies_v1 WHERE company_id='$A'" -c "SELECT pg_sleep(2)" -c "COMMIT" > "$W/s3.log" 2>&1 ) &
sleep 0.5
( $PSQL -d r2_race -c "$SET" -c "SELECT t.put('$A','d0000000-0000-4000-8000-000000000003',1000)" > "$W/s4.log" 2>&1 ) &
wait
rows=$($PSQL -d r2_race -tAc "SELECT count(*) FROM auditar_sst.private_media_pilot_v1 WHERE asset_id='d0000000-0000-4000-8000-000000000003'")
ok "leaving the list: no new asset after it commits" "$([ "$rows" = 0 ] && echo t || echo "rows=$rows")"
ok "leaving the list: the waiting reservation is refused" "$(grep -q 'forbidden' "$W/s4.log" && echo t || tr '\n' ' ' < "$W/s4.log" | cut -c1-120)"
echo "RACE $PASS/$((PASS+FAIL))"
rm -rf "$W"
[ $FAIL -eq 0 ]
