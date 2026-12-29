-- Local test bed for 20261229-r2-primary-companies.sql. Never run outside a throwaway database.
-- Tables are the real definitions (017, 065, 091); access helpers are controlled by settings.
\set ON_ERROR_STOP on
DO $$ BEGIN
 IF NOT EXISTS(SELECT 1 FROM pg_roles WHERE rolname='auditar_sst_api') THEN CREATE ROLE auditar_sst_api NOLOGIN; END IF;
END $$;
CREATE SCHEMA auditar_sst;
CREATE TABLE auditar_sst.identities(id uuid PRIMARY KEY);
CREATE TABLE auditar_sst.companies(id uuid PRIMARY KEY, name text NOT NULL);
CREATE TABLE IF NOT EXISTS auditar_sst.private_media_pilot_v1 (
 company_id uuid NOT NULL REFERENCES auditar_sst.companies(id),
 record_id text NOT NULL CHECK(record_id ~ '^[A-Za-z0-9_-]{1,120}$'),
 kind text NOT NULL CHECK(kind IN ('photo','signature','pdf')),
 asset_id uuid NOT NULL,
 mime text NOT NULL CHECK((kind='pdf' AND mime='application/pdf') OR
  (kind='signature' AND mime IN ('image/png','image/jpeg')) OR
  (kind='photo' AND mime IN ('image/png','image/jpeg','image/webp'))),
 checksum text NOT NULL CHECK(checksum ~ '^[0-9a-f]{64}$'),
 data bytea NOT NULL CHECK(octet_length(data) BETWEEN 1 AND 3145728),
 created_by uuid NOT NULL REFERENCES auditar_sst.identities(id),
 created_at timestamptz NOT NULL DEFAULT now(),
 PRIMARY KEY(company_id,record_id,kind,asset_id),
 CHECK(checksum=encode(sha256(data),'hex'))
);
CREATE TABLE IF NOT EXISTS auditar_sst.ronda_private_media_v1(
 company_id uuid NOT NULL REFERENCES auditar_sst.companies(id),
 record_id text NOT NULL CHECK(record_id ~ '^ronda-[0-9a-f-]{36}$'),
 asset_id uuid NOT NULL,
 mime text NOT NULL CHECK(mime IN ('image/jpeg','image/png')),
 checksum text NOT NULL CHECK(checksum ~ '^[a-f0-9]{64}$'),
 data bytea NOT NULL CHECK(octet_length(data) BETWEEN 4 AND 3145728),
 created_by uuid NOT NULL REFERENCES auditar_sst.identities(id),
 created_at timestamptz NOT NULL DEFAULT now(),
 PRIMARY KEY(company_id,record_id,asset_id),
 CHECK(checksum=encode(sha256(data),'hex'))
);
CREATE TABLE auditar_sst.r2_shadow_receipts_v1 (
 company_id uuid NOT NULL REFERENCES auditar_sst.companies(id),
 object_key text NOT NULL CHECK(length(object_key) BETWEEN 1 AND 600),
 sha256 text NOT NULL CHECK(sha256 ~ '^[0-9a-f]{64}$'),
 size_bytes integer NOT NULL CHECK(size_bytes BETWEEN 1 AND 3145728),
 reserved_by uuid NOT NULL REFERENCES auditar_sst.identities(id),
 reserved_at timestamptz NOT NULL DEFAULT now(),
 verified_by uuid REFERENCES auditar_sst.identities(id),
 verified_at timestamptz,
 CHECK((verified_by IS NULL)=(verified_at IS NULL)),
 PRIMARY KEY(company_id,object_key)
);
CREATE FUNCTION auditar_sst.actor_id() RETURNS uuid LANGUAGE sql STABLE AS
 $$ SELECT nullif(current_setting('test.actor',true),'')::uuid $$;
CREATE FUNCTION auditar_sst.staff_access(a uuid, c uuid) RETURNS boolean LANGUAGE sql STABLE AS
 $$ SELECT a IS NOT NULL AND coalesce(current_setting('test.staff',true),'') IN ('on', c::text) $$;
CREATE FUNCTION auditar_sst.company_role(c uuid) RETURNS text LANGUAGE sql STABLE AS
 $$ SELECT nullif(current_setting('test.role',true),'') $$;
CREATE FUNCTION auditar_sst.private_media_allowed_v1(c uuid, r text) RETURNS boolean LANGUAGE sql STABLE AS
 $$ SELECT coalesce(current_setting('test.media',true),'')='on' $$;
INSERT INTO auditar_sst.identities VALUES
 ('11111111-1111-4111-8111-111111111111'),('22222222-2222-4222-8222-222222222222');
INSERT INTO auditar_sst.companies VALUES
 ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','Blocos (teste local)'),
 ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','Outra empresa (teste local)');
