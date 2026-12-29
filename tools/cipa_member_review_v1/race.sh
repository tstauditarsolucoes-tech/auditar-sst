#!/bin/bash
# Concurrency checks for CICLO-01 (renewal x ending the mandate) and the acceptance lock order.
# Local disposable PostgreSQL 16 on /tmp:55432 only. Variant: none | fix | path of a migration file.
# Expected with the fix: the new link is closed and the member area is closed (42501);
# acceptance during the ending gets "invitation unavailable" and no deadlock happens.
# Usage: race.sh <db> <variant: none|fix|<mutant-file>> <scenario: renewal|accept>
R="$(cd "$(dirname "$0")/../.." && pwd)"; DB="$1"; VAR="$2"; SC="$3"
P="psql -X -q -t -A -h /tmp -p 55432 -U postgres"
$P -d postgres -c "DROP DATABASE IF EXISTS $DB" -c "CREATE DATABASE $DB" >/dev/null 2>&1
cd "$R" && $P -v ON_ERROR_STOP=1 -d "$DB" -f tools/cipa_member_review_v1/stub.sql >/dev/null 2>&1 || { echo stub failed; exit 9; }
case "$VAR" in none) ;; fix) $P -v ON_ERROR_STOP=1 -d "$DB" -f central_neon/migrations/20261229-cipa-member-review-fixes.sql >/dev/null 2>&1 || { echo mig failed; exit 9; };;
 *) $P -v ON_ERROR_STOP=1 -d "$DB" -f "$VAR" >/dev/null 2>&1 || { echo mutant failed; exit 9; };; esac
A=11111111-1111-4111-8111-111111111111; T1=dddddddd-0000-4000-8000-0000000000d1
q(){ $P -v ON_ERROR_STOP=1 -d "$DB" -c "$1"; }
md(){ echo "SELECT auditar_sst.cipa_mandates_v1('$A','save','$1',jsonb_build_object('baseVersion','$7','establishmentKey','$2','title','$3','startsOn',(current_date+$4)::text,'endsOn',(current_date+$5)::text,'status','$6','notes',''));"; }
TODAY="(now() AT TIME ZONE 'America/Fortaleza')::date"
if [ "$SC" = renewal ]; then
 MOLD=7b000000-0000-4000-8000-000000000001; MNEW=7b000000-0000-4000-8000-000000000002; U=eeeeeeee-0000-4000-8000-000000000031
 q "SELECT set_config('auditar.subject','$T1',false); $(md $MOLD c1 Antigo -100 200 active 0) SELECT auditar_sst.cipa_member_invite_v1('save','$A',jsonb_build_object('mandateId','$MOLD','email','race-u@qa.test','workerId','case-27','role','Titular','representation','Empregados','jobTitle',''));" >/dev/null
 q "INSERT INTO neon_auth.\"user\"(id,name,email,\"emailVerified\",banned) VALUES('$U','U','race-u@qa.test',true,false); INSERT INTO neon_auth.account(\"accountId\",\"providerId\",\"userId\",password) VALUES('u','credential','$U','x'); SELECT set_config('auditar.subject','$U',false); SELECT auditar_sst.cipa_member_invite_v1('accept',NULL,NULL);" >/dev/null
 q "SELECT set_config('auditar.subject','$T1',false); $(md $MNEW c2 Novo 0 364 active 0)" >/dev/null
 LOLD=$(q "SELECT l.id FROM auditar_sst.cipa_member_links l JOIN auditar_sst.identities i ON i.id=l.identity_id WHERE i.auth_subject='$U' AND l.mandate_id='$MOLD'")
 ( printf "BEGIN;\nSELECT 1 FROM auditar_sst.cipa_member_links WHERE id='%s' FOR UPDATE;\nSELECT pg_sleep(4);\nCOMMIT;\n" "$LOLD" | $P -d "$DB" >/dev/null 2>&1 ) &
 sleep 0.5
 ( printf "SELECT set_config('auditar.subject','%s',false);\nSELECT auditar_sst.cipa_member_invite_v1('save','%s',jsonb_build_object('mandateId','%s','email','race-u@qa.test','workerId','case-27','role','Titular','representation','Empregados','jobTitle',''))->>'status';\n" "$T1" "$A" "$MNEW" | $P -d "$DB" > "${TMPDIR:-/tmp}/cipa_race_a.out" 2>&1; echo "A done $(date +%s.%N)" >> "${TMPDIR:-/tmp}/cipa_race_a.out" ) &
 sleep 0.5
 printf "BEGIN;\nSELECT set_config('auditar.subject','%s',false);\n%s\nSELECT auditar_sst.cipa_member_invite_v1('sync','%s','{\"mandateId\":\"%s\"}')->>'status';\nCOMMIT;\n" "$T1" "$(md $MNEW c2 Novo 0 0 ended 1)" "$A" "$MNEW" | $P -d "$DB" > "${TMPDIR:-/tmp}/cipa_race_b.out" 2>&1; echo "B done $(date +%s.%N)" >> "${TMPDIR:-/tmp}/cipa_race_b.out"
 wait
 echo "renovação: $(grep -v done "${TMPDIR:-/tmp}/cipa_race_a.out" | tr '\n' ' ') | encerrar: $(grep -v done "${TMPDIR:-/tmp}/cipa_race_b.out" | grep -v '^{' | tr '\n' ' ')"
 echo "mandato novo: $(q "SELECT status FROM auditar_sst.cipa_mandates_v1 WHERE company_id='$A' AND id='$MNEW'") | vínculo no mandato novo: $(q "SELECT CASE WHEN l.active AND $TODAY BETWEEN l.starts_on AND l.ends_on THEN 'VIVO' ELSE 'fechado' END FROM auditar_sst.cipa_member_links l JOIN auditar_sst.identities i ON i.id=l.identity_id WHERE i.auth_subject='$U' AND l.mandate_id='$MNEW'") | área do integrante: $(q "SELECT set_config('auditar.subject','$U',false); DO \$\$BEGIN PERFORM auditar_sst.cipa_member_scope(); RAISE NOTICE 'ABERTA'; EXCEPTION WHEN OTHERS THEN RAISE NOTICE 'fechada (%)',SQLSTATE; END\$\$;" 2>&1 | grep -o 'ABERTA\|fechada ([0-9A-Z]*)')"
else
 MD=7b000000-0000-4000-8000-000000000003; U=eeeeeeee-0000-4000-8000-000000000032
 q "SELECT set_config('auditar.subject','$T1',false); $(md $MD c3 Corrida -10 300 active 0) SELECT auditar_sst.cipa_member_invite_v1('save','$A',jsonb_build_object('mandateId','$MD','email','race-a@qa.test','workerId','case-28','role','Titular','representation','Empregados','jobTitle',''));" >/dev/null
 q "INSERT INTO neon_auth.\"user\"(id,name,email,\"emailVerified\",banned) VALUES('$U','U2','race-a@qa.test',true,false); INSERT INTO neon_auth.account(\"accountId\",\"providerId\",\"userId\",password) VALUES('u2','credential','$U','x');" >/dev/null
 ( printf "BEGIN;\nSELECT set_config('auditar.subject','%s',false);\n%s\nSELECT pg_sleep(2);\nSELECT auditar_sst.cipa_member_invite_v1('sync','%s','{\"mandateId\":\"%s\"}')->>'status';\nCOMMIT;\n" "$T1" "$(md $MD c3 Corrida -10 0 ended 1)" "$A" "$MD" | $P -d "$DB" > "${TMPDIR:-/tmp}/cipa_race_b.out" 2>&1 ) &
 sleep 0.5
 printf "SELECT set_config('auditar.subject','%s',false);\nSELECT auditar_sst.cipa_member_invite_v1('accept',NULL,NULL)->>'accepted';\n" "$U" | $P -d "$DB" > "${TMPDIR:-/tmp}/cipa_race_a.out" 2>&1
 wait
 echo "aceite: $(grep -v '^eeee' "${TMPDIR:-/tmp}/cipa_race_a.out" | grep -o 'ERROR: .*\|true' | head -1) | encerrar: $(grep -o 'ERROR: .*\|ended' "${TMPDIR:-/tmp}/cipa_race_b.out" | head -1)"
 echo "convite: $(q "SELECT status FROM auditar_sst.cipa_member_invites_v1 WHERE email='race-a@qa.test'") | identidade criada: $(q "SELECT count(*) FROM auditar_sst.identities WHERE auth_subject='$U'") | mandato: $(q "SELECT status FROM auditar_sst.cipa_mandates_v1 WHERE company_id='$A' AND id='$MD'")"
fi
