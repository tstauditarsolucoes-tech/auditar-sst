CREATE OR REPLACE FUNCTION auditar_sst.cipa_staff_overview_v1(c uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO pg_catalog,auditar_sst AS $$
DECLARE a uuid:=auditar_sst.actor_id(); elections jsonb; mandates jsonb;
BEGIN
 IF a IS NULL OR NOT auditar_sst.staff_access(a,c) OR NOT coalesce(auditar_sst.company_role(c) IN ('technician','auditar_admin'),false) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 SELECT coalesce(jsonb_agg(to_jsonb(e) ORDER BY e."opensAt" DESC,e.id),'[]'::jsonb) INTO elections FROM (
  SELECT id,title,status,opens_at AS "opensAt",closes_at AS "closesAt",
   (SELECT count(*) FROM auditar_sst.cipa_ballot_candidates x WHERE x.election_id=b.id) AS candidates
  FROM auditar_sst.cipa_ballot_elections b WHERE company_id=c ORDER BY opens_at DESC,id LIMIT 100
 ) e;
 SELECT coalesce(jsonb_agg(to_jsonb(m) ORDER BY m."endsOn" DESC,m."mandateId"),'[]'::jsonb) INTO mandates FROM (
  SELECT mandate_id AS "mandateId",mandate_title AS title,starts_on AS "startsOn",ends_on AS "endsOn",
   count(*) FILTER (WHERE active) AS "activeLinks"
  FROM auditar_sst.cipa_member_links WHERE company_id=c
  GROUP BY mandate_id,mandate_title,starts_on,ends_on ORDER BY ends_on DESC,mandate_id LIMIT 100
 ) m;
 RETURN jsonb_build_object('ok',true,'elections',elections,'mandateLinks',mandates,'limit',100,'source','existing_neon_records');
END $$;

REVOKE ALL ON FUNCTION auditar_sst.cipa_staff_overview_v1(uuid) FROM PUBLIC;

GRANT EXECUTE ON FUNCTION auditar_sst.cipa_staff_overview_v1(uuid) TO auditar_sst_api;
