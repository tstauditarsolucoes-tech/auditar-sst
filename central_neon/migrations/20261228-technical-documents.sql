-- Documentos técnicos do técnico (20261228): APR, PT, AR, PET NR-33,
-- relatórios de campo (NR-10/12/18/35 e investigação), assinaturas desenhadas
-- e o plano de atividade, sincronizados entre os aparelhos da mesma conta.
-- Privados ao técnico que os criou, por empresa. Nenhum cliente lê.
-- Fotos e assinaturas ficam no R2 privado; aqui só a referência e o hash.
-- Aplicar DEPOIS de publicar o servidor que conhece estes objetos.
CREATE TABLE IF NOT EXISTS auditar_sst.technical_documents_v1(
 company_id uuid NOT NULL REFERENCES auditar_sst.companies(id),
 owner_id uuid NOT NULL REFERENCES auditar_sst.identities(id),
 entry_key text NOT NULL CHECK (entry_key ~ '^(risk/(apr|pt|ar)/(draft|item/[A-Za-z0-9_-]{5,80})|pet/(draft|item/[A-Za-z0-9_-]{5,80})|field/(nr12|nr18|nr10|nr35|incident)/(draft|item/[a-z0-9-]{8,80})|sign/(risk_apr|risk_pt|risk_ar|pet_nr33)/[A-Za-z0-9_-]{5,80}|plan/current)$'),
 revision bigint NOT NULL CHECK (revision BETWEEN 1 AND 9007199254740991),
 seq bigint NOT NULL CHECK (seq BETWEEN 1 AND 9007199254740991),
 -- Exact text sent by the app: signature fingerprints depend on key order.
 value text NOT NULL CHECK (octet_length(value) BETWEEN 2 AND 400000),
 edited_at timestamptz NOT NULL,
 updated_at timestamptz NOT NULL DEFAULT now(),
 -- The version replaced by the latest save, so a conflicting edit is never lost.
 previous_value text CHECK (previous_value IS NULL OR octet_length(previous_value) BETWEEN 2 AND 400000),
 previous_revision bigint,
 PRIMARY KEY(company_id,owner_id,entry_key),
 UNIQUE(company_id,owner_id,seq)
);
CREATE TABLE IF NOT EXISTS auditar_sst.technical_document_media_v1(
 company_id uuid NOT NULL REFERENCES auditar_sst.companies(id),
 owner_id uuid NOT NULL REFERENCES auditar_sst.identities(id),
 sha256 text NOT NULL CHECK (sha256 ~ '^[0-9a-f]{64}$'),
 mime text NOT NULL CHECK (mime IN ('image/jpeg','image/png')),
 -- Both app transports read at most 2 MB per response: base64 of 1.4 MB fits.
 size_bytes integer NOT NULL CHECK (size_bytes BETWEEN 100 AND 1400000),
 object_key text NOT NULL,
 created_at timestamptz NOT NULL DEFAULT now(),
 PRIMARY KEY(company_id,owner_id,sha256)
);
ALTER TABLE auditar_sst.technical_documents_v1 ENABLE ROW LEVEL SECURITY;
ALTER TABLE auditar_sst.technical_document_media_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON auditar_sst.technical_documents_v1 FROM PUBLIC,auditar_sst_api;
REVOKE ALL ON auditar_sst.technical_document_media_v1 FROM PUBLIC,auditar_sst_api;

CREATE OR REPLACE FUNCTION auditar_sst.technical_document_v1(p_mode text,p_company uuid,p_payload jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO pg_catalog,auditar_sst AS $$
DECLARE
 a uuid:=auditar_sst.actor_id();
 lu text; su text; cl text; scope text[];
 e jsonb; k text; v text; j jsonb; parts text[]; refs text[];
 base numeric; ms numeric; edited timestamptz; total bigint:=0;
 cur auditar_sst.technical_documents_v1%ROWTYPE; found_row boolean;
 next_seq bigint; accepted jsonb:='[]'; conflicts jsonb:='[]';
 since numeric; lim numeric; maxs bigint; reset boolean:=false; rows jsonb; last bigint;
 m auditar_sst.technical_document_media_v1%ROWTYPE; sha text; mime text; sz numeric;
BEGIN
 IF a IS NULL OR p_company IS NULL OR NOT auditar_sst.staff_access(a,p_company)
    OR NOT coalesce(auditar_sst.company_role(p_company) IN ('technician','auditar_admin'),false) THEN
  RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
 END IF;
 IF p_mode IS NULL OR p_mode NOT IN ('pull','push','media_register','media_read') OR p_payload IS NULL OR jsonb_typeof(p_payload)<>'object' THEN
  RAISE EXCEPTION 'invalid request' USING ERRCODE='22023';
 END IF;
 SELECT l.legacy_user_id INTO lu FROM auditar_sst.legacy_user_access l
  WHERE l.identity_id=a AND l.legacy_active AND l.legacy_role IN ('admin','tecnico');
 IF lu IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 -- The app names its local database user by this same normalisation.
 su:=left(regexp_replace(lu,'[^A-Za-z0-9_-]','_','g'),80);
 SELECT c.legacy_id INTO cl FROM auditar_sst.companies c WHERE c.id=p_company;
 scope:=ARRAY[p_company::text,coalesce(cl,p_company::text)];

 IF p_mode='pull' THEN
  IF p_payload-ARRAY['since','limit']<>'{}'::jsonb OR jsonb_typeof(p_payload->'since') IS DISTINCT FROM 'number'
     OR (p_payload ? 'limit' AND jsonb_typeof(p_payload->'limit') IS DISTINCT FROM 'number') THEN
   RAISE EXCEPTION 'invalid pull' USING ERRCODE='22023';
  END IF;
  since:=(p_payload->>'since')::numeric; lim:=coalesce((p_payload->>'limit')::numeric,100);
  IF since<0 OR since>9007199254740991 OR since<>trunc(since) OR lim<>trunc(lim) OR lim NOT BETWEEN 1 AND 200 THEN
   RAISE EXCEPTION 'invalid pull' USING ERRCODE='22023';
  END IF;
  SELECT coalesce(max(d.seq),0) INTO maxs FROM auditar_sst.technical_documents_v1 d WHERE d.company_id=p_company AND d.owner_id=a;
  IF since>maxs THEN since:=0; reset:=true; END IF;
  -- Page by size (the app reads at most 2 MB per response): at least one entry,
  -- and the values of a page never exceed 900 kB after the first.
  WITH s AS (
   SELECT d.entry_key,d.revision,d.seq,d.value,d.edited_at,
    sum(octet_length(d.value)) OVER (ORDER BY d.seq) AS run,row_number() OVER (ORDER BY d.seq) AS rn
   FROM auditar_sst.technical_documents_v1 d WHERE d.company_id=p_company AND d.owner_id=a AND d.seq>since
   ORDER BY d.seq LIMIT lim::integer)
  SELECT coalesce(jsonb_agg(jsonb_build_object('key',s.entry_key,'revision',s.revision,'seq',s.seq,'value',s.value,
    'editedAt',floor(extract(epoch FROM s.edited_at)*1000)::bigint) ORDER BY s.seq),'[]'::jsonb),max(s.seq)
   INTO rows,last FROM s WHERE s.rn=1 OR s.run<=900000;
  last:=coalesce(last,since::bigint);
  RETURN jsonb_build_object('ok',true,'cursor',last,'reset',reset,'entries',rows,
   'hasMore',EXISTS(SELECT 1 FROM auditar_sst.technical_documents_v1 d WHERE d.company_id=p_company AND d.owner_id=a AND d.seq>last));
 END IF;

 IF p_mode='media_read' THEN
  sha:=p_payload->>'sha256';
  IF p_payload-'sha256'<>'{}'::jsonb OR jsonb_typeof(p_payload->'sha256') IS DISTINCT FROM 'string' OR sha !~ '^[0-9a-f]{64}$' THEN
   RAISE EXCEPTION 'invalid media' USING ERRCODE='22023';
  END IF;
  SELECT * INTO m FROM auditar_sst.technical_document_media_v1 x WHERE x.company_id=p_company AND x.owner_id=a AND x.sha256=sha;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok',true,'exists',false,'prefix',format('companies/%s/technical-documents/%s/',p_company,a)); END IF;
  RETURN jsonb_build_object('ok',true,'exists',true,'sha256',m.sha256,'mime',m.mime,'size',m.size_bytes,'objectKey',m.object_key);
 END IF;

 -- Writes from one technician in one company are serialised: seq stays dense and ordered.
 PERFORM pg_advisory_xact_lock(hashtextextended('sst-technical-documents-v1:'||p_company::text||':'||a::text,0));

 IF p_mode='media_register' THEN
  sha:=p_payload->>'sha256'; mime:=p_payload->>'mime';
  IF p_payload-ARRAY['sha256','mime','size','objectKey']<>'{}'::jsonb OR jsonb_typeof(p_payload->'sha256') IS DISTINCT FROM 'string'
     OR jsonb_typeof(p_payload->'mime') IS DISTINCT FROM 'string' OR jsonb_typeof(p_payload->'size') IS DISTINCT FROM 'number'
     OR jsonb_typeof(p_payload->'objectKey') IS DISTINCT FROM 'string' OR sha !~ '^[0-9a-f]{64}$' OR mime NOT IN ('image/jpeg','image/png') THEN
   RAISE EXCEPTION 'invalid media' USING ERRCODE='22023';
  END IF;
  sz:=(p_payload->>'size')::numeric;
  IF sz<>trunc(sz) OR sz NOT BETWEEN 100 AND 1400000
     OR p_payload->>'objectKey' IS DISTINCT FROM format('companies/%s/technical-documents/%s/%s.%s',p_company,a,sha,CASE mime WHEN 'image/png' THEN 'png' ELSE 'jpg' END) THEN
   RAISE EXCEPTION 'invalid media' USING ERRCODE='22023';
  END IF;
  SELECT * INTO m FROM auditar_sst.technical_document_media_v1 x WHERE x.company_id=p_company AND x.owner_id=a AND x.sha256=sha;
  IF FOUND THEN
   IF m.mime<>mime OR m.size_bytes<>sz THEN RAISE EXCEPTION 'media mismatch' USING ERRCODE='22023'; END IF;
   RETURN jsonb_build_object('ok',true,'sha256',sha,'created',false);
  END IF;
  IF (SELECT count(*)>=3000 OR coalesce(sum(x.size_bytes),0)+sz>2147483648 FROM auditar_sst.technical_document_media_v1 x WHERE x.company_id=p_company AND x.owner_id=a) THEN
   RAISE EXCEPTION 'media limit' USING ERRCODE='23514';
  END IF;
  INSERT INTO auditar_sst.technical_document_media_v1(company_id,owner_id,sha256,mime,size_bytes,object_key)
   VALUES(p_company,a,sha,mime,sz::integer,p_payload->>'objectKey');
  RETURN jsonb_build_object('ok',true,'sha256',sha,'created',true);
 END IF;

 -- push
 IF p_payload-'entries'<>'{}'::jsonb OR jsonb_typeof(p_payload->'entries') IS DISTINCT FROM 'array'
    OR jsonb_array_length(p_payload->'entries') NOT BETWEEN 1 AND 20 THEN
  RAISE EXCEPTION 'invalid push' USING ERRCODE='22023';
 END IF;
 SELECT coalesce(max(d.seq),0) INTO next_seq FROM auditar_sst.technical_documents_v1 d WHERE d.company_id=p_company AND d.owner_id=a;
 FOR e IN SELECT x FROM jsonb_array_elements(p_payload->'entries') x LOOP
  IF jsonb_typeof(e)<>'object' OR e-ARRAY['key','baseRevision','editedAt','value']<>'{}'::jsonb
     OR jsonb_typeof(e->'key') IS DISTINCT FROM 'string' OR jsonb_typeof(e->'value') IS DISTINCT FROM 'string'
     OR jsonb_typeof(e->'baseRevision') IS DISTINCT FROM 'number' OR jsonb_typeof(e->'editedAt') IS DISTINCT FROM 'number' THEN
   RAISE EXCEPTION 'invalid entry' USING ERRCODE='22023';
  END IF;
  k:=e->>'key'; v:=e->>'value'; base:=(e->>'baseRevision')::numeric; ms:=(e->>'editedAt')::numeric;
  IF k !~ '^(risk/(apr|pt|ar)/(draft|item/[A-Za-z0-9_-]{5,80})|pet/(draft|item/[A-Za-z0-9_-]{5,80})|field/(nr12|nr18|nr10|nr35|incident)/(draft|item/[a-z0-9-]{8,80})|sign/(risk_apr|risk_pt|risk_ar|pet_nr33)/[A-Za-z0-9_-]{5,80}|plan/current)$'
     OR base<>trunc(base) OR base NOT BETWEEN 0 AND 9007199254740991
     OR ms<>trunc(ms) OR ms<1577836800000 OR ms>floor(extract(epoch FROM now()+interval '1 day')*1000)
     OR octet_length(v) NOT BETWEEN 2 AND 400000 THEN
   RAISE EXCEPTION 'invalid entry' USING ERRCODE='22023';
  END IF;
  total:=total+octet_length(v);
  IF total>950000 THEN RAISE EXCEPTION 'batch too large' USING ERRCODE='22023'; END IF;
  BEGIN j:=v::jsonb; EXCEPTION WHEN others THEN RAISE EXCEPTION 'invalid value' USING ERRCODE='22023'; END;
  IF jsonb_typeof(j)<>'object' OR j->'version' IS DISTINCT FROM '1'::jsonb THEN RAISE EXCEPTION 'invalid value' USING ERRCODE='22023'; END IF;
  -- The document belongs to this company and, when it names one, to this technician.
  IF NOT (j ? 'companyId' OR j ? 'company')
     OR (j ? 'companyId' AND (jsonb_typeof(j->'companyId')<>'string' OR NOT (j->>'companyId')=ANY(scope)))
     OR (j ? 'company' AND (jsonb_typeof(j->'company')<>'string' OR NOT (j->>'company')=ANY(scope)))
     OR (j ? 'userId' AND (jsonb_typeof(j->'userId')<>'string' OR (j->>'userId') NOT IN (lu,su)))
     OR (j ? 'user' AND (jsonb_typeof(j->'user')<>'string' OR (j->>'user') NOT IN (lu,su))) THEN
   RAISE EXCEPTION 'invalid scope' USING ERRCODE='22023';
  END IF;
  parts:=string_to_array(k,'/');
  IF (parts[1]='risk' AND (j->>'kind' IS DISTINCT FROM parts[2] OR (parts[3]='item' AND j->>'id' IS DISTINCT FROM parts[4])))
     OR (parts[1]='pet' AND (NOT j ? 'userId' OR (parts[2]='item' AND j->>'id' IS DISTINCT FROM parts[3])))
     OR (parts[1]='field' AND (j->>'kind' IS DISTINCT FROM parts[2] OR (parts[3]='item' AND (j->>'id' IS DISTINCT FROM parts[4]
         OR NOT j ? 'userId' OR jsonb_typeof(j->'draft') IS DISTINCT FROM 'object' OR j->'draft'->>'kind' IS DISTINCT FROM parts[2]
         OR NOT coalesce((j->'draft'->>'companyId')=ANY(scope),false)))))
     OR (parts[1]='sign' AND (j->>'kind' IS DISTINCT FROM parts[2] OR j->>'id' IS DISTINCT FROM parts[3] OR NOT j ? 'user'))
     OR (parts[1]='plan' AND NOT j ? 'userId') THEN
   RAISE EXCEPTION 'invalid document' USING ERRCODE='22023';
  END IF;
  -- Media references must already belong to this technician and company.
  SELECT coalesce(array_agg(DISTINCT x[1]),'{}') INTO refs FROM regexp_matches(v,'sstdoc-media:v1:([0-9a-f]{64})','g') x;
  IF cardinality(refs)>60 OR EXISTS(SELECT 1 FROM unnest(refs) r WHERE NOT EXISTS(SELECT 1 FROM auditar_sst.technical_document_media_v1 x
      WHERE x.company_id=p_company AND x.owner_id=a AND x.sha256=r)) THEN
   RAISE EXCEPTION 'media missing' USING ERRCODE='22023';
  END IF;
  edited:=to_timestamp(ms/1000.0);
  SELECT * INTO cur FROM auditar_sst.technical_documents_v1 d WHERE d.company_id=p_company AND d.owner_id=a AND d.entry_key=k FOR UPDATE;
  found_row:=FOUND;
  IF found_row AND cur.value=v THEN
   accepted:=accepted||jsonb_build_array(jsonb_build_object('key',k,'revision',cur.revision,'seq',cur.seq,'unchanged',true));
   CONTINUE;
  END IF;
  -- Archived items never change; drafts change only from the revision the device saw.
  IF (found_row AND (k ~ '/item/' OR base<>cur.revision)) OR (NOT found_row AND base<>0) THEN
   conflicts:=conflicts||jsonb_build_array(CASE WHEN found_row THEN jsonb_build_object('key',k,'revision',cur.revision,'seq',cur.seq,
     'value',cur.value,'editedAt',floor(extract(epoch FROM cur.edited_at)*1000)::bigint) ELSE jsonb_build_object('key',k,'revision',0) END);
   CONTINUE;
  END IF;
  next_seq:=next_seq+1;
  IF found_row THEN
   UPDATE auditar_sst.technical_documents_v1 d SET revision=cur.revision+1,seq=next_seq,value=v,edited_at=edited,updated_at=now(),
    previous_value=cur.value,previous_revision=cur.revision
   WHERE d.company_id=p_company AND d.owner_id=a AND d.entry_key=k;
   accepted:=accepted||jsonb_build_array(jsonb_build_object('key',k,'revision',cur.revision+1,'seq',next_seq));
  ELSE
   IF (SELECT count(*)>=5000 FROM auditar_sst.technical_documents_v1 d WHERE d.company_id=p_company AND d.owner_id=a) THEN
    RAISE EXCEPTION 'document limit' USING ERRCODE='23514';
   END IF;
   INSERT INTO auditar_sst.technical_documents_v1(company_id,owner_id,entry_key,revision,seq,value,edited_at)
    VALUES(p_company,a,k,1,next_seq,v,edited);
   accepted:=accepted||jsonb_build_array(jsonb_build_object('key',k,'revision',1,'seq',next_seq));
  END IF;
 END LOOP;
 RETURN jsonb_build_object('ok',true,'accepted',accepted,'conflicts',conflicts);
END $$;

REVOKE ALL ON FUNCTION auditar_sst.technical_document_v1(text,uuid,jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION auditar_sst.technical_document_v1(text,uuid,jsonb) TO auditar_sst_api;
