-- QA-only original group records and private manual file manifests.
-- The application verifies R2 bytes before recording a receipt. No bytea,
-- public URL, object listing, or anonymous download. Explicitly preserve old
-- company/unit identity even when the business directory is relinked.
BEGIN;
CREATE TABLE IF NOT EXISTS auditar_sst.original_group_manual_records_v1(
 id uuid PRIMARY KEY,
 group_id uuid NOT NULL REFERENCES auditar_sst.business_groups(id),
 unit_id uuid NOT NULL REFERENCES auditar_sst.business_units(id),
 scope_company_id uuid REFERENCES auditar_sst.companies(id),
 scope_cnpj text NOT NULL CHECK(scope_cnpj ~ '^[0-9]{14}$'),
 kind text NOT NULL CHECK(kind IN ('visit','action')),
 payload jsonb NOT NULL CHECK(jsonb_typeof(payload)='object'),
 status text NOT NULL CHECK(status IN ('draft','published','em_aberto','aguardando_verificacao','concluida')),
 evidence_status text NOT NULL DEFAULT '' CHECK(evidence_status IN ('','pending','approved','rejected')),
 current_media_id uuid,
 created_by uuid NOT NULL REFERENCES auditar_sst.identities(id),
 created_at timestamptz NOT NULL DEFAULT now(),
 published_at timestamptz,
 reviewed_at timestamptz,
 reviewed_by uuid REFERENCES auditar_sst.identities(id),
 CONSTRAINT original_group_manual_record_state CHECK(
  (kind='visit' AND status IN ('draft','published') AND evidence_status='' AND (status='published')=(published_at IS NOT NULL))
  OR (kind='action' AND status IN ('em_aberto','aguardando_verificacao','concluida') AND published_at IS NULL
      AND (status='aguardando_verificacao')=(evidence_status='pending') AND (status='concluida')=(evidence_status='approved'))),
 UNIQUE(id,group_id,unit_id)
);
CREATE TABLE IF NOT EXISTS auditar_sst.original_group_manual_media_v1(
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 record_id uuid NOT NULL,
 group_id uuid NOT NULL,
 unit_id uuid NOT NULL,
 kind text NOT NULL CHECK(kind IN ('report','evidence')),
 filename text NOT NULL CHECK(length(filename) BETWEEN 1 AND 160),
 mime text NOT NULL CHECK(mime IN ('application/pdf','image/jpeg')),
 size_bytes integer NOT NULL CHECK(size_bytes BETWEEN 16 AND 2097152),
 sha256 text NOT NULL CHECK(sha256 ~ '^[0-9a-f]{64}$'),
 object_key text NOT NULL UNIQUE,
 reserved_by uuid NOT NULL REFERENCES auditar_sst.identities(id),
 reserved_at timestamptz NOT NULL DEFAULT now(),
 verified_at timestamptz,
 review_status text CHECK(review_status IN ('approved','rejected')),
 reviewed_by uuid REFERENCES auditar_sst.identities(id),
 reviewed_at timestamptz,
 FOREIGN KEY(record_id,group_id,unit_id) REFERENCES auditar_sst.original_group_manual_records_v1(id,group_id,unit_id),
 UNIQUE(record_id,sha256),
 UNIQUE(record_id,id),
 CHECK((kind='report' AND mime='application/pdf') OR (kind='evidence' AND mime='image/jpeg' AND size_bytes<=500000))
);
DO $$ BEGIN
 IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='auditar_sst.original_group_manual_records_v1'::regclass AND conname='original_group_manual_current_media_fk') THEN
  ALTER TABLE auditar_sst.original_group_manual_records_v1 ADD CONSTRAINT original_group_manual_current_media_fk
   FOREIGN KEY(id,current_media_id) REFERENCES auditar_sst.original_group_manual_media_v1(record_id,id);
 END IF;
END $$;
CREATE INDEX IF NOT EXISTS original_group_manual_records_scope_v1 ON auditar_sst.original_group_manual_records_v1(group_id,unit_id,created_at DESC);
CREATE INDEX IF NOT EXISTS original_group_manual_media_scope_v1 ON auditar_sst.original_group_manual_media_v1(group_id,record_id);
REVOKE ALL ON auditar_sst.original_group_manual_records_v1,auditar_sst.original_group_manual_media_v1 FROM PUBLIC,auditar_sst_api;

CREATE OR REPLACE FUNCTION auditar_sst.original_group_manual_v1(p_mode text,p jsonb)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog','auditar_sst'
AS $function$
DECLARE
 a uuid; profile jsonb; u auditar_sst.business_units%ROWTYPE;
 r auditar_sst.original_group_manual_records_v1%ROWTYPE;
 m auditar_sst.original_group_manual_media_v1%ROWTYPE;
 unit_id_ uuid; id_ uuid; media_id_ uuid; kind_ text; content jsonb; cat jsonb;
 key_ text; mime_ text; hash_ text; filename_ text; size_ integer;
 visits jsonb; actions jsonb; verdict text; k text; lim integer; date_ date;
 uuid_re constant text:='^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$';
BEGIN
 a:=auditar_sst.require_global_admin();
 profile:=auditar_sst.panel_session_v1();
 IF a IS NULL OR profile->>'ok' IS DISTINCT FROM 'true' OR profile->>'role' IS DISTINCT FROM 'admin'
   OR profile->>'globalAdmin' IS DISTINCT FROM 'true' THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF p_mode IS NULL OR p_mode NOT IN ('list','save_visit','save_action','reserve','verify','metadata','publish_metadata','publish','review')
    OR jsonb_typeof(p) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'invalid manual record' USING ERRCODE='22023'; END IF;
 IF p_mode='list' THEN
  IF p<>'{}'::jsonb THEN RAISE EXCEPTION 'invalid manual record' USING ERRCODE='22023'; END IF;
  cat:=auditar_sst.original_visible_catalog_v1(NULL,false);
  IF cat->>'ok' IS DISTINCT FROM 'true' OR jsonb_typeof(cat->'companies') IS DISTINCT FROM 'array' THEN RAISE EXCEPTION 'catalog unavailable' USING ERRCODE='P0002'; END IF;
  WITH visible AS (
   SELECT rec.*,mf.verified_at IS NOT NULL AS has_file
   FROM auditar_sst.original_group_manual_records_v1 rec
   JOIN auditar_sst.business_units bu ON bu.id=rec.unit_id AND bu.group_id=rec.group_id AND bu.active AND bu.cnpj=rec.scope_cnpj AND bu.company_id IS NOT DISTINCT FROM rec.scope_company_id
   JOIN auditar_sst.business_groups bg ON bg.id=rec.group_id AND bg.active
   LEFT JOIN auditar_sst.original_group_manual_media_v1 mf ON mf.record_id=rec.id AND mf.id=rec.current_media_id
   WHERE bu.company_id IS NULL OR EXISTS(SELECT 1 FROM jsonb_array_elements(cat->'companies') c WHERE c->>'id'=bu.company_id::text)
  )
  SELECT coalesce(jsonb_agg(payload||jsonb_build_object('id',id,'unitId',unit_id,'groupId',group_id,'status',status,'publishedAt',published_at,'hasPdf',has_file,'pdfRevision',CASE WHEN has_file THEN current_media_id ELSE NULL END) ORDER BY created_at DESC,id) FILTER(WHERE kind='visit'),'[]'::jsonb),
   coalesce(jsonb_agg(payload||jsonb_build_object('id',id,'unitId',unit_id,'groupId',group_id,'status',status,'evidenceStatus',evidence_status,'hasPhoto',has_file,'evidenceRevision',CASE WHEN has_file THEN current_media_id ELSE NULL END) ORDER BY created_at DESC,id) FILTER(WHERE kind='action'),'[]'::jsonb)
  INTO visits,actions FROM visible;
  RETURN jsonb_build_object('ok',true,'visits',visits,'actions',actions);
 END IF;

 -- For an operation, the supplied unit MUST match the persisted record. A
 -- UUID belonging to a different unit never authorizes a file by itself.
 IF jsonb_typeof(p->'unitId') IS DISTINCT FROM 'string' OR (p->>'unitId') !~ uuid_re
    OR jsonb_typeof(p->'id') IS DISTINCT FROM 'string' OR (p->>'id') !~ uuid_re
 THEN RAISE EXCEPTION 'invalid manual record' USING ERRCODE='22023'; END IF;
 unit_id_:=(p->>'unitId')::uuid; id_:=(p->>'id')::uuid;
 SELECT * INTO u FROM auditar_sst.business_units x WHERE x.id=unit_id_ AND x.active;
 IF NOT FOUND OR NOT EXISTS(SELECT 1 FROM auditar_sst.business_groups g WHERE g.id=u.group_id AND g.active) THEN
  RAISE EXCEPTION 'unit unavailable' USING ERRCODE='P0002';
 END IF;
 IF u.company_id IS NOT NULL THEN
  cat:=auditar_sst.original_visible_catalog_v1(u.company_id,false);
  IF cat->>'ok' IS DISTINCT FROM 'true' OR cat->'company'->>'id' IS DISTINCT FROM u.company_id::text THEN RAISE EXCEPTION 'unit unavailable' USING ERRCODE='P0002'; END IF;
 END IF;
 -- Serialize mutations against directory and quota changes. Reads remain
 -- compatible with READ ONLY; uploads reserve before touching the object store.
 IF p_mode NOT IN ('metadata','publish_metadata') THEN
  PERFORM pg_advisory_xact_lock(hashtextextended('auditar_sst.original_group_manual_v1',0));
  SELECT * INTO u FROM auditar_sst.business_units x WHERE x.id=unit_id_ AND x.active FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'unit unavailable' USING ERRCODE='P0002'; END IF;
  PERFORM 1 FROM auditar_sst.business_groups g WHERE g.id=u.group_id AND g.active FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'unit unavailable' USING ERRCODE='P0002'; END IF;
  IF u.company_id IS NOT NULL THEN
   cat:=auditar_sst.original_visible_catalog_v1(u.company_id,false);
   IF cat->>'ok' IS DISTINCT FROM 'true' OR cat->'company'->>'id' IS DISTINCT FROM u.company_id::text THEN RAISE EXCEPTION 'unit unavailable' USING ERRCODE='P0002'; END IF;
  END IF;
 END IF;
 SELECT * INTO r FROM auditar_sst.original_group_manual_records_v1 t WHERE t.id=id_ AND t.unit_id=u.id AND t.group_id=u.group_id AND t.scope_cnpj=u.cnpj AND t.scope_company_id IS NOT DISTINCT FROM u.company_id;
 IF p_mode IN ('save_visit','save_action') THEN
  kind_:=CASE WHEN p_mode='save_visit' THEN 'visit' ELSE 'action' END;
  content:=p-ARRAY['id','unitId'];
  IF kind_='visit' THEN
   IF NOT (content ?& ARRAY['date','type','technician','summary']) OR (SELECT count(*) FROM jsonb_object_keys(content))<>4 THEN RAISE EXCEPTION 'invalid manual record' USING ERRCODE='22023'; END IF;
  ELSE
   IF NOT (content ?& ARRAY['title','description','recommendation','normative','priority','responsible','due']) OR (SELECT count(*) FROM jsonb_object_keys(content))<>7 THEN RAISE EXCEPTION 'invalid manual record' USING ERRCODE='22023'; END IF;
  END IF;
  IF EXISTS(SELECT 1 FROM jsonb_each(content) v WHERE jsonb_typeof(v.value)<>'string') THEN RAISE EXCEPTION 'invalid manual record' USING ERRCODE='22023'; END IF;
  FOR k IN SELECT jsonb_object_keys(content) LOOP
   lim:=CASE k WHEN 'summary' THEN 1500 WHEN 'description' THEN 1000 WHEN 'recommendation' THEN 1000 WHEN 'type' THEN 120 WHEN 'title' THEN 200 WHEN 'technician' THEN 150 WHEN 'responsible' THEN 150 WHEN 'normative' THEN 160 WHEN 'priority' THEN 10 ELSE 10 END;
   IF length(content->>k)>lim OR (content->>k) ~ '[[:cntrl:]]' AND k NOT IN ('summary','description','recommendation') THEN RAISE EXCEPTION 'invalid manual record' USING ERRCODE='22023'; END IF;
  END LOOP;
  IF (kind_='visit' AND (btrim(content->>'type')='' OR content->>'date'=''))
   OR (kind_='action' AND (btrim(content->>'title')='' OR content->>'priority' NOT IN ('baixa','media','alta')))
   THEN RAISE EXCEPTION 'invalid manual record' USING ERRCODE='22023'; END IF;
  k:=CASE WHEN kind_='visit' THEN 'date' ELSE 'due' END;
  IF content->>k<>'' THEN
   IF (content->>k) !~ '^20[0-9]{2}-[0-9]{2}-[0-9]{2}$' THEN RAISE EXCEPTION 'invalid manual record' USING ERRCODE='22023'; END IF;
   BEGIN date_:=(content->>k)::date; EXCEPTION WHEN invalid_datetime_format OR datetime_field_overflow THEN RAISE EXCEPTION 'invalid manual record' USING ERRCODE='22023'; END;
   IF to_char(date_,'YYYY-MM-DD')<>content->>k THEN RAISE EXCEPTION 'invalid manual record' USING ERRCODE='22023'; END IF;
  END IF;
  IF r.id IS NOT NULL THEN
   IF r.kind<>kind_ OR r.payload<>content OR r.created_by<>a THEN RAISE EXCEPTION 'manual record conflict' USING ERRCODE='23505'; END IF;
   RETURN jsonb_build_object('ok',true,'id',r.id,'unitId',u.id,'status',r.status);
  END IF;
  IF EXISTS(SELECT 1 FROM auditar_sst.original_group_manual_records_v1 x WHERE x.id=id_) THEN RAISE EXCEPTION 'manual record conflict' USING ERRCODE='23505'; END IF;
  IF (SELECT count(*) FROM auditar_sst.original_group_manual_records_v1)>=500 OR (SELECT count(*) FROM auditar_sst.original_group_manual_records_v1 x WHERE x.group_id=u.group_id)>=200 THEN RAISE EXCEPTION 'manual record quota' USING ERRCODE='54000'; END IF;
  INSERT INTO auditar_sst.original_group_manual_records_v1(id,group_id,unit_id,scope_company_id,scope_cnpj,kind,payload,status,created_by)
  VALUES(id_,u.group_id,u.id,u.company_id,u.cnpj,kind_,content,CASE WHEN kind_='visit' THEN 'draft' ELSE 'em_aberto' END,a) RETURNING * INTO r;
  RETURN jsonb_build_object('ok',true,'id',r.id,'unitId',u.id,'status',r.status);
 END IF;
 IF r.id IS NULL THEN RAISE EXCEPTION 'manual record unavailable' USING ERRCODE='P0002'; END IF;
 IF p_mode NOT IN ('metadata','publish_metadata') THEN
  SELECT * INTO r FROM auditar_sst.original_group_manual_records_v1 t WHERE t.id=id_ AND t.unit_id=u.id AND t.group_id=u.group_id AND t.scope_cnpj=u.cnpj AND t.scope_company_id IS NOT DISTINCT FROM u.company_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'manual record unavailable' USING ERRCODE='P0002'; END IF;
 END IF;

 IF p_mode='reserve' THEN
  IF (SELECT count(*) FROM jsonb_object_keys(p))<>7 OR NOT (p ?& ARRAY['unitId','id','kind','filename','mime','sha256','size'])
   OR EXISTS(SELECT 1 FROM jsonb_each(p-ARRAY['size']) x WHERE jsonb_typeof(x.value)<>'string')
   OR jsonb_typeof(p->'size') IS DISTINCT FROM 'number' OR (p->>'size') !~ '^[0-9]{1,7}$'
  THEN RAISE EXCEPTION 'invalid manual file' USING ERRCODE='22023'; END IF;
  kind_:=p->>'kind'; filename_:=p->>'filename';mime_:=p->>'mime';hash_:=p->>'sha256';size_:=(p->>'size')::integer;
  IF hash_ !~ '^[0-9a-f]{64}$' OR length(filename_) NOT BETWEEN 1 AND 160 OR filename_ ~ '[[:cntrl:]/\\]' OR size_ NOT BETWEEN 16 AND 2097152
   OR NOT ((r.kind='visit' AND kind_='report' AND mime_='application/pdf' AND filename_ ~* '\.pdf$')
   OR (r.kind='action' AND kind_='evidence' AND mime_='image/jpeg' AND filename_ ~* '\.jpe?g$' AND size_<=500000))
   THEN RAISE EXCEPTION 'invalid manual file' USING ERRCODE='22023'; END IF;
  SELECT * INTO m FROM auditar_sst.original_group_manual_media_v1 x WHERE x.record_id=r.id AND x.sha256=hash_;
  IF FOUND THEN
   IF m.kind<>kind_ OR m.mime<>mime_ OR m.size_bytes<>size_ OR m.filename<>filename_
    OR (m.verified_at IS NOT NULL AND r.current_media_id IS DISTINCT FROM m.id) OR (r.kind='action' AND r.evidence_status='rejected' AND m.verified_at IS NOT NULL)
    THEN RAISE EXCEPTION 'manual media conflict' USING ERRCODE='23505'; END IF;
  ELSE
   IF (r.kind='visit' AND (r.status<>'draft' OR r.current_media_id IS NOT NULL))
    OR (r.kind='action' AND (r.status<>'em_aberto' OR r.evidence_status NOT IN ('','rejected')))
    OR EXISTS(SELECT 1 FROM auditar_sst.original_group_manual_media_v1 x WHERE x.record_id=r.id AND x.verified_at IS NULL)
    THEN RAISE EXCEPTION 'manual media conflict' USING ERRCODE='23505'; END IF;
   IF (SELECT count(*) FROM auditar_sst.original_group_manual_media_v1)>=500
    OR (SELECT coalesce(sum(size_bytes),0) FROM auditar_sst.original_group_manual_media_v1)+size_>33554432
    OR (SELECT coalesce(sum(size_bytes),0) FROM auditar_sst.original_group_manual_media_v1 x WHERE x.group_id=r.group_id)+size_>10485760
    THEN RAISE EXCEPTION 'manual media quota' USING ERRCODE='54000'; END IF;
   key_:='groups/'||r.group_id||'/units/'||r.unit_id||'/manual/'||r.id||'/'||kind_||'/'||hash_||CASE WHEN kind_='report' THEN '.pdf' ELSE '.jpg' END;
   INSERT INTO auditar_sst.original_group_manual_media_v1(record_id,group_id,unit_id,kind,filename,mime,size_bytes,sha256,object_key,reserved_by)
   VALUES(r.id,r.group_id,r.unit_id,kind_,filename_,mime_,size_,hash_,key_,a) RETURNING * INTO m;
  END IF;
 ELSIF p_mode='verify' THEN
  IF (SELECT count(*) FROM jsonb_object_keys(p))<>4 OR NOT (p ?& ARRAY['id','unitId','mediaId','sha256']) OR jsonb_typeof(p->'mediaId') IS DISTINCT FROM 'string' OR (p->>'mediaId') !~ uuid_re OR jsonb_typeof(p->'sha256') IS DISTINCT FROM 'string' THEN RAISE EXCEPTION 'invalid receipt' USING ERRCODE='22023'; END IF;
  media_id_:=(p->>'mediaId')::uuid;
  SELECT * INTO m FROM auditar_sst.original_group_manual_media_v1 x WHERE x.id=media_id_ AND x.record_id=r.id AND x.group_id=r.group_id AND x.unit_id=r.unit_id FOR UPDATE;
  IF NOT FOUND OR m.sha256<>p->>'sha256' THEN RAISE EXCEPTION 'manual media unavailable' USING ERRCODE='P0002'; END IF;
  IF m.verified_at IS NULL THEN
   IF (r.kind='visit' AND (r.status<>'draft' OR r.current_media_id IS NOT NULL))
    OR (r.kind='action' AND (r.status<>'em_aberto' OR r.evidence_status NOT IN ('','rejected'))) THEN RAISE EXCEPTION 'manual media conflict' USING ERRCODE='23505'; END IF;
   UPDATE auditar_sst.original_group_manual_media_v1 SET verified_at=now() WHERE id=m.id RETURNING * INTO m;
   UPDATE auditar_sst.original_group_manual_records_v1 SET current_media_id=m.id,
    status=CASE WHEN kind='action' THEN 'aguardando_verificacao' ELSE status END,
    evidence_status=CASE WHEN kind='action' THEN 'pending' ELSE evidence_status END,
    reviewed_at=NULL,reviewed_by=NULL WHERE id=r.id;
  ELSIF r.current_media_id IS DISTINCT FROM m.id THEN RAISE EXCEPTION 'manual media conflict' USING ERRCODE='23505'; END IF;
 ELSIF p_mode IN ('metadata','publish_metadata','publish','review') THEN
  SELECT * INTO m FROM auditar_sst.original_group_manual_media_v1 x WHERE x.id=r.current_media_id AND x.record_id=r.id AND x.unit_id=r.unit_id AND x.group_id=r.group_id AND x.verified_at IS NOT NULL;
  IF NOT FOUND THEN RAISE EXCEPTION 'manual media unavailable' USING ERRCODE='P0002'; END IF;
  IF p_mode='metadata' THEN
   IF (SELECT count(*) FROM jsonb_object_keys(p))<>3 OR NOT(p ?& ARRAY['id','unitId','kind']) OR p->>'kind' IS DISTINCT FROM m.kind
    OR (r.kind='visit' AND r.status<>'published') THEN RAISE EXCEPTION 'manual file unavailable' USING ERRCODE='P0002'; END IF;
  ELSIF p_mode='publish_metadata' THEN
   IF (SELECT count(*) FROM jsonb_object_keys(p))<>2 OR r.kind<>'visit' OR m.kind<>'report' THEN RAISE EXCEPTION 'manual file unavailable' USING ERRCODE='P0002'; END IF;
  ELSIF p_mode='publish' THEN
   IF (SELECT count(*) FROM jsonb_object_keys(p))<>4 OR NOT(p ?& ARRAY['id','unitId','mediaId','sha256']) OR r.kind<>'visit' OR m.kind<>'report'
    OR p->>'mediaId' IS DISTINCT FROM m.id::text OR p->>'sha256' IS DISTINCT FROM m.sha256 THEN RAISE EXCEPTION 'manual media conflict' USING ERRCODE='23505'; END IF;
   UPDATE auditar_sst.original_group_manual_records_v1 SET status='published',published_at=coalesce(published_at,now()) WHERE id=r.id;
   RETURN jsonb_build_object('ok',true,'id',r.id,'unitId',r.unit_id,'status','published');
  ELSE
   IF (SELECT count(*) FROM jsonb_object_keys(p))<>5 OR NOT(p ?& ARRAY['id','unitId','mediaId','sha256','verdict']) OR r.kind<>'action' OR m.kind<>'evidence'
    OR p->>'mediaId' IS DISTINCT FROM m.id::text OR p->>'sha256' IS DISTINCT FROM m.sha256 OR jsonb_typeof(p->'verdict') IS DISTINCT FROM 'string' OR p->>'verdict' NOT IN ('approved','rejected')
    THEN RAISE EXCEPTION 'manual media conflict' USING ERRCODE='23505'; END IF;
   verdict:=p->>'verdict';
   IF r.evidence_status=verdict THEN RETURN jsonb_build_object('ok',true,'id',r.id,'unitId',r.unit_id,'evidenceStatus',verdict); END IF;
   IF r.evidence_status<>'pending' THEN RAISE EXCEPTION 'manual media conflict' USING ERRCODE='23505'; END IF;
   UPDATE auditar_sst.original_group_manual_media_v1 SET review_status=verdict,reviewed_by=a,reviewed_at=now() WHERE id=m.id;
   UPDATE auditar_sst.original_group_manual_records_v1 SET evidence_status=verdict,status=CASE WHEN verdict='approved' THEN 'concluida' ELSE 'em_aberto' END,
    reviewed_at=now(),reviewed_by=a WHERE id=r.id;
   RETURN jsonb_build_object('ok',true,'id',r.id,'unitId',r.unit_id,'evidenceStatus',verdict);
  END IF;
 ELSE RAISE EXCEPTION 'invalid manual record' USING ERRCODE='22023';
 END IF;
 RETURN jsonb_build_object('ok',true,'id',r.id,'unitId',r.unit_id,'groupId',r.group_id,'mediaId',m.id,'kind',m.kind,
  'filename',m.filename,'mime',m.mime,'sha256',m.sha256,'size',m.size_bytes,'objectKey',m.object_key,'verified',m.verified_at IS NOT NULL);
END
$function$;
REVOKE ALL ON FUNCTION auditar_sst.original_group_manual_v1(text,jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION auditar_sst.original_group_manual_v1(text,jsonb) TO auditar_sst_api;
COMMIT;
