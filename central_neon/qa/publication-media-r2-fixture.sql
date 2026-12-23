\set ON_ERROR_STOP on
-- Stand-in for R2 receipt verification. Real R2 is not contacted.
INSERT INTO auditar_sst.private_media_pilot_v1(company_id,record_id,kind,asset_id,mime,checksum,data,created_by)
SELECT 'aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa',r,k,u::uuid,m,encode(sha256(b),'hex'),b,'cccccccc-cccc-4ccc-accc-cccccccccccc'
FROM (VALUES
 ('final','pdf','44444444-4444-4444-8444-444444444444','application/pdf',convert_to('%PDF-1.4 QA synthetic report','UTF8')),
 ('final','photo','55555555-5555-4555-8555-555555555555','image/jpeg',decode('ffd8ffe00102ffd9','hex')),
 ('final','signature','66666666-6666-4666-8666-666666666666','image/png',decode('89504e470d0a1a0a','hex')),
 ('draft','pdf','77777777-7777-4777-8777-777777777777','application/pdf',convert_to('%PDF-1.4 QA draft','UTF8')),
 ('final','pdf','88888888-8888-4888-8888-888888888888','application/pdf',convert_to('%PDF-1.4 QA not replicated','UTF8'))
) x(r,k,u,m,b);
CREATE FUNCTION auditar_sst.r2_shadow_receipt_v1(c uuid,family text,r text,aid uuid,fid uuid,k text,mode text,h text,n integer)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO pg_catalog,auditar_sst AS $$
DECLARE p auditar_sst.private_media_pilot_v1%ROWTYPE;
BEGIN
 IF family<>'internal' OR mode<>'recover' OR NOT auditar_sst.private_media_allowed_v1(c,r) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 SELECT * INTO p FROM auditar_sst.private_media_pilot_v1 WHERE company_id=c AND record_id=r AND kind=k AND asset_id=aid;
 IF NOT FOUND OR aid='88888888-8888-4888-8888-888888888888' THEN RAISE EXCEPTION 'verified receipt required' USING ERRCODE='23514'; END IF;
 RETURN jsonb_build_object('ok',true,'provider','cloudflare-r2','verified',true,'companyId',c,'recordId',r,'kind',k,'assetId',aid,'sha256',p.checksum);
END $$;
REVOKE ALL ON FUNCTION auditar_sst.r2_shadow_receipt_v1(uuid,text,text,uuid,uuid,text,text,text,integer) FROM PUBLIC;
