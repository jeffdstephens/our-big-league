-- "Before User Created" auth hook: only approved owners' emails can create an account.
-- After running this, enable it under Authentication > Hooks, then turn signups on.

BEGIN;

-- Runs as supabase_auth_admin, so it gets only the reads it needs.
CREATE OR REPLACE FUNCTION public.hook_require_invited_email(event jsonb)
RETURNS jsonb
LANGUAGE plpgsql STABLE SET search_path = ''
AS $$
BEGIN
  IF EXISTS (
    SELECT 1
    FROM public.team_contacts AS contacts
    JOIN public.approved_owners AS owners ON owners.team_id = contacts.team_id
    WHERE contacts.email = lower(event->'user'->>'email')
  ) THEN
    RETURN '{}'::jsonb;
  END IF;

  RETURN jsonb_build_object('error', jsonb_build_object(
    'http_code', 403,
    'message', 'Your email is not authorized for this league'
  ));
END $$;

REVOKE EXECUTE ON FUNCTION public.hook_require_invited_email(jsonb) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.hook_require_invited_email(jsonb) TO supabase_auth_admin;

GRANT USAGE ON SCHEMA public TO supabase_auth_admin;
GRANT SELECT (team_id, email) ON public.team_contacts TO supabase_auth_admin;
GRANT SELECT (team_id) ON public.approved_owners TO supabase_auth_admin;

DROP POLICY IF EXISTS "Auth hook read" ON public.team_contacts;
CREATE POLICY "Auth hook read" ON public.team_contacts FOR SELECT TO supabase_auth_admin USING (true);
DROP POLICY IF EXISTS "Auth hook read" ON public.approved_owners;
CREATE POLICY "Auth hook read" ON public.approved_owners FOR SELECT TO supabase_auth_admin USING (true);

COMMIT;
