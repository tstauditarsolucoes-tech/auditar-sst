#!/bin/sh
# Rollback checks: refused with tasks, clean when empty, migration re-applies.
set -eu
HERE=$(cd "$(dirname "$0")" && pwd); M=$HERE/../../central_neon/migrations
P="psql -X -q -v ON_ERROR_STOP=1 -h /tmp -p 55432 -U postgres"
$P -d postgres -c "DROP DATABASE IF EXISTS agenda_rb" -c "CREATE DATABASE agenda_rb" >/dev/null
$P -d agenda_rb -f "$HERE/stub.sql" >/dev/null
$P -d agenda_rb -f "$M/20261229-technician-agenda.sql" >/dev/null
$P -d agenda_rb -f "$M/20261229-technician-agenda.sql" >/dev/null   # applies twice
$P -d agenda_rb -c "SELECT set_config('auditar.subject','aaaaaaaa-0000-4000-8000-000000000001',false)" \
 -c "SELECT auditar_sst.technician_agenda_v1('create','{\"companyId\":\"qa-a\",\"technicianId\":\"tec2\",\"title\":\"Vistoria\",\"scheduledAt\":\"2026-12-30T12:00:00Z\",\"requestId\":\"rb-1\"}')->>'ok'" | grep -q t
if $P -d agenda_rb -f "$M/20261229-technician-agenda-rollback.sql" >/dev/null 2>&1; then echo 'FAIL: rollback ran with tasks'; exit 1; fi
$P -d agenda_rb -Atc "SELECT count(*) FROM auditar_sst.technician_agenda_v1" | grep -qx 1 || { echo 'FAIL: task lost'; exit 1; }
$P -d agenda_rb -c "DELETE FROM auditar_sst.technician_agenda_events_v1" -c "DELETE FROM auditar_sst.technician_agenda_v1" >/dev/null
$P -d agenda_rb -f "$M/20261229-technician-agenda-rollback.sql" >/dev/null
$P -d agenda_rb -Atc "SELECT count(*) FROM pg_class WHERE relname LIKE 'technician_agenda%' UNION ALL SELECT count(*) FROM pg_proc WHERE proname LIKE 'technician_agenda%'" | tr '\n' ' ' | grep -qx '0 0 ' || { echo 'FAIL: objects left'; exit 1; }
$P -d agenda_rb -f "$M/20261229-technician-agenda.sql" >/dev/null
echo 'agenda rollback: refused with tasks, clean when empty, re-applies'
