-- Copy owner email and phone into team_contacts, which only admins and the owner can read.
-- Safe to run while the old code is live: a trigger keeps the copy in step with teams.

BEGIN;

CREATE TABLE public.team_contacts (
  team_id uuid PRIMARY KEY REFERENCES public.teams(id) ON DELETE CASCADE,
  email text CHECK (email = lower(btrim(email)) AND email <> ''),
  phone text
);

CREATE INDEX idx_team_contacts_email ON public.team_contacts(email);

ALTER TABLE public.team_contacts ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.team_contacts FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT, UPDATE ON public.team_contacts TO authenticated;
GRANT ALL ON public.team_contacts TO service_role;

INSERT INTO public.team_contacts (team_id, email, phone)
SELECT id, nullif(lower(btrim(owner_email)), ''), nullif(btrim(owner_phone), '')
FROM public.teams;

-- Same helper as before, now matching on team_contacts.
CREATE OR REPLACE FUNCTION private.current_owner_ids()
RETURNS SETOF uuid
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $$
  SELECT owners.id
  FROM auth.users AS users
  JOIN public.team_contacts AS contacts ON contacts.email = lower(users.email)
  JOIN public.approved_owners AS owners ON owners.team_id = contacts.team_id
  WHERE users.id = auth.uid()
    AND users.email_confirmed_at IS NOT NULL
$$;

CREATE POLICY "Admin or own read" ON public.team_contacts FOR SELECT TO authenticated
USING (
  (SELECT private.is_admin())
  OR team_id IN (
    SELECT owners.team_id
    FROM public.approved_owners AS owners
    WHERE owners.id IN (SELECT private.current_owner_ids())
  )
);
CREATE POLICY "Admin insert" ON public.team_contacts FOR INSERT TO authenticated WITH CHECK ((SELECT private.is_admin()));
CREATE POLICY "Admin update" ON public.team_contacts FOR UPDATE TO authenticated USING ((SELECT private.is_admin())) WITH CHECK ((SELECT private.is_admin()));

-- Temporary: carries edits made by the old admin screen. Removed by the next migration.
CREATE FUNCTION private.sync_team_contacts()
RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
  IF TG_OP = 'INSERT'
    OR NEW.owner_email IS DISTINCT FROM OLD.owner_email
    OR NEW.owner_phone IS DISTINCT FROM OLD.owner_phone
  THEN
    INSERT INTO public.team_contacts (team_id, email, phone)
    VALUES (NEW.id, nullif(lower(btrim(NEW.owner_email)), ''), nullif(btrim(NEW.owner_phone), ''))
    ON CONFLICT (team_id) DO UPDATE SET email = EXCLUDED.email, phone = EXCLUDED.phone;
  END IF;
  RETURN NULL;
END $$;

REVOKE ALL ON FUNCTION private.sync_team_contacts() FROM PUBLIC;

CREATE TRIGGER sync_team_contacts
AFTER INSERT OR UPDATE ON public.teams
FOR EACH ROW EXECUTE FUNCTION private.sync_team_contacts();

-- Roll everything back if no existing admin would pass the new check.
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1
    FROM auth.users AS users
    JOIN public.team_contacts AS contacts ON contacts.email = lower(users.email)
    JOIN public.approved_owners AS owners ON owners.team_id = contacts.team_id
    WHERE owners.is_admin AND users.email_confirmed_at IS NOT NULL
  ) THEN
    RAISE EXCEPTION 'No confirmed account matches an admin owner. Nothing was changed.';
  END IF;
END $$;

NOTIFY pgrst, 'reload schema';

COMMIT;
