#!/usr/bin/env python3
"""Generate the R2 primary promotion by authorized company from the QA migration.

Writes, in central_neon/migrations:
  20261229-r2-primary-companies.sql            promotion; works without 20261228 (production)
                                               and with it (homologation); re-applying changes nothing
  20261229-r2-primary-companies-rollback.sql   production return to the state before 20261228
  20261229-r2-primary-companies-qa-rollback.sql homologation return to 20261228 (QA fixture only)

Everything that is not new is copied byte for byte from 20261228-r2-primary-internal.sql and its
rollback, so the promotion cannot drift from what homologation already ran.
Usage: python3 tools/r2_primary_companies_v1/build.py [--check]
"""
import hashlib, pathlib, re, sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
MIG = ROOT / 'central_neon' / 'migrations'
SRC = (MIG / '20261228-r2-primary-internal.sql').read_text(encoding='utf-8')
RB = (MIG / '20261228-r2-primary-internal-rollback.sql').read_text(encoding='utf-8')
FIXTURE_ID = 'edc46cd9-3b25-4b80-9a01-21218d7def89'
FIXTURE_NAME = 'QA FICTÍCIA B — NÃO OPERACIONAL'
SIG_A = 'auditar_sst.r2_primary_internal_v1(uuid,text,text,uuid,text,text,integer,text)'
SIG_B = 'auditar_sst.r2_primary_internal_restore_v1(uuid,text,text,uuid,bytea)'
SIG_E = 'auditar_sst.r2_primary_enabled_v1(uuid)'


def one(text, old, new):
    if text.count(old) != 1:
        raise SystemExit('expected exactly one occurrence of: ' + old[:90])
    return text.replace(old, new)


def between(text, start, end):
    i = text.index(start)
    j = text.index(end, i)
    return text[i:j]


def body(statement):
    found = re.findall(r'AS \$function\$(.*?)\$function\$', statement, re.S)
    if len(found) != 1:
        raise SystemExit('expected one function body')
    return found[0]


def md5(statement):
    return hashlib.md5(body(statement).encode('utf-8')).hexdigest()


def statements(tail):
    parts = [p for p in re.split(r'(?m)^(?=CREATE OR REPLACE FUNCTION )', tail) if p.strip()]
    for p in parts:
        if not p.startswith('CREATE OR REPLACE FUNCTION auditar_sst.'):
            raise SystemExit('unexpected statement in copied functions')
    return parts


def name(statement):
    return re.match(r'CREATE OR REPLACE FUNCTION auditar_sst\.([a-z0-9_]+)\(', statement).group(1)


# Pieces copied from 20261228.
alter_0228 = between(SRC, 'ALTER TABLE auditar_sst.private_media_pilot_v1\n', '\n\nCREATE FUNCTION auditar_sst.r2_primary_internal_v1') + '\n'
fn_a_0228 = between(SRC, 'CREATE FUNCTION auditar_sst.r2_primary_internal_v1', 'REVOKE ALL ON FUNCTION auditar_sst.r2_primary_internal_v1')
fn_b_0228 = between(SRC, 'CREATE FUNCTION auditar_sst.r2_primary_internal_restore_v1', 'REVOKE ALL ON FUNCTION auditar_sst.r2_primary_internal_restore_v1')
tail_0228 = between(SRC, 'CREATE OR REPLACE FUNCTION auditar_sst.private_media_put_v1', '\nCOMMIT;')
tail_pre = between(RB, 'CREATE OR REPLACE FUNCTION auditar_sst.private_media_put_v1', 'DROP FUNCTION auditar_sst.r2_primary_internal_v1')
alter_back = between(RB, 'ALTER TABLE auditar_sst.private_media_pilot_v1 DROP CONSTRAINT', '\nCOMMIT;') + '\n'
copied = statements(tail_0228)
previous = statements(tail_pre)
if [name(s) for s in copied] != [name(s) for s in previous] or len(copied) != 8:
    raise SystemExit('the copied functions changed; review the promotion')

# New bodies: the 20261228 text with the fixture replaced by the authorized-company list.
fn_a = fn_a_0228
fn_a = one(fn_a, 'CREATE FUNCTION auditar_sst.r2_primary_internal_v1', 'CREATE OR REPLACE FUNCTION auditar_sst.r2_primary_internal_v1')
fn_a = one(fn_a, ' key_ text; used bigint; total bigint; company_total bigint; created boolean:=false;',
           ' key_ text; used bigint; total bigint; company_total bigint; quota bigint; cap bigint; created boolean:=false;')
fn_a = one(fn_a,
           " IF c IS DISTINCT FROM '" + FIXTURE_ID + "'::uuid OR a IS NULL\n"
           " OR NOT coalesce(auditar_sst.staff_access(a,c),false) OR NOT coalesce(auditar_sst.private_media_allowed_v1(c,r),false)\n"
           " OR NOT EXISTS(SELECT 1 FROM auditar_sst.companies WHERE id=c AND name='" + FIXTURE_NAME + "')\n",
           " IF a IS NULL\n"
           " OR NOT coalesce(auditar_sst.staff_access(a,c),false) OR NOT coalesce(auditar_sst.private_media_allowed_v1(c,r),false)\n")
fn_a = one(fn_a,
           " -- Serialize R2 reservations globally, then the existing company quota.\n"
           " PERFORM pg_advisory_xact_lock(20761209,91);\n"
           " PERFORM 1 FROM auditar_sst.companies WHERE id=c AND name='" + FIXTURE_NAME + "' FOR UPDATE;\n",
           " -- Serialize R2 reservations globally, then the company, then its authorization.\n"
           " PERFORM pg_advisory_xact_lock(20761209,91);\n"
           " PERFORM 1 FROM auditar_sst.companies WHERE id=c FOR UPDATE;\n")
fn_a = one(fn_a,
           "  IF mode<>'reserve' THEN RAISE EXCEPTION 'reservation required' USING ERRCODE='23514'; END IF;\n",
           "  IF mode<>'reserve' THEN RAISE EXCEPTION 'reservation required' USING ERRCODE='23514'; END IF;\n"
           "  -- Only an authorized company creates a new R2-only asset, within its quota and the total.\n"
           "  SELECT quota_bytes INTO quota FROM auditar_sst.r2_primary_companies_v1 WHERE company_id=c FOR SHARE;\n"
           "  IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;\n"
           "  SELECT total_quota_bytes INTO cap FROM auditar_sst.r2_primary_settings_v1 WHERE singleton;\n"
           "  IF NOT FOUND THEN RAISE EXCEPTION 'media quota reached' USING ERRCODE='54000'; END IF;\n")
fn_a = one(fn_a, '  IF used+n>31457280 OR total+n>536870912 OR company_total+n>31457280 THEN',
           '  IF used+n>quota OR total+n>cap OR company_total+n>quota THEN')
fn_b = fn_b_0228
fn_b = one(fn_b, 'CREATE FUNCTION auditar_sst.r2_primary_internal_restore_v1', 'CREATE OR REPLACE FUNCTION auditar_sst.r2_primary_internal_restore_v1')
fn_b = one(fn_b,
           " IF c IS DISTINCT FROM '" + FIXTURE_ID + "'::uuid OR a IS NULL\n",
           " IF a IS NULL\n")
fn_b = one(fn_b,
           " PERFORM 1 FROM auditar_sst.companies WHERE id=c AND name='" + FIXTURE_NAME + "' FOR UPDATE;\n",
           " PERFORM 1 FROM auditar_sst.companies WHERE id=c FOR UPDATE;\n")
for text in (fn_a, fn_b):
    if FIXTURE_ID in text or 'FICTÍCIA' in text:
        raise SystemExit('fixture left in a promoted function')

fn_e = ("CREATE OR REPLACE FUNCTION " + SIG_E.replace('(uuid)', '(c uuid)') + "\n"
        "RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog', 'auditar_sst' AS $function$\n"
        " SELECT coalesce(auditar_sst.staff_access(auditar_sst.actor_id(),c),false)\n"
        "  AND EXISTS(SELECT 1 FROM auditar_sst.r2_primary_companies_v1 WHERE company_id=c)\n"
        "$function$;\n")


def grants(sig):
    return ('REVOKE ALL ON FUNCTION ' + sig + ' FROM PUBLIC;\n'
            'GRANT EXECUTE ON FUNCTION ' + sig + ' TO auditar_sst_api;\n')


MD5 = {
    'a_0228': md5(fn_a_0228), 'b_0228': md5(fn_b_0228),
    'a_new': md5(fn_a), 'b_new': md5(fn_b), 'e_new': md5(fn_e),
}
COPIED_MD5 = [(name(s), md5(s)) for s in copied]
PREVIOUS_MD5 = [(name(s), md5(s)) for s in previous]


def values(pairs):
    return ',\n  '.join("('" + n + "','" + h + "')" for n, h in pairs)


COLUMN = ("EXISTS(SELECT 1 FROM pg_attribute WHERE attrelid='auditar_sst.private_media_pilot_v1'::regclass"
          " AND attname='r2_size_bytes' AND NOT attisdropped)")


def execute_block(parts):
    out = []
    for i, statement in enumerate(parts, 1):
        tag = '$r2copy' + str(i) + '$'
        text = statement.rstrip()
        if text.endswith(';'):
            text = text[:-1].rstrip()
        if tag in text:
            raise SystemExit('quote tag clash')
        out.append('  EXECUTE ' + tag + text + tag + ';\n')
    return ''.join(out)


promotion = (
    "BEGIN;\n\n"
    "-- Promotion of the R2 primary candidate (20261228) by authorized company.\n"
    "-- Production: run in place of 20261228-r2-primary-internal.sql, in the same position of the order.\n"
    "-- Homologation: run after it. The QA fixture keeps its current 30 MiB quota.\n"
    "-- With an empty company list nothing changes for anyone; companies and the total quota are\n"
    "-- set later, only by the owner role, in an authorized step.\n"
    "DO $guard$\n"
    "DECLARE a text; b text;\n"
    "BEGIN\n"
    " SELECT md5(prosrc) INTO a FROM pg_proc WHERE oid=to_regprocedure('" + SIG_A + "');\n"
    " SELECT md5(prosrc) INTO b FROM pg_proc WHERE oid=to_regprocedure('" + SIG_B + "');\n"
    " IF NOT " + COLUMN + " THEN\n"
    "  IF a IS NOT NULL OR b IS NOT NULL THEN RAISE EXCEPTION 'unexpected R2 primary state' USING ERRCODE='55000'; END IF;\n"
    " ELSIF a IS NULL OR b IS NULL OR a NOT IN ('" + MD5['a_0228'] + "','" + MD5['a_new'] + "')\n"
    "  OR b NOT IN ('" + MD5['b_0228'] + "','" + MD5['b_new'] + "') THEN\n"
    "  RAISE EXCEPTION 'unexpected R2 primary state' USING ERRCODE='55000';\n"
    " END IF;\n"
    "END $guard$;\n\n"
    "-- Without 20261228 (production): the same storage change and the same eight functions, unchanged.\n"
    "-- With it (homologation): nothing here runs, so later redefinitions are kept.\n"
    "DO $without_20261228$\n"
    "BEGIN\n"
    " IF NOT " + COLUMN + " THEN\n"
    "  " + alter_0228.replace('\n', '\n  ').rstrip() + "\n"
    + execute_block(copied) +
    " END IF;\n"
    "END $without_20261228$;\n\n"
    "CREATE TABLE IF NOT EXISTS auditar_sst.r2_primary_companies_v1(\n"
    " company_id uuid PRIMARY KEY REFERENCES auditar_sst.companies(id),\n"
    " quota_bytes bigint NOT NULL CHECK(quota_bytes BETWEEN 1048576 AND 1073741824),\n"
    " enabled_at timestamptz NOT NULL DEFAULT now(),\n"
    " enabled_by text NOT NULL DEFAULT current_user,\n"
    " note text CHECK(note IS NULL OR char_length(note) BETWEEN 1 AND 200)\n"
    ");\n"
    "CREATE TABLE IF NOT EXISTS auditar_sst.r2_primary_settings_v1(\n"
    " singleton boolean PRIMARY KEY DEFAULT true CHECK(singleton),\n"
    " total_quota_bytes bigint NOT NULL CHECK(total_quota_bytes BETWEEN 1048576 AND 9663676416)\n"
    ");\n"
    "REVOKE ALL ON TABLE auditar_sst.r2_primary_companies_v1, auditar_sst.r2_primary_settings_v1 FROM PUBLIC, auditar_sst_api;\n"
    "-- Only the owner's functions read them; row security blocks any grant made by mistake.\n"
    "ALTER TABLE auditar_sst.r2_primary_companies_v1 ENABLE ROW LEVEL SECURITY;\n"
    "ALTER TABLE auditar_sst.r2_primary_settings_v1 ENABLE ROW LEVEL SECURITY;\n"
    "INSERT INTO auditar_sst.r2_primary_settings_v1(singleton,total_quota_bytes) VALUES(true,536870912)\n"
    " ON CONFLICT (singleton) DO NOTHING;\n"
    "INSERT INTO auditar_sst.r2_primary_companies_v1(company_id,quota_bytes,note)\n"
    " SELECT id,31457280,'QA: empresa fictícia B' FROM auditar_sst.companies\n"
    " WHERE id='" + FIXTURE_ID + "' AND name='" + FIXTURE_NAME + "'\n"
    " ON CONFLICT (company_id) DO NOTHING;\n\n"
    + fn_a + grants(SIG_A) +
    "-- Rehydrate a row after independently retrieving the exact R2 object. Works for a company that\n"
    "-- left the list, because it is the way back. Does not remove the R2 receipt or change links.\n"
    + fn_b + grants(SIG_B) +
    "-- Lets the server choose the R2 primary path for a company it can already access.\n"
    + fn_e + grants(SIG_E) +
    "COMMIT;\n"
)

rollback = (
    "-- Production return of 20261229-r2-primary-companies.sql to the state before 20261228.\n"
    "-- Run only after: SST_R2_PRIMARY_COMPANIES off; every company removed from the list; every\n"
    "-- R2-only row restored with r2_primary_internal_restore_v1; later migrations that redefine\n"
    "-- these functions returned first. Never removes R2 objects or receipts.\n"
    "BEGIN;\n"
    "LOCK TABLE auditar_sst.private_media_pilot_v1 IN ACCESS EXCLUSIVE MODE;\n"
    "DO $guard$ BEGIN\n"
    " IF EXISTS(SELECT 1 FROM auditar_sst.r2_primary_companies_v1)\n"
    " THEN RAISE EXCEPTION 'remove every company from r2_primary_companies_v1 first' USING ERRCODE='23514'; END IF;\n"
    " IF EXISTS(SELECT 1 FROM auditar_sst.private_media_pilot_v1 WHERE data IS NULL OR r2_size_bytes IS NOT NULL)\n"
    " THEN RAISE EXCEPTION 'rehydrate all candidate rows before rollback' USING ERRCODE='23514'; END IF;\n"
    " IF (SELECT count(*) FROM pg_proc p JOIN pg_namespace s ON s.oid=p.pronamespace\n"
    "  WHERE s.nspname='auditar_sst' AND (p.proname,md5(p.prosrc)) IN (VALUES\n  " + values(COPIED_MD5) + "))<>8\n"
    " THEN RAISE EXCEPTION 'return later migrations of the media functions first' USING ERRCODE='55000'; END IF;\n"
    "END $guard$;\n"
    + tail_pre +
    "DROP FUNCTION " + SIG_E + ";\n"
    "DROP FUNCTION " + SIG_A + ";\n"
    "DROP FUNCTION " + SIG_B + ";\n"
    + alter_back +
    "DROP TABLE auditar_sst.r2_primary_settings_v1;\n"
    "DROP TABLE auditar_sst.r2_primary_companies_v1;\n"
    "COMMIT;\n"
)

qa_rollback = (
    "-- Homologation return of 20261229-r2-primary-companies.sql to 20261228 (QA fixture only).\n"
    "-- R2-only rows of the QA fixture stay valid under 20261228.\n"
    "BEGIN;\n"
    "DO $guard$ BEGIN\n"
    " IF NOT EXISTS(SELECT 1 FROM auditar_sst.companies WHERE id='" + FIXTURE_ID + "' AND name='" + FIXTURE_NAME + "')\n"
    " THEN RAISE EXCEPTION 'isolated QA fixture required' USING ERRCODE='42501'; END IF;\n"
    " IF EXISTS(SELECT 1 FROM auditar_sst.private_media_pilot_v1 WHERE data IS NULL AND company_id<>'" + FIXTURE_ID + "')\n"
    " THEN RAISE EXCEPTION 'rehydrate rows of other companies first' USING ERRCODE='23514'; END IF;\n"
    " IF (SELECT md5(prosrc) FROM pg_proc WHERE oid=to_regprocedure('" + SIG_A + "')) IS DISTINCT FROM '" + MD5['a_new'] + "'\n"
    " OR (SELECT md5(prosrc) FROM pg_proc WHERE oid=to_regprocedure('" + SIG_B + "')) IS DISTINCT FROM '" + MD5['b_new'] + "'\n"
    " THEN RAISE EXCEPTION 'unexpected R2 primary state' USING ERRCODE='55000'; END IF;\n"
    "END $guard$;\n"
    + fn_a_0228.replace('CREATE FUNCTION', 'CREATE OR REPLACE FUNCTION', 1) + grants(SIG_A)
    + fn_b_0228.replace('CREATE FUNCTION', 'CREATE OR REPLACE FUNCTION', 1) + grants(SIG_B) +
    "DROP FUNCTION " + SIG_E + ";\n"
    "DROP TABLE auditar_sst.r2_primary_settings_v1;\n"
    "DROP TABLE auditar_sst.r2_primary_companies_v1;\n"
    "COMMIT;\n"
)

OUT = {
    '20261229-r2-primary-companies.sql': promotion,
    '20261229-r2-primary-companies-rollback.sql': rollback,
    '20261229-r2-primary-companies-qa-rollback.sql': qa_rollback,
}
if '--check' in sys.argv:
    stale = [n for n, t in OUT.items() if not (MIG / n).exists() or (MIG / n).read_text(encoding='utf-8') != t]
    if stale:
        raise SystemExit('generated files out of date: ' + ', '.join(stale))
else:
    for n, t in OUT.items():
        (MIG / n).write_text(t, encoding='utf-8')
for k, v in MD5.items():
    print(k, v)
for n, h in COPIED_MD5:
    print('copied', n, h)
for n, h in PREVIOUS_MD5:
    print('previous', n, h)
