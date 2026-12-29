-- Limit writes to league admins, and photo changes to the owner who uploaded them.
-- Previously any signed-in account could edit league data and approved_owners.is_admin.
-- Public read policies are unchanged. No app deploy is needed.

BEGIN;

-- Helpers live outside the public schema so they are not exposed as API endpoints.
CREATE SCHEMA IF NOT EXISTS private;
REVOKE ALL ON SCHEMA private FROM PUBLIC;
GRANT USAGE ON SCHEMA private TO authenticated;

-- approved_owners ids for the signed-in user, matched on confirmed email.
CREATE OR REPLACE FUNCTION private.current_owner_ids()
RETURNS SETOF uuid
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $$
  SELECT owners.id
  FROM auth.users AS users
  JOIN public.teams AS teams ON lower(teams.owner_email) = lower(users.email)
  JOIN public.approved_owners AS owners ON owners.team_id = teams.id
  WHERE users.id = auth.uid()
    AND users.email_confirmed_at IS NOT NULL
$$;

CREATE OR REPLACE FUNCTION private.is_admin()
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.approved_owners AS owners
    WHERE owners.is_admin
      AND owners.id IN (SELECT private.current_owner_ids())
  )
$$;

REVOKE ALL ON FUNCTION private.current_owner_ids(), private.is_admin() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION private.current_owner_ids(), private.is_admin() TO authenticated;

-- Policies are OR'd together, so every existing write policy has to go.
DO $$
DECLARE
  existing record;
BEGIN
  FOR existing IN
    SELECT tablename, policyname
    FROM pg_policies
    WHERE schemaname = 'public'
      AND cmd <> 'SELECT'
      AND tablename IN (
        'approved_owners', 'draft_locations', 'draft_photos', 'draft_positions',
        'seasons', 'team_aliases', 'team_lineage', 'teams'
      )
  LOOP
    EXECUTE format('DROP POLICY %I ON public.%I', existing.policyname, existing.tablename);
  END LOOP;
END $$;

-- Admin-only writes. Deletes are allowed only where the app performs them.
CREATE POLICY "Admin insert" ON public.teams FOR INSERT TO authenticated WITH CHECK ((SELECT private.is_admin()));
CREATE POLICY "Admin update" ON public.teams FOR UPDATE TO authenticated USING ((SELECT private.is_admin())) WITH CHECK ((SELECT private.is_admin()));

CREATE POLICY "Admin update" ON public.approved_owners FOR UPDATE TO authenticated USING ((SELECT private.is_admin())) WITH CHECK ((SELECT private.is_admin()));

CREATE POLICY "Admin insert" ON public.seasons FOR INSERT TO authenticated WITH CHECK ((SELECT private.is_admin()));
CREATE POLICY "Admin update" ON public.seasons FOR UPDATE TO authenticated USING ((SELECT private.is_admin())) WITH CHECK ((SELECT private.is_admin()));

CREATE POLICY "Admin insert" ON public.draft_locations FOR INSERT TO authenticated WITH CHECK ((SELECT private.is_admin()));
CREATE POLICY "Admin update" ON public.draft_locations FOR UPDATE TO authenticated USING ((SELECT private.is_admin())) WITH CHECK ((SELECT private.is_admin()));

CREATE POLICY "Admin insert" ON public.team_lineage FOR INSERT TO authenticated WITH CHECK ((SELECT private.is_admin()));
CREATE POLICY "Admin update" ON public.team_lineage FOR UPDATE TO authenticated USING ((SELECT private.is_admin())) WITH CHECK ((SELECT private.is_admin()));

CREATE POLICY "Admin insert" ON public.team_aliases FOR INSERT TO authenticated WITH CHECK ((SELECT private.is_admin()));
CREATE POLICY "Admin update" ON public.team_aliases FOR UPDATE TO authenticated USING ((SELECT private.is_admin())) WITH CHECK ((SELECT private.is_admin()));
CREATE POLICY "Admin delete" ON public.team_aliases FOR DELETE TO authenticated USING ((SELECT private.is_admin()));

CREATE POLICY "Admin insert" ON public.draft_positions FOR INSERT TO authenticated WITH CHECK ((SELECT private.is_admin()));
CREATE POLICY "Admin update" ON public.draft_positions FOR UPDATE TO authenticated USING ((SELECT private.is_admin())) WITH CHECK ((SELECT private.is_admin()));
CREATE POLICY "Admin delete" ON public.draft_positions FOR DELETE TO authenticated USING ((SELECT private.is_admin()));

-- Owners add and remove their own photos.
CREATE POLICY "Owner insert own" ON public.draft_photos FOR INSERT TO authenticated WITH CHECK (uploaded_by IN (SELECT private.current_owner_ids()));
CREATE POLICY "Owner delete own" ON public.draft_photos FOR DELETE TO authenticated USING (uploaded_by IN (SELECT private.current_owner_ids()));
CREATE POLICY "Admin update" ON public.draft_photos FOR UPDATE TO authenticated USING ((SELECT private.is_admin())) WITH CHECK ((SELECT private.is_admin()));

-- Roll everything back if no existing admin could sign in and pass the new check.
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1
    FROM auth.users AS users
    JOIN public.teams AS teams ON lower(teams.owner_email) = lower(users.email)
    JOIN public.approved_owners AS owners ON owners.team_id = teams.id
    WHERE owners.is_admin AND users.email_confirmed_at IS NOT NULL
  ) THEN
    RAISE EXCEPTION 'No confirmed account matches an admin owner. Nothing was changed.';
  END IF;
END $$;

COMMIT;
