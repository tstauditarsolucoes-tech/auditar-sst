-- Execute ONLY in a disposable PostgreSQL 16 database.
\ir ../group_manual_v1/stub.sql
CREATE TABLE auditar_sst.inspections(
 company_id uuid NOT NULL REFERENCES auditar_sst.companies(id),id uuid PRIMARY KEY,
 legacy_id text,title text,status text NOT NULL,inspected_at timestamptz NOT NULL);
CREATE TABLE auditar_sst.private_media_pilot_v1(
 company_id uuid,record_id text,kind text,asset_id uuid,mime text,checksum text,data bytea,r2_size_bytes integer,
 PRIMARY KEY(company_id,record_id,kind,asset_id));
CREATE TABLE auditar_sst.portal_media_links_v1(
 company_id uuid,inspection_id uuid,record_id text,kind text,asset_id uuid,
 PRIMARY KEY(company_id,inspection_id,kind,asset_id));
CREATE TABLE auditar_sst.r2_shadow_receipts_v1(
 company_id uuid,object_key text,sha256 text,size_bytes integer,verified_at timestamptz,
 PRIMARY KEY(company_id,object_key));
GRANT USAGE ON SCHEMA auditar_sst TO auditar_sst_api;
INSERT INTO auditar_sst.inspections VALUES
 ('11111111-1111-4111-8111-111111111111','01000000-0000-4000-8000-000000000001','qa-published','Vistoria fictícia','published',now()),
 ('11111111-1111-4111-8111-111111111111','01000000-0000-4000-8000-000000000002','qa-draft','Rascunho fictício','draft',now()),
 ('22222222-2222-4222-8222-222222222222','01000000-0000-4000-8000-000000000003','qa-other','Outra empresa','published',now());
-- PDF and photo: valid, no share, no verification, receipt mismatch, inline checksum mismatch, draft and other company.
WITH f(company_id,record_id,kind,asset_id,mime,bytes,inline_bad) AS (
 VALUES
 ('11111111-1111-4111-8111-111111111111'::uuid,'qa-published','pdf','02000000-0000-4000-8000-000000000001'::uuid,'application/pdf',convert_to('%PDF-1.4 synthetic data','UTF8'),false),
 ('11111111-1111-4111-8111-111111111111','qa-published','photo','02000000-0000-4000-8000-000000000002','image/jpeg',decode('ffd8ffe00102030405060708090a0b0cffd9','hex'),false),
 ('11111111-1111-4111-8111-111111111111','qa-published','pdf','02000000-0000-4000-8000-000000000003','application/pdf',convert_to('%PDF-1.4 unshared file','UTF8'),false),
 ('11111111-1111-4111-8111-111111111111','qa-published','pdf','02000000-0000-4000-8000-000000000004','application/pdf',convert_to('%PDF-1.4 unverified file','UTF8'),false),
 ('11111111-1111-4111-8111-111111111111','qa-published','pdf','02000000-0000-4000-8000-000000000005','application/pdf',convert_to('%PDF-1.4 mismatched receipt','UTF8'),false),
 ('11111111-1111-4111-8111-111111111111','qa-published','pdf','02000000-0000-4000-8000-000000000006','application/pdf',convert_to('%PDF-1.4 bad inline checksum','UTF8'),true),
 ('11111111-1111-4111-8111-111111111111','qa-draft','pdf','02000000-0000-4000-8000-000000000007','application/pdf',convert_to('%PDF-1.4 draft file','UTF8'),false),
 ('22222222-2222-4222-8222-222222222222','qa-other','pdf','02000000-0000-4000-8000-000000000008','application/pdf',convert_to('%PDF-1.4 other company','UTF8'),false)
)
INSERT INTO auditar_sst.private_media_pilot_v1
 SELECT company_id,record_id,kind,asset_id,mime,encode(sha256(bytes),'hex'),CASE WHEN inline_bad THEN convert_to('Different existing bytes','UTF8') END,octet_length(bytes) FROM f;
INSERT INTO auditar_sst.portal_media_links_v1
 SELECT z.company_id,z.id,p.record_id,p.kind,p.asset_id FROM auditar_sst.inspections z JOIN auditar_sst.private_media_pilot_v1 p ON p.company_id=z.company_id AND p.record_id=z.legacy_id
 WHERE p.asset_id<>'02000000-0000-4000-8000-000000000003';
INSERT INTO auditar_sst.r2_shadow_receipts_v1
 SELECT company_id,'companies/'||company_id||'/inspections/'||record_id||'/'||kind||'/'||asset_id||'/'||checksum,
  CASE WHEN asset_id='02000000-0000-4000-8000-000000000005' THEN repeat('0',64) ELSE checksum END,
  r2_size_bytes,CASE WHEN asset_id<>'02000000-0000-4000-8000-000000000004' THEN now() END
 FROM auditar_sst.private_media_pilot_v1;
