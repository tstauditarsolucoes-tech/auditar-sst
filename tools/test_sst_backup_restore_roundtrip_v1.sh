#!/usr/bin/env bash
# End-to-end recovery test: entirely disposable local database, no Neon URL.
# Real pg_dump/pg_restore and age, not mocked encryption. Never upload artifacts.
set -euo pipefail
umask 077
tmp="$(mktemp -d)"
name="sst-backup-fixture-$$"
cleanup(){ docker rm -f "$name" >/dev/null 2>&1 || true; rm -rf "$tmp"; }
trap cleanup EXIT
docker run -d --name "$name" --network none -e POSTGRES_HOST_AUTH_METHOD=trust postgres:18 >/dev/null
for i in $(seq 1 60); do
  if docker exec -u postgres "$name" pg_isready -U postgres >/dev/null 2>&1; then break; fi
  sleep 1
done
docker exec -u postgres "$name" pg_isready -U postgres >/dev/null
docker exec -u postgres "$name" createdb sst_source
docker exec -u postgres "$name" createdb sst_recovery
docker exec -i -u postgres "$name" psql -X -v ON_ERROR_STOP=1 -d sst_source >/dev/null <<'SQL'
CREATE SCHEMA auditar_sst;
CREATE TABLE auditar_sst.qa_company(id uuid PRIMARY KEY,name text NOT NULL);
CREATE TABLE auditar_sst.qa_record(id uuid PRIMARY KEY,company_id uuid NOT NULL REFERENCES auditar_sst.qa_company(id),data jsonb NOT NULL);
CREATE TABLE auditar_sst.qa_photo(id uuid PRIMARY KEY,record_id uuid NOT NULL REFERENCES auditar_sst.qa_record(id),data bytea NOT NULL,checksum text NOT NULL CHECK(checksum=encode(sha256(data),'hex')));
ALTER TABLE auditar_sst.qa_company ENABLE ROW LEVEL SECURITY;
ALTER TABLE auditar_sst.qa_record ENABLE ROW LEVEL SECURITY;
ALTER TABLE auditar_sst.qa_photo ENABLE ROW LEVEL SECURITY;
INSERT INTO auditar_sst.qa_company VALUES('aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa','Synthetic QA');
INSERT INTO auditar_sst.qa_record VALUES('bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb','aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa','{"status":"Média","roundType":"RONDA_EXPRESSA"}');
INSERT INTO auditar_sst.qa_photo SELECT 'cccccccc-cccc-4ccc-8ccc-cccccccccccc','bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb',b,encode(sha256(b),'hex') FROM (SELECT decode('ffd8ff0102ffd9','hex') b) x;
SQL
age-keygen -o "$tmp/identity" 2>/dev/null
recipient="$(age-keygen -y "$tmp/identity")"
docker exec -u postgres "$name" pg_dump --format=custom --schema=auditar_sst --no-password sst_source | age -r "$recipient" > "$tmp/sst.dump.age"
test -s "$tmp/sst.dump.age"
(cd "$tmp" && sha256sum sst.dump.age > manifest.sha256 && sha256sum -c manifest.sha256)
# Verify authenticity and archive structure before actual restore.
age -d -i "$tmp/identity" "$tmp/sst.dump.age" | docker exec -i -u postgres "$name" pg_restore --list > "$tmp/list"
grep -q 'TABLE auditar_sst qa_photo' "$tmp/list"
age -d -i "$tmp/identity" "$tmp/sst.dump.age" | docker exec -i -u postgres "$name" pg_restore --exit-on-error --single-transaction --no-owner --dbname=sst_recovery
check() {
  docker exec -u postgres "$name" psql -X -v ON_ERROR_STOP=1 -At -d "$1" -c "SELECT jsonb_build_object('company',(SELECT jsonb_agg(to_jsonb(c)) FROM auditar_sst.qa_company c),'records',(SELECT jsonb_agg(to_jsonb(r)) FROM auditar_sst.qa_record r),'photos',(SELECT jsonb_agg(to_jsonb(p)) FROM auditar_sst.qa_photo p),'rls',(SELECT count(*) FROM pg_tables WHERE schemaname='auditar_sst' AND rowsecurity))";
}
test "$(check sst_source)" = "$(check sst_recovery)"
# Truncated encrypted archives must not be accepted.
head -c 128 "$tmp/sst.dump.age" > "$tmp/truncated.age"
if age -d -i "$tmp/identity" "$tmp/truncated.age" >/dev/null 2>&1; then
  echo 'Corrupt ciphertext accepted' >&2; exit 1
fi
echo 'SST_ENCRYPTED_RECOVERY_QA_OK'
