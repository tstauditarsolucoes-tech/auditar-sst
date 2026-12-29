-- QA only; read-only director independent of client/staff roles and sessions.
BEGIN;
CREATE TABLE IF NOT EXISTS auditar_sst.original_director_access_v1(
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),email text NOT NULL CHECK(email=lower(btrim(email)) AND length(email) BETWEEN 6 AND 254),
 display_name text NOT NULL CHECK(length(display_name) BETWEEN 3 AND 200),
 scope jsonb NOT NULL CHECK(jsonb_typeof(scope)='array' AND jsonb_array_length(scope) BETWEEN 1 AND 100),
 status text NOT NULL DEFAULT 'pending' CHECK(status IN ('pending','accepted','cancelled','revoked')),
 identity_id uuid UNIQUE REFERENCES auditar_sst.identities(id),created_by uuid NOT NULL REFERENCES auditar_sst.identities(id),
 created_at timestamptz NOT NULL DEFAULT now(),expires_at timestamptz NOT NULL DEFAULT now()+interval '14 days',
 updated_at timestamptz NOT NULL DEFAULT now(),accepted_at timestamptz,
 CHECK((status IN ('accepted','revoked'))=(identity_id IS NOT NULL AND accepted_at IS NOT NULL))
);
CREATE UNIQUE INDEX IF NOT EXISTS original_director_live_email_v1 ON auditar_sst.original_director_access_v1(email) WHERE status IN ('pending','accepted');
CREATE TABLE IF NOT EXISTS auditar_sst.original_director_sessions_v1(
 token_hash text PRIMARY KEY CHECK(token_hash ~ '^[0-9a-f]{64}$'),
 access_id uuid NOT NULL REFERENCES auditar_sst.original_director_access_v1(id),
 created_at timestamptz NOT NULL DEFAULT now(),expires_at timestamptz NOT NULL
);
CREATE INDEX IF NOT EXISTS original_director_sessions_access_v1 ON auditar_sst.original_director_sessions_v1(access_id);
ALTER TABLE auditar_sst.original_director_access_v1 ENABLE ROW LEVEL SECURITY;
ALTER TABLE auditar_sst.original_director_sessions_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON auditar_sst.original_director_access_v1,auditar_sst.original_director_sessions_v1 FROM PUBLIC,auditar_sst_api;
CREATE OR REPLACE FUNCTION auditar_sst.original_director_v1(mode text,p jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog','auditar_sst'
AS $function$
DECLARE
 a uuid; r auditar_sst.original_director_access_v1%ROWTYPE;
 e text; n text; sub text; h text; id_ uuid; ident uuid; provider uuid;
 kind_ text; inspection_ uuid; file_ uuid; lim integer; company_ uuid;
 ids uuid[]; valid_scope jsonb; allowed jsonb; groups_ jsonb; units_ jsonb; result jsonb; co jsonb; stats jsonb; visits jsonb; actions jsonb;
 re constant text:='^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$';
BEGIN
 IF mode IS NULL OR mode NOT IN ('save','list','cancel','pending','accept','profile','issue','resolve','revoke','catalog','unit','rollup','media_list','media_file','manual_file')
    OR jsonb_typeof(p) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'invalid mode' USING ERRCODE='22023'; END IF;
 -- Administrative actions are never callable by directors.
 IF mode IN ('save','list','cancel') THEN
  a:=auditar_sst.require_global_admin();
  IF mode='list' THEN
   IF p<>'{}'::jsonb THEN RAISE EXCEPTION 'invalid list' USING ERRCODE='22023'; END IF;
   RETURN jsonb_build_object('ok',true,'items',coalesce((SELECT jsonb_agg(jsonb_build_object('id',x.id,'email',x.email,'name',x.display_name,'status',x.status,'scope',x.scope,'expiresAt',x.expires_at) ORDER BY x.created_at DESC,x.id) FROM (SELECT * FROM auditar_sst.original_director_access_v1 WHERE status IN ('pending','accepted') ORDER BY created_at DESC,id LIMIT 200)x),'[]'::jsonb));
  END IF;
  IF mode='cancel' THEN
   IF p-'id'<>'{}'::jsonb OR coalesce(p->>'id','') !~ re THEN RAISE EXCEPTION 'invalid id' USING ERRCODE='22023'; END IF;
   SELECT * INTO r FROM auditar_sst.original_director_access_v1 WHERE id=(p->>'id')::uuid AND status IN ('pending','accepted') FOR UPDATE;
   IF NOT FOUND THEN RAISE EXCEPTION 'not found' USING ERRCODE='P0002'; END IF;
   UPDATE auditar_sst.original_director_access_v1 SET status=CASE WHEN r.status='pending' THEN 'cancelled' ELSE 'revoked' END,updated_at=now() WHERE id=r.id;
   DELETE FROM auditar_sst.original_director_sessions_v1 WHERE access_id=r.id;
   RETURN jsonb_build_object('ok',true,'id',r.id);
  END IF;
  IF p-ARRAY['email','name','unitIds']<>'{}'::jsonb OR jsonb_typeof(p->'email') IS DISTINCT FROM 'string'
    OR jsonb_typeof(p->'name') IS DISTINCT FROM 'string' OR jsonb_typeof(p->'unitIds') IS DISTINCT FROM 'array'
    OR jsonb_array_length(p->'unitIds') NOT BETWEEN 1 AND 100 THEN RAISE EXCEPTION 'invalid access' USING ERRCODE='22023'; END IF;
  e:=p->>'email'; n:=p->>'name';
  IF e<>lower(btrim(e)) OR length(e) NOT BETWEEN 6 AND 254 OR e !~ '^[^[:space:]@[:cntrl:]]+@[^[:space:]@[:cntrl:]]+\.[^[:space:]@[:cntrl:]]+$'
     OR n<>btrim(n) OR length(n) NOT BETWEEN 3 AND 200 OR n ~ '[[:cntrl:]]'
     OR EXISTS(SELECT 1 FROM jsonb_array_elements(p->'unitIds') v WHERE jsonb_typeof(v)<>'string' OR (v#>>'{}') !~ re)
  THEN RAISE EXCEPTION 'invalid access' USING ERRCODE='22023'; END IF;
  SELECT array_agg(v::uuid ORDER BY v) INTO ids FROM jsonb_array_elements_text(p->'unitIds') v;
  IF cardinality(ids)<>(SELECT count(DISTINCT v) FROM unnest(ids)v) THEN RAISE EXCEPTION 'duplicate unit' USING ERRCODE='22023'; END IF;
  PERFORM pg_advisory_xact_lock(471902603);
  -- Pin group/company/CNPJ at grant time. Newly added/relinked units never inherit access.
  SELECT coalesce(jsonb_agg(jsonb_build_object('unitId',bu.id,'groupId',bu.group_id,'companyId',bu.company_id,'cnpj',bu.cnpj) ORDER BY bu.id),'[]'::jsonb) INTO valid_scope
  FROM auditar_sst.business_units bu JOIN auditar_sst.business_groups bg ON bg.id=bu.group_id AND bg.active
  WHERE bu.id=ANY(ids) AND bu.active AND (bu.company_id IS NULL OR EXISTS(SELECT 1 FROM auditar_sst.companies c WHERE c.id=bu.company_id AND c.active AND auditar_sst.staff_access(a,c.id) AND NOT EXISTS(SELECT 1 FROM auditar_sst.original_panel_archive_v1 z WHERE z.company_id=c.id AND z.archived)));
  IF jsonb_array_length(valid_scope)<>cardinality(ids) THEN RAISE EXCEPTION 'scope unavailable' USING ERRCODE='42501'; END IF;
  SELECT * INTO r FROM auditar_sst.original_director_access_v1 WHERE email=e AND status IN ('pending','accepted','revoked') ORDER BY created_at DESC LIMIT 1 FOR UPDATE;
  IF EXISTS(SELECT 1 FROM neon_auth."user" nu JOIN auditar_sst.identities i ON i.auth_subject=nu.id::text WHERE lower(nu.email)=e AND i.id IS DISTINCT FROM r.identity_id)
   OR EXISTS(SELECT 1 FROM auditar_sst.original_client_invites_v1 x WHERE x.email=e AND x.status='pending' AND x.expires_at>now())
   OR EXISTS(SELECT 1 FROM auditar_sst.cipa_member_invites_v1 x WHERE x.email=e AND x.status='pending' AND x.expires_at>now())
   THEN RAISE EXCEPTION 'registration unavailable' USING ERRCODE='23505'; END IF;
  IF r.identity_id IS NOT NULL THEN
   IF EXISTS(SELECT 1 FROM auditar_sst.legacy_user_access l WHERE l.identity_id=r.identity_id)
    OR EXISTS(SELECT 1 FROM auditar_sst.memberships m WHERE m.identity_id=r.identity_id) OR EXISTS(SELECT 1 FROM auditar_sst.cipa_member_links cl WHERE cl.identity_id=r.identity_id)
    OR NOT EXISTS(SELECT 1 FROM auditar_sst.identities i JOIN neon_auth."user" nu ON nu.id::text=i.auth_subject AND nu."emailVerified" AND NOT coalesce(nu.banned,false) WHERE i.id=r.identity_id AND i.active AND lower(nu.email)=e)
   THEN RAISE EXCEPTION 'registration unavailable' USING ERRCODE='23505'; END IF;
   UPDATE auditar_sst.original_director_access_v1 SET display_name=n,scope=valid_scope,status='accepted',updated_at=now() WHERE id=r.id RETURNING * INTO r;
   DELETE FROM auditar_sst.original_director_sessions_v1 WHERE access_id=r.id;
  ELSIF r.id IS NOT NULL THEN UPDATE auditar_sst.original_director_access_v1 SET display_name=n,scope=valid_scope,expires_at=now()+interval '14 days',updated_at=now() WHERE id=r.id RETURNING * INTO r;
  ELSE INSERT INTO auditar_sst.original_director_access_v1(email,display_name,scope,created_by) VALUES(e,n,valid_scope,a) RETURNING * INTO r; END IF;
  RETURN jsonb_build_object('ok',true,'id',r.id,'email',e,'status',r.status);
 END IF;

 IF mode='pending' THEN
  IF p-'email'<>'{}'::jsonb OR jsonb_typeof(p->'email') IS DISTINCT FROM 'string' THEN RAISE EXCEPTION 'invalid lookup' USING ERRCODE='22023'; END IF;
  e:=p->>'email';
  IF e<>lower(btrim(e)) OR length(e)>254 THEN RAISE EXCEPTION 'invalid lookup' USING ERRCODE='22023'; END IF;
  SELECT * INTO r FROM auditar_sst.original_director_access_v1 WHERE email=e AND status='pending' AND expires_at>now();
  IF NOT FOUND OR (SELECT count(*) FROM neon_auth."user" nu WHERE lower(nu.email)=e)>1
   OR EXISTS(SELECT 1 FROM neon_auth."user" nu LEFT JOIN auditar_sst.identities i ON i.auth_subject=nu.id::text WHERE lower(nu.email)=e AND (coalesce(nu.banned,false) OR i.id IS NOT NULL))
   OR EXISTS(SELECT 1 FROM auditar_sst.original_client_invites_v1 x WHERE x.email=e AND x.status='pending' AND x.expires_at>now())
   OR EXISTS(SELECT 1 FROM auditar_sst.cipa_member_invites_v1 x WHERE x.email=e AND x.status='pending' AND x.expires_at>now())
  THEN RETURN jsonb_build_object('ok',true,'available',false); END IF;
  SELECT nu.id INTO provider FROM neon_auth."user" nu WHERE lower(nu.email)=e;
  RETURN jsonb_build_object('ok',true,'available',true,'name',r.display_name,'subject',provider::text);
 END IF;
 IF mode='accept' THEN
  IF p<>'{}'::jsonb THEN RAISE EXCEPTION 'invalid accept' USING ERRCODE='22023'; END IF;
  sub:=nullif(current_setting('auditar.subject',true),'');
  IF sub IS NULL OR sub !~ re THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  PERFORM pg_advisory_xact_lock(471902603);
  IF EXISTS(SELECT 1 FROM auditar_sst.identities WHERE auth_subject=sub) THEN RAISE EXCEPTION 'already registered' USING ERRCODE='23505'; END IF;
  SELECT lower(nu.email) INTO e FROM neon_auth."user" nu WHERE nu.id=sub::uuid AND nu."emailVerified" AND NOT coalesce(nu.banned,false)
   AND EXISTS(SELECT 1 FROM neon_auth.account ac WHERE ac."userId"=nu.id AND ac."providerId"='credential' AND length(ac.password)>0)
   AND NOT EXISTS(SELECT 1 FROM neon_auth.session ss WHERE ss."userId"=nu.id AND ss."expiresAt">now());
  IF NOT FOUND THEN RAISE EXCEPTION 'provider not ready' USING ERRCODE='23514'; END IF;
  IF EXISTS(SELECT 1 FROM auditar_sst.original_client_invites_v1 x WHERE x.email=e AND x.status='pending' AND x.expires_at>now())
   OR EXISTS(SELECT 1 FROM auditar_sst.cipa_member_invites_v1 x WHERE x.email=e AND x.status='pending' AND x.expires_at>now())
  THEN RAISE EXCEPTION 'ambiguous invitation' USING ERRCODE='23505'; END IF;
  SELECT * INTO r FROM auditar_sst.original_director_access_v1 WHERE email=e AND status='pending' AND expires_at>now() FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'invitation unavailable' USING ERRCODE='23505'; END IF;
  -- No legacy_user_access, membership, CIPA link, or reusable staff identity.
  INSERT INTO auditar_sst.identities(auth_subject,display_name,active) VALUES(sub,r.display_name,true) RETURNING id INTO ident;
  UPDATE auditar_sst.original_director_access_v1 SET status='accepted',identity_id=ident,accepted_at=now(),updated_at=now() WHERE id=r.id;
  RETURN jsonb_build_object('ok',true,'accepted',true);
 END IF;
 IF mode IN ('resolve','revoke') THEN
  h:=p->>'hash';
  IF p-'hash'<>'{}'::jsonb OR coalesce(h,'') !~ '^[0-9a-f]{64}$' THEN RAISE EXCEPTION 'invalid session' USING ERRCODE='22023'; END IF;
  IF mode='revoke' THEN DELETE FROM auditar_sst.original_director_sessions_v1 WHERE token_hash=h; RETURN jsonb_build_object('ok',true); END IF;
  SELECT d.* INTO r FROM auditar_sst.original_director_sessions_v1 s JOIN auditar_sst.original_director_access_v1 d ON d.id=s.access_id AND d.status='accepted'
   JOIN auditar_sst.identities i ON i.id=d.identity_id AND i.active JOIN neon_auth."user" nu ON nu.id::text=i.auth_subject AND nu."emailVerified" AND NOT coalesce(nu.banned,false) AND lower(nu.email)=d.email
   WHERE s.token_hash=h AND s.expires_at>now() AND s.created_at>now()-interval '12 hours'
   AND NOT EXISTS(SELECT 1 FROM auditar_sst.legacy_user_access l WHERE l.identity_id=i.id)
   AND NOT EXISTS(SELECT 1 FROM auditar_sst.memberships m WHERE m.identity_id=i.id) AND NOT EXISTS(SELECT 1 FROM auditar_sst.cipa_member_links cl WHERE cl.identity_id=i.id);
  IF NOT FOUND THEN RETURN jsonb_build_object('ok',false); END IF;
  SELECT auth_subject INTO sub FROM auditar_sst.identities WHERE id=r.identity_id;
  UPDATE auditar_sst.original_director_sessions_v1 SET expires_at=least(now()+interval '30 minutes',created_at+interval '12 hours') WHERE token_hash=h AND expires_at<least(now()+interval '25 minutes',created_at+interval '12 hours');
  RETURN jsonb_build_object('ok',true,'subject',sub);
 END IF;
 a:=auditar_sst.actor_id();
 SELECT d.* INTO r FROM auditar_sst.original_director_access_v1 d JOIN auditar_sst.identities i ON i.id=d.identity_id AND i.active
 JOIN neon_auth."user" nu ON nu.id::text=i.auth_subject AND nu."emailVerified" AND NOT coalesce(nu.banned,false) AND lower(nu.email)=d.email
 WHERE d.identity_id=a AND d.status='accepted'
 AND NOT EXISTS(SELECT 1 FROM auditar_sst.legacy_user_access l WHERE l.identity_id=a)
 AND NOT EXISTS(SELECT 1 FROM auditar_sst.memberships m WHERE m.identity_id=a) AND NOT EXISTS(SELECT 1 FROM auditar_sst.cipa_member_links cl WHERE cl.identity_id=a);
 IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF mode='profile' THEN
  IF p-'email'<>'{}'::jsonb OR p->>'email' IS DISTINCT FROM r.email THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  SELECT auth_subject INTO sub FROM auditar_sst.identities WHERE id=a;
  RETURN jsonb_build_object('ok',true,'role','grupo','name',r.display_name,'account',sub);
 END IF;
 IF mode='issue' THEN
  h:=p->>'hash';
  IF p-'hash'<>'{}'::jsonb OR coalesce(h,'') !~ '^[0-9a-f]{64}$' THEN RAISE EXCEPTION 'invalid session' USING ERRCODE='22023'; END IF;
  PERFORM 1 FROM auditar_sst.original_director_access_v1 WHERE id=r.id AND status='accepted' FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  DELETE FROM auditar_sst.original_director_sessions_v1 WHERE access_id=r.id AND expires_at<=now();
  IF (SELECT count(*) FROM auditar_sst.original_director_sessions_v1 WHERE access_id=r.id)>=5 THEN RAISE EXCEPTION 'session limit' USING ERRCODE='54000'; END IF;
  INSERT INTO auditar_sst.original_director_sessions_v1(token_hash,access_id,expires_at) VALUES(h,r.id,now()+interval '30 minutes');
  RETURN jsonb_build_object('ok',true);
 END IF;
 -- Recheck the exact bearer on every read, including after a private file
 -- has been fetched. Revoking or changing grants invalidates in-flight reads.
 h:=p->>'sessionHash';
 IF coalesce(h,'') !~ '^[0-9a-f]{64}$' OR NOT EXISTS(
  SELECT 1 FROM auditar_sst.original_director_sessions_v1 ss
  WHERE ss.token_hash=h AND ss.access_id=r.id AND ss.expires_at>now()
   AND ss.created_at>now()-interval '12 hours')
 THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 p:=p-'sessionHash';
 -- Resolve current unit linkage every time; exact snapshot, no expansion.
 SELECT coalesce(jsonb_agg(jsonb_build_object('id',bu.id,'groupId',bu.group_id,'companyId',coalesce(bu.company_id::text,''),'name',bu.name,'cnpj',bu.cnpj,'city',coalesce(bu.details->>'city',''),'state',coalesce(bu.details->>'state',''),'showCipa',false) ORDER BY bu.name,bu.id),'[]'::jsonb) INTO units_
 FROM jsonb_to_recordset(r.scope) x("unitId" uuid,"groupId" uuid,"companyId" uuid,cnpj text)
 JOIN auditar_sst.business_units bu ON bu.id=x."unitId" AND bu.group_id=x."groupId" AND bu.company_id IS NOT DISTINCT FROM x."companyId" AND bu.cnpj=x.cnpj AND bu.active
 JOIN auditar_sst.business_groups bg ON bg.id=bu.group_id AND bg.active
 WHERE bu.company_id IS NULL OR EXISTS(SELECT 1 FROM auditar_sst.companies c WHERE c.id=bu.company_id AND c.active AND NOT EXISTS(SELECT 1 FROM auditar_sst.original_panel_archive_v1 z WHERE z.company_id=c.id AND z.archived));
 SELECT coalesce(jsonb_agg(jsonb_build_object('id',bg.id,'name',bg.name,'showCipa',false) ORDER BY bg.name,bg.id),'[]'::jsonb) INTO groups_
 FROM auditar_sst.business_groups bg WHERE bg.active AND EXISTS(SELECT 1 FROM jsonb_array_elements(units_) v WHERE v->>'groupId'=bg.id::text);
 IF mode='catalog' THEN
  IF p<>'{}'::jsonb THEN RAISE EXCEPTION 'invalid catalog' USING ERRCODE='22023'; END IF;
  -- Only visible, immutable scope snapshots. Never share drafts or unreviewed evidence.
  WITH visible AS (
   SELECT rec.*,mf.id AS verified_media FROM auditar_sst.original_group_manual_records_v1 rec
   JOIN jsonb_to_recordset(units_) u(id uuid,"groupId" uuid,"companyId" text,cnpj text)
     ON u.id=rec.unit_id AND u."groupId"=rec.group_id AND nullif(u."companyId",'')::uuid IS NOT DISTINCT FROM rec.scope_company_id AND u.cnpj=rec.scope_cnpj
   LEFT JOIN auditar_sst.original_group_manual_media_v1 mf ON mf.id=rec.current_media_id AND mf.record_id=rec.id AND mf.unit_id=rec.unit_id AND mf.group_id=rec.group_id AND mf.verified_at IS NOT NULL
     AND ((rec.kind='visit' AND mf.kind='report') OR (rec.kind='action' AND mf.kind='evidence' AND rec.evidence_status='approved' AND mf.review_status='approved'))
   WHERE (rec.kind='visit' AND rec.status='published') OR (rec.kind='action' AND rec.status IN ('em_aberto','aguardando_verificacao','concluida'))
   ORDER BY rec.created_at DESC,rec.id LIMIT 500
  )
  SELECT coalesce(jsonb_agg(jsonb_build_object('id',id,'unitId',unit_id,'groupId',group_id,'date',payload->>'date','type',payload->>'type','technician',payload->>'technician','summary',payload->>'summary','status',status,'publishedAt',published_at,'hasPdf',verified_media IS NOT NULL) ORDER BY created_at DESC,id) FILTER(WHERE kind='visit'),'[]'::jsonb),
   coalesce(jsonb_agg(jsonb_build_object('id',id,'unitId',unit_id,'groupId',group_id,'title',payload->>'title','description',payload->>'description','recommendation',payload->>'recommendation','normative',payload->>'normative','priority',payload->>'priority','responsible',payload->>'responsible','due',payload->>'due','status',status,'evidenceStatus',CASE WHEN evidence_status='approved' THEN 'approved' ELSE '' END,'hasPhoto',verified_media IS NOT NULL) ORDER BY created_at DESC,id) FILTER(WHERE kind='action'),'[]'::jsonb)
   INTO visits,actions FROM visible;
  RETURN jsonb_build_object('ok',true,'user',jsonb_build_object('role','grupo','name',r.display_name),'groups',groups_,'units',units_,'visits',visits,'actions',actions,'cipa','[]'::jsonb,'users','[]'::jsonb,'manualAvailable',false,'directorReadOnly',true,'partial',true,'serverDate',now());
 END IF;
 IF (mode NOT IN ('media_list','media_file','manual_file') AND p-'id'<>'{}'::jsonb) OR coalesce(p->>'id','') !~ re THEN RAISE EXCEPTION 'invalid scope' USING ERRCODE='22023'; END IF;
 id_:=(p->>'id')::uuid;
 IF mode='rollup' THEN
  IF NOT EXISTS(SELECT 1 FROM jsonb_array_elements(groups_) v WHERE v->>'id'=id_::text) THEN RAISE EXCEPTION 'not found' USING ERRCODE='P0002'; END IF;
  WITH us AS (SELECT v FROM jsonb_array_elements(units_) v WHERE v->>'groupId'=id_::text),
  rows AS (SELECT jsonb_build_object('unitId',v->>'id','name',v->>'name','linked',v->>'companyId'<>'',
   'openNcs',CASE WHEN v->>'companyId'<>'' THEN (SELECT count(*) FROM auditar_sst.findings f JOIN auditar_sst.inspections i ON i.company_id=f.company_id AND i.id=f.inspection_id AND i.status='published' WHERE f.company_id=nullif(v->>'companyId','')::uuid AND f.status IN ('open','awaiting_validation')) END,
   'publishedInspections',CASE WHEN v->>'companyId'<>'' THEN (SELECT count(*) FROM auditar_sst.inspections i WHERE i.company_id=nullif(v->>'companyId','')::uuid AND i.status='published') END,
   'pendingValidations',CASE WHEN v->>'companyId'<>'' THEN (SELECT count(*) FROM auditar_sst.findings f JOIN auditar_sst.inspections i ON i.company_id=f.company_id AND i.id=f.inspection_id AND i.status='published' WHERE f.company_id=nullif(v->>'companyId','')::uuid AND f.status='awaiting_validation') END,
   'photoEvidence',CASE WHEN v->>'companyId'<>'' THEN (SELECT count(*) FROM auditar_sst.portal_media_links_v1 l JOIN auditar_sst.inspections i ON i.company_id=l.company_id AND i.id=l.inspection_id AND i.legacy_id=l.record_id AND i.status='published' WHERE l.company_id=nullif(v->>'companyId','')::uuid AND l.kind='photo') END,
   'workers',NULL,'trainingExpired',NULL,'opportunities',NULL,'incidentsOpen',NULL,'requestsOpen',NULL,'unsafeActs',NULL,'unsafeConditions',NULL,'cnpj',v->>'cnpj',
   'activities',(SELECT coalesce(jsonb_agg(jsonb_build_object('id',z.id,'type','Vistoria publicada','title',z.title,'date',z.inspected_at,'unitId',v->>'id','unitName',v->>'name') ORDER BY z.inspected_at DESC,z.id),'[]'::jsonb) FROM (SELECT i.id,i.title,i.inspected_at FROM auditar_sst.inspections i WHERE i.company_id=nullif(v->>'companyId','')::uuid AND i.status='published' ORDER BY i.inspected_at DESC,i.id LIMIT 12)z),'improvements','[]'::jsonb) AS item FROM us)
  SELECT coalesce(jsonb_agg(item),'[]'::jsonb) INTO result FROM rows;
  RETURN jsonb_build_object('ok',true,'partial',true,'counts',jsonb_build_object('pendingValidations',(SELECT sum((v->>'pendingValidations')::bigint) FROM jsonb_array_elements(result)v),'photoEvidence',(SELECT sum((v->>'photoEvidence')::bigint) FROM jsonb_array_elements(result)v),'withPublication',(SELECT count(*) FROM jsonb_array_elements(result)v WHERE v->>'linked'='true'),'incidentsOpen',NULL,'requestsOpen',NULL,'trainingExpired',NULL,'unsafeActs',NULL,'unsafeConditions',NULL,'workers',NULL,'opportunities',NULL),'units',result,'recentActivities',(SELECT coalesce(jsonb_agg(x ORDER BY x->>'date' DESC,x->>'id'),'[]'::jsonb) FROM jsonb_array_elements(result)v CROSS JOIN LATERAL jsonb_array_elements(v->'activities')x),'coverage',jsonb_build_object('linked',(SELECT count(*) FROM jsonb_array_elements(result) v WHERE v->>'linked'='true'),'total',jsonb_array_length(result)));
 END IF;
 IF mode NOT IN ('unit','media_list','media_file','manual_file') THEN RAISE EXCEPTION 'invalid mode' USING ERRCODE='22023'; END IF;
 SELECT v INTO allowed FROM jsonb_array_elements(units_) v WHERE v->>'id'=id_::text;
 IF NOT FOUND THEN RAISE EXCEPTION 'not found' USING ERRCODE='P0002'; END IF;
 IF mode='manual_file' THEN
  kind_:=p->>'kind';
  IF kind_ IS NULL OR kind_ NOT IN ('report','evidence') OR p-ARRAY['id','recordId','kind']<>'{}'::jsonb OR coalesce(p->>'recordId','') !~ re
   THEN RAISE EXCEPTION 'invalid manual media' USING ERRCODE='22023'; END IF;
  SELECT jsonb_build_object('ok',true,'id',rec.id,'unitId',rec.unit_id,'groupId',rec.group_id,'mediaId',mf.id,'kind',mf.kind,'filename',mf.filename,'mime',mf.mime,'size',mf.size_bytes,'sha256',mf.sha256,'objectKey',mf.object_key)
   INTO result FROM auditar_sst.original_group_manual_records_v1 rec
   JOIN auditar_sst.original_group_manual_media_v1 mf ON mf.id=rec.current_media_id AND mf.record_id=rec.id AND mf.unit_id=rec.unit_id AND mf.group_id=rec.group_id AND mf.verified_at IS NOT NULL
   WHERE rec.id=(p->>'recordId')::uuid AND rec.unit_id=id_ AND rec.group_id=(allowed->>'groupId')::uuid
    AND rec.scope_company_id IS NOT DISTINCT FROM nullif(allowed->>'companyId','')::uuid AND rec.scope_cnpj=allowed->>'cnpj' AND mf.kind=kind_
    AND ((kind_='report' AND rec.kind='visit' AND rec.status='published') OR (kind_='evidence' AND rec.kind='action' AND rec.status='concluida' AND rec.evidence_status='approved' AND mf.review_status='approved'));
  IF result IS NULL THEN RAISE EXCEPTION 'not found' USING ERRCODE='P0002'; END IF;
  RETURN result;
 END IF;
 IF mode IN ('media_list','media_file') THEN
  kind_:=p->>'kind';
  IF kind_ IS NULL OR kind_ NOT IN ('photo','pdf') OR
    (mode='media_list' AND p-ARRAY['id','kind']<>'{}'::jsonb) OR
    (mode='media_file' AND (p-ARRAY['id','kind','inspectionId','fileId']<>'{}'::jsonb OR coalesce(p->>'inspectionId','') !~ re OR coalesce(p->>'fileId','') !~ re))
  THEN RAISE EXCEPTION 'invalid media' USING ERRCODE='22023'; END IF;
  company_:=nullif(allowed->>'companyId','')::uuid;
  IF company_ IS NULL THEN RAISE EXCEPTION 'not found' USING ERRCODE='P0002'; END IF;
  IF mode='media_file' THEN inspection_:=(p->>'inspectionId')::uuid;file_:=(p->>'fileId')::uuid; END IF;
  lim:=CASE WHEN mode='media_file' THEN 2 WHEN kind_='photo' THEN 121 ELSE 1001 END;
  SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.date DESC,x."inspectionId",x."fileId"),'[]'::jsonb) INTO result FROM (
   SELECT z.id AS "inspectionId",m.asset_id AS "fileId",m.kind,m.mime,coalesce(m.r2_size_bytes,octet_length(m.data)) AS size,m.checksum AS sha256,rr.object_key AS "objectKey",z.title,z.inspected_at AS date
   FROM auditar_sst.inspections z
   JOIN auditar_sst.portal_media_links_v1 l ON l.company_id=z.company_id AND l.inspection_id=z.id AND l.record_id=z.legacy_id
   JOIN auditar_sst.private_media_pilot_v1 m ON m.company_id=l.company_id AND m.record_id=l.record_id AND m.kind=l.kind AND m.asset_id=l.asset_id
   JOIN auditar_sst.r2_shadow_receipts_v1 rr ON rr.company_id=m.company_id AND rr.object_key='companies/'||m.company_id::text||'/inspections/'||m.record_id||'/'||m.kind||'/'||m.asset_id::text||'/'||m.checksum AND rr.sha256=m.checksum AND rr.size_bytes=coalesce(m.r2_size_bytes,octet_length(m.data)) AND rr.verified_at IS NOT NULL
   WHERE z.company_id=company_ AND z.status='published' AND z.legacy_id ~ '^[A-Za-z0-9_-]{1,120}$' AND m.kind=kind_ AND (mode='media_list' OR (z.id=inspection_ AND m.asset_id=file_))
    AND m.checksum ~ '^[0-9a-f]{64}$' AND rr.size_bytes BETWEEN 16 AND 3145728 AND (m.data IS NULL OR encode(sha256(m.data),'hex')=m.checksum)
    AND ((kind_='pdf' AND m.mime='application/pdf') OR (kind_='photo' AND m.mime IN ('image/jpeg','image/png','image/webp')))
   ORDER BY z.inspected_at DESC,z.id,m.asset_id LIMIT lim
  ) x;
  RETURN jsonb_build_object('ok',true,'companyId',company_,'items',result,'limited',mode='media_list' AND jsonb_array_length(result)=lim);
 END IF;
 IF allowed->>'companyId'='' THEN RETURN jsonb_build_object('ok',true,'linked',false,'companies','[]'::jsonb); END IF;
 SELECT jsonb_build_object('id',c.id,'agUnitId',id_,'name',c.name,'cnpj',c.cnpj,'city',c.city,'uf',c.uf,'dataLevel','full','directorReadOnly',true,
  'permissions',jsonb_build_object('indicadores',true,'naoConformidades',true,'acoesCorretivas',true,'relatorios',true,'enviarEvidencia',false,'tratativas',false),
  'summary',jsonb_build_object('inspections',(SELECT count(*) FROM auditar_sst.inspections i WHERE i.company_id=c.id AND i.status='published'),
  'openNcs',(SELECT count(*) FROM auditar_sst.findings f JOIN auditar_sst.inspections i ON i.company_id=f.company_id AND i.id=f.inspection_id AND i.status='published' WHERE f.company_id=c.id AND f.status IN ('open','awaiting_validation')),
  'overdueNcs',(SELECT count(*) FROM auditar_sst.findings f JOIN auditar_sst.inspections i ON i.company_id=f.company_id AND i.id=f.inspection_id AND i.status='published' WHERE f.company_id=c.id AND f.status='open' AND f.due_at<now()),
  'resolvedNcs',(SELECT count(*) FROM auditar_sst.findings f JOIN auditar_sst.inspections i ON i.company_id=f.company_id AND i.id=f.inspection_id AND i.status='published' WHERE f.company_id=c.id AND f.status='resolved')),
  'trainingSummary',jsonb_build_object('current',NULL,'expired',NULL,'pending',NULL,'total',NULL),
  'nonConformities',(SELECT coalesce(jsonb_agg(to_jsonb(x)),'[]'::jsonb) FROM (SELECT f.id,f.title,f.description,f.recommendation,f.priority,CASE f.status WHEN 'open' THEN 'PENDENTE' WHEN 'awaiting_validation' THEN 'AGUARDANDO VALIDACAO' WHEN 'resolved' THEN 'RESOLVIDA' END status,f.due_at AS "dueDate",i.site FROM auditar_sst.findings f JOIN auditar_sst.inspections i ON i.company_id=f.company_id AND i.id=f.inspection_id AND i.status='published' WHERE f.company_id=c.id AND f.status IN ('open','awaiting_validation','resolved') ORDER BY f.updated_at DESC,f.id LIMIT 200)x),
  'inspections',(SELECT coalesce(jsonb_agg(to_jsonb(x)),'[]'::jsonb) FROM (SELECT i.id,i.title,i.site,i.inspected_at AS date,i.status FROM auditar_sst.inspections i WHERE i.company_id=c.id AND i.status='published' ORDER BY i.inspected_at DESC,i.id LIMIT 200)x))
 INTO co FROM auditar_sst.companies c WHERE c.id=(allowed->>'companyId')::uuid AND c.active AND NOT EXISTS(SELECT 1 FROM auditar_sst.original_panel_archive_v1 z WHERE z.company_id=c.id AND z.archived);
 IF co IS NULL THEN RAISE EXCEPTION 'not found' USING ERRCODE='P0002'; END IF;
 RETURN jsonb_build_object('ok',true,'linked',true,'companies',jsonb_build_array(co),'partial',true);
END
$function$;
REVOKE ALL ON FUNCTION auditar_sst.original_director_v1(text,jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION auditar_sst.original_director_v1(text,jsonb) TO auditar_sst_api;
COMMIT;
