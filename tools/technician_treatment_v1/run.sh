#!/bin/sh
# Treatment checks on a fresh local database. Usage: run.sh [migration-file] [db-name]
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
MIG=${1:-$HERE/../../central_neon/migrations/20261229-technician-treatment.sql}
DB=${2:-treatment_t}
P="psql -X -q -v ON_ERROR_STOP=1 -h /tmp -p 55432 -U postgres"
$P -d postgres -c "DROP DATABASE IF EXISTS $DB" -c "CREATE DATABASE $DB" >/dev/null
$P -d "$DB" -f "$HERE/stub.sql" >/dev/null
[ "$MIG" = none ] || $P -d "$DB" -f "$MIG" >/dev/null
$P -d "$DB" -f "$HERE/checks.sql"
