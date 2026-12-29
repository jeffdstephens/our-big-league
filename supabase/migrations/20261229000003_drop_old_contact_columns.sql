-- Drop the old contact columns from teams, now replaced by team_contacts.
-- PERMANENT. Run only after the team_contacts code is live and admin login has been checked.

BEGIN;

DO $$
BEGIN
  IF EXISTS (
    SELECT 1
    FROM public.teams AS teams
    LEFT JOIN public.team_contacts AS contacts ON contacts.team_id = teams.id
    WHERE contacts.team_id IS NULL
      AND (teams.owner_email IS NOT NULL OR teams.owner_phone IS NOT NULL)
  ) THEN
    RAISE EXCEPTION 'Some teams have contact details missing from team_contacts. Nothing was changed.';
  END IF;
END $$;

DROP TRIGGER sync_team_contacts ON public.teams;
DROP FUNCTION private.sync_team_contacts();

ALTER TABLE public.teams
  DROP COLUMN owner_email,
  DROP COLUMN owner_phone;

NOTIFY pgrst, 'reload schema';

COMMIT;
