CREATE OR REPLACE FUNCTION auditar_sst.original_global_agenda_v1(lo date,hi date) RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog','auditar_sst' AS $fn$
DECLARE a uuid:=auditar_sst.actor_id(); result jsonb;
BEGIN
 IF a IS NULL OR coalesce(auditar_sst.panel_session_v1()->>'role','')<>'admin' THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF lo IS NULL OR hi IS NULL OR hi<=lo OR hi-lo>42 OR lo<'2000-01-01' OR hi>'2100-01-01' THEN RAISE EXCEPTION 'invalid period' USING ERRCODE='22023'; END IF;
 WITH allowed AS (
 SELECT c.id,c.name FROM auditar_sst.companies c WHERE c.active AND auditar_sst.staff_access(a,c.id) AND NOT EXISTS(SELECT 1 FROM auditar_sst.original_panel_archive_v1 z WHERE z.company_id=c.id AND z.archived)
 ), scoped AS (
 SELECT v.id,v.company_id AS "companyId",co.name AS "companyName",v.technician_id AS "technicianId",i.display_name AS "technicianName",v.title,v.starts_at AS "startsAt",v.ends_at AS "endsAt",v.status,
 EXISTS(SELECT 1 FROM auditar_sst.original_visit_agenda_v1 x JOIN allowed ac ON ac.id=x.company_id WHERE v.status='scheduled' AND v.technician_id IS NOT NULL AND x.technician_id=v.technician_id AND x.status='scheduled' AND (x.company_id,x.id)<>(v.company_id,v.id) AND tstzrange(x.starts_at,x.ends_at,'[)')&&tstzrange(v.starts_at,v.ends_at,'[)')) conflict
 FROM allowed co JOIN auditar_sst.original_visit_agenda_v1 v ON v.company_id=co.id LEFT JOIN auditar_sst.identities i ON i.id=v.technician_id
 WHERE v.starts_at<(hi::timestamp AT TIME ZONE 'America/Fortaleza') AND v.ends_at>(lo::timestamp AT TIME ZONE 'America/Fortaleza')
 ), limited AS (SELECT * FROM scoped ORDER BY "startsAt",id LIMIT 2000),
 counts AS (SELECT status,count(*) n FROM scoped GROUP BY status)
 SELECT jsonb_build_object('ok',true,'from',lo,'to',hi,'generatedAt',now(),'total',(SELECT count(*) FROM scoped),'limited',(SELECT count(*)>2000 FROM scoped),'counts',coalesce((SELECT jsonb_object_agg(status,n) FROM counts),'{}'::jsonb),'conflicts',(SELECT count(*) FROM scoped WHERE conflict),
 'events',coalesce((SELECT jsonb_agg(to_jsonb(q) ORDER BY q."startsAt",q.id) FROM limited q),'[]'::jsonb),
 'companies',coalesce((SELECT jsonb_agg(to_jsonb(co) ORDER BY co.name,co.id) FROM allowed co),'[]'::jsonb),
 'technicians',coalesce((SELECT jsonb_agg(jsonb_build_object('id',i.id,'name',i.display_name) ORDER BY i.display_name,i.id) FROM auditar_sst.identities i JOIN auditar_sst.legacy_user_access l ON l.identity_id=i.id AND l.legacy_active AND l.legacy_role='tecnico' WHERE i.active AND EXISTS(SELECT 1 FROM allowed co WHERE auditar_sst.staff_access(i.id,co.id))),'[]'::jsonb)) INTO result;
 RETURN result;
END $fn$;

REVOKE ALL ON FUNCTION auditar_sst.original_global_agenda_v1(date,date) FROM PUBLIC;

GRANT EXECUTE ON FUNCTION auditar_sst.original_global_agenda_v1(date,date) TO auditar_sst_api;
