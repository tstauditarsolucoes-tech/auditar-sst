-- Rollback of 20261228-cipa-member-invite.sql. Pending invitations are
-- discarded. Members already accepted keep their identity, mandate link and
-- profile, which the existing Minha CIPA functions already manage.
BEGIN;
DROP FUNCTION IF EXISTS auditar_sst.cipa_member_invite_v1(text,uuid,jsonb);
DROP TABLE IF EXISTS auditar_sst.cipa_member_invites_v1;
COMMIT;
