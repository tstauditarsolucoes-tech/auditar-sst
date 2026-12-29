#!/bin/sh
# Fresh local cluster, private Unix socket only. Never use a configured/remote DB.
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
case "${1:-}" in worksite) suffix=worksite-followup;; groups) suffix=company-groups;; *) echo 'usage: run.sh worksite|groups [mutant.sql]' >&2; exit 2;; esac
if command -v pg_config >/dev/null 2>&1; then PATH="$(pg_config --bindir):$PATH"; export PATH; fi
for bin in initdb pg_ctl psql; do
 command -v "$bin" >/dev/null 2>&1 || { echo "PostgreSQL local indisponível: $bin" >&2; exit 77; }
done
[ "$(id -u)" != 0 ] || { echo 'Execute como usuário local sem privilégios de root.' >&2; exit 77; }
base="$HERE/../../central_neon/migrations/20261229-technician-$suffix"
mig="${2:-$base.sql}"
name=technician_$(echo "$suffix" | tr '-' '_')_v1
temp=$(mktemp -d)
cleanup(){ pg_ctl -D "$temp/db" -m immediate -w stop >/dev/null 2>&1 || true; rm -rf "$temp"; }
trap cleanup EXIT HUP INT TERM
initdb -D "$temp/db" -U postgres --auth=trust --locale=C --encoding=UTF8 >/dev/null || exit 2
pg_ctl -D "$temp/db" -l "$temp/log" -o "-k $temp -h '' -p 55432" -w start >/dev/null || exit 2
p(){ psql -X -q -v ON_ERROR_STOP=1 -h "$temp" -p 55432 -U postgres -d postgres "$@"; }
p -f "$HERE/stub.sql" >/dev/null || exit 2
p -f "$mig" >/dev/null || exit 2
if ! p -f "$HERE/$1-checks.sql" >"$temp/checks.log" 2>&1; then
 cat "$temp/checks.log"
 if grep -q 'check failed:' "$temp/checks.log"; then exit 3; fi
 exit 2
fi
# Never delete real history on rollback: first assert guard rejects populated table.
if p -f "$base-rollback.sql" >"$temp/rollback.log" 2>&1; then echo 'Rollback aceitou histórico não vazio.' >&2; exit 3; fi
grep -qi 'still has shared records' "$temp/rollback.log" || { cat "$temp/rollback.log"; exit 2; }
[ "$(p -At -c "SELECT count(*)>0 FROM auditar_sst.$name")" = t ] || exit 3
# Only these fixtures in this private throwaway cluster may be cleared.
p -c "DELETE FROM auditar_sst.$name" >/dev/null
p -f "$base-rollback.sql" >/dev/null || exit 2
p -f "$base-rollback.sql" >/dev/null || exit 2
[ "$(p -At -c "SELECT to_regclass('auditar_sst.$name') IS NULL AND NOT EXISTS(SELECT 1 FROM pg_proc WHERE proname='$name')")" = t ] || exit 3
echo "$1: checks e rollback aprovados"
