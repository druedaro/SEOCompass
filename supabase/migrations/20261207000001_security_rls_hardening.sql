-- ============================================================================
-- SEOCompass AppSec Hardening Migration
-- Enables strict Row Level Security (RLS) across all live application tables
-- and prevents IDOR via project_id, team_id, project_url_id, or user_id.
-- ============================================================================

-- 1. Enable RLS on every live application table
ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.teams ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.team_members ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.projects ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.project_urls ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.tasks ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.content_audits ENABLE ROW LEVEL SECURITY;

-- Ensure anon role has no direct table privileges
REVOKE ALL ON TABLE public.profiles FROM anon;
REVOKE ALL ON TABLE public.teams FROM anon;
REVOKE ALL ON TABLE public.team_members FROM anon;
REVOKE ALL ON TABLE public.projects FROM anon;
REVOKE ALL ON TABLE public.project_urls FROM anon;
REVOKE ALL ON TABLE public.tasks FROM anon;
REVOKE ALL ON TABLE public.content_audits FROM anon;

-- Grant table privileges to authenticated (enforced by RLS below)
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.profiles TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.teams TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.team_members TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.projects TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.project_urls TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.tasks TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.content_audits TO authenticated;

-- 2. Drop all pre-existing policies on protected tables so no permissive
--    dashboard policies (e.g. USING (true)) remain active.
DO $$
DECLARE
  pol RECORD;
BEGIN
  FOR pol IN
    SELECT schemaname, tablename, policyname
    FROM pg_policies
    WHERE schemaname = 'public'
      AND tablename IN (
        'profiles',
        'teams',
        'team_members',
        'projects',
        'project_urls',
        'tasks',
        'content_audits'
      )
  LOOP
    EXECUTE format(
      'DROP POLICY IF EXISTS %I ON %I.%I',
      pol.policyname,
      pol.schemaname,
      pol.tablename
    );
  END LOOP;
END $$;

-- 3. SECURITY DEFINER helper functions (prevents infinite RLS recursion & search_path hijacking)
CREATE OR REPLACE FUNCTION public.is_team_member(p_team_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.team_members tm
    WHERE tm.team_id = p_team_id
      AND tm.user_id = auth.uid()
  );
$$;

CREATE OR REPLACE FUNCTION public.is_team_owner(p_team_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.teams t
    WHERE t.id = p_team_id
      AND t.user_id = auth.uid()
  );
$$;

CREATE OR REPLACE FUNCTION public.can_access_project(p_project_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.projects p
    JOIN public.team_members tm ON tm.team_id = p.team_id
    WHERE p.id = p_project_id
      AND tm.user_id = auth.uid()
  );
$$;

CREATE OR REPLACE FUNCTION public.is_project_team_owner(p_project_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.projects p
    JOIN public.teams t ON t.id = p.team_id
    WHERE p.id = p_project_id
      AND t.user_id = auth.uid()
  );
$$;

REVOKE ALL ON FUNCTION public.is_team_member(UUID) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.is_team_owner(UUID) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.can_access_project(UUID) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.is_project_team_owner(UUID) FROM PUBLIC;

GRANT EXECUTE ON FUNCTION public.is_team_member(UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION public.is_team_owner(UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_access_project(UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION public.is_project_team_owner(UUID) TO authenticated;

-- Safe keep-alive RPC that touches no user/table data
CREATE OR REPLACE FUNCTION public.keep_alive()
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = public
AS $$
  SELECT true;
$$;

REVOKE ALL ON FUNCTION public.keep_alive() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.keep_alive() TO anon, authenticated;

-- ============================================================================
-- 4. PROFILES POLICIES
-- ============================================================================
CREATE POLICY "Users can view own or teammate profiles"
  ON public.profiles FOR SELECT
  TO authenticated
  USING (
    auth.uid() = user_id
    OR EXISTS (
      SELECT 1
      FROM public.team_members tm_target
      JOIN public.team_members tm_self ON tm_self.team_id = tm_target.team_id
      WHERE tm_target.user_id = profiles.user_id
        AND tm_self.user_id = auth.uid()
    )
  );

CREATE POLICY "Users can insert own profile"
  ON public.profiles FOR INSERT
  TO authenticated
  WITH CHECK (auth.uid() = user_id);

CREATE POLICY "Users can update own profile"
  ON public.profiles FOR UPDATE
  TO authenticated
  USING (auth.uid() = user_id)
  WITH CHECK (auth.uid() = user_id);

-- ============================================================================
-- 5. TEAMS POLICIES
-- ============================================================================
CREATE POLICY "Users can view teams they belong to"
  ON public.teams FOR SELECT
  TO authenticated
  USING (auth.uid() = user_id OR public.is_team_member(id));

CREATE POLICY "Users can create teams"
  ON public.teams FOR INSERT
  TO authenticated
  WITH CHECK (auth.uid() = user_id);

CREATE POLICY "Team creators can update teams"
  ON public.teams FOR UPDATE
  TO authenticated
  USING (auth.uid() = user_id)
  WITH CHECK (auth.uid() = user_id);

CREATE POLICY "Team creators can delete teams"
  ON public.teams FOR DELETE
  TO authenticated
  USING (auth.uid() = user_id);

-- ============================================================================
-- 6. TEAM_MEMBERS POLICIES
-- ============================================================================
CREATE POLICY "Users can view team members of their teams"
  ON public.team_members FOR SELECT
  TO authenticated
  USING (public.is_team_member(team_id));

CREATE POLICY "Team creators can add members"
  ON public.team_members FOR INSERT
  TO authenticated
  WITH CHECK (public.is_team_owner(team_id));

CREATE POLICY "Team creators can remove members or members can leave"
  ON public.team_members FOR DELETE
  TO authenticated
  USING (
    public.is_team_owner(team_id)
    OR (auth.uid() = user_id AND NOT public.is_team_owner(team_id))
  );

-- ============================================================================
-- 7. PROJECTS POLICIES
-- ============================================================================
CREATE POLICY "Users can view team projects"
  ON public.projects FOR SELECT
  TO authenticated
  USING (public.is_team_member(team_id));

CREATE POLICY "Team members can create projects"
  ON public.projects FOR INSERT
  TO authenticated
  WITH CHECK (public.is_team_member(team_id));

CREATE POLICY "Team members can update projects"
  ON public.projects FOR UPDATE
  TO authenticated
  USING (public.is_team_member(team_id))
  WITH CHECK (public.is_team_member(team_id));

CREATE POLICY "Team creators can delete projects"
  ON public.projects FOR DELETE
  TO authenticated
  USING (public.is_team_owner(team_id));

-- ============================================================================
-- 8. PROJECT_URLS POLICIES (Prevents IDOR via project_id or urlId)
-- ============================================================================
CREATE POLICY "Team members can view project URLs"
  ON public.project_urls FOR SELECT
  TO authenticated
  USING (public.can_access_project(project_id));

CREATE POLICY "Team members can insert project URLs"
  ON public.project_urls FOR INSERT
  TO authenticated
  WITH CHECK (public.can_access_project(project_id));

CREATE POLICY "Team members can update project URLs"
  ON public.project_urls FOR UPDATE
  TO authenticated
  USING (public.can_access_project(project_id))
  WITH CHECK (public.can_access_project(project_id));

CREATE POLICY "Team members can delete project URLs"
  ON public.project_urls FOR DELETE
  TO authenticated
  USING (public.can_access_project(project_id));

-- ============================================================================
-- 9. TASKS POLICIES (Prevents IDOR via project_id, taskId, or assigned_to)
-- ============================================================================
CREATE POLICY "Team members can view project tasks"
  ON public.tasks FOR SELECT
  TO authenticated
  USING (public.can_access_project(project_id));

CREATE POLICY "Team members can insert project tasks"
  ON public.tasks FOR INSERT
  TO authenticated
  WITH CHECK (
    public.can_access_project(project_id)
    AND (
      assigned_to IS NULL
      OR EXISTS (
        SELECT 1
        FROM public.projects p
        JOIN public.team_members tm ON tm.team_id = p.team_id
        WHERE p.id = tasks.project_id
          AND tm.user_id = tasks.assigned_to
      )
    )
  );

CREATE POLICY "Team members can update project tasks"
  ON public.tasks FOR UPDATE
  TO authenticated
  USING (public.can_access_project(project_id))
  WITH CHECK (
    public.can_access_project(project_id)
    AND (
      assigned_to IS NULL
      OR EXISTS (
        SELECT 1
        FROM public.projects p
        JOIN public.team_members tm ON tm.team_id = p.team_id
        WHERE p.id = tasks.project_id
          AND tm.user_id = tasks.assigned_to
      )
    )
  );

CREATE POLICY "Team members can delete project tasks"
  ON public.tasks FOR DELETE
  TO authenticated
  USING (public.can_access_project(project_id));

-- ============================================================================
-- 10. CONTENT_AUDITS POLICIES (Prevents IDOR via project_id or project_url_id)
-- ============================================================================
CREATE POLICY "Team members can view project audits"
  ON public.content_audits FOR SELECT
  TO authenticated
  USING (public.can_access_project(project_id));

CREATE POLICY "Team members can insert project audits"
  ON public.content_audits FOR INSERT
  TO authenticated
  WITH CHECK (
    public.can_access_project(project_id)
    AND EXISTS (
      SELECT 1
      FROM public.project_urls pu
      WHERE pu.id = content_audits.project_url_id
        AND pu.project_id = content_audits.project_id
    )
  );

CREATE POLICY "Team owners can delete project audits"
  ON public.content_audits FOR DELETE
  TO authenticated
  USING (public.is_project_team_owner(project_id));
