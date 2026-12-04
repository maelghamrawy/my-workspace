-- My Workspace — RLS hardening, API role grants, and RPC lockdown
-- Issue: #22 ([Supabase 6/6] security/QA audit follow-ups)
--
-- Findings addressed (see docs/SUPABASE_SETUP.md § Security / RLS Audit):
-- 1. Tables/RPCs lacked explicit GRANTs for the `authenticated` role; local
--    SQL tests papered over this with session GRANTs. PostgREST requires them.
-- 2. FORCE ROW LEVEL SECURITY was not set, so the table owner could bypass RLS.
-- 3. Client RPCs were executable by PUBLIC/anon; lock to `authenticated`.
-- 4. Internal helpers could still be callable by API roles after REVOKE PUBLIC.

BEGIN;

-- ---------------------------------------------------------------------------
-- 1. FORCE RLS on tenant tables (owner still needs BYPASSRLS / security definer)
-- ---------------------------------------------------------------------------

ALTER TABLE public.profiles FORCE ROW LEVEL SECURITY;
ALTER TABLE public.workspaces FORCE ROW LEVEL SECURITY;
ALTER TABLE public.workspace_members FORCE ROW LEVEL SECURITY;
ALTER TABLE public.orders FORCE ROW LEVEL SECURITY;
ALTER TABLE public.staples FORCE ROW LEVEL SECURITY;

-- ---------------------------------------------------------------------------
-- 2. Schema + table privileges for Supabase API roles (when present)
-- ---------------------------------------------------------------------------

REVOKE ALL ON ALL TABLES IN SCHEMA public FROM PUBLIC;
REVOKE ALL ON ALL SEQUENCES IN SCHEMA public FROM PUBLIC;

DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
        EXECUTE 'GRANT USAGE ON SCHEMA public TO authenticated';
        EXECUTE $g$
            GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE
                public.profiles,
                public.workspaces,
                public.workspace_members,
                public.orders,
                public.staples
            TO authenticated
        $g$;
    END IF;

    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
        EXECUTE 'GRANT USAGE ON SCHEMA public TO anon';
        EXECUTE $g$
            REVOKE ALL ON TABLE
                public.profiles,
                public.workspaces,
                public.workspace_members,
                public.orders,
                public.staples
            FROM anon
        $g$;
    END IF;

    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'service_role') THEN
        EXECUTE 'GRANT USAGE ON SCHEMA public TO service_role';
        EXECUTE $g$
            GRANT ALL ON TABLE
                public.profiles,
                public.workspaces,
                public.workspace_members,
                public.orders,
                public.staples
            TO service_role
        $g$;
    END IF;
END;
$$;

-- ---------------------------------------------------------------------------
-- 3. RPC execute grants — authenticated only for client RPCs
-- ---------------------------------------------------------------------------

REVOKE ALL ON FUNCTION public.is_workspace_member(UUID) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.create_workspace_with_member(TEXT, TEXT, NUMERIC, INT) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.join_workspace_by_code(TEXT) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.list_my_workspaces() FROM PUBLIC;
REVOKE ALL ON FUNCTION public.purchase_order(UUID, UUID, NUMERIC, NUMERIC) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.get_reports_summary(TEXT, TEXT) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.get_consumption_report(TEXT) FROM PUBLIC;

REVOKE ALL ON FUNCTION public._build_workspace_json(UUID) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.run_daily_recurring_renewal() FROM PUBLIC;
REVOKE ALL ON FUNCTION public.set_updated_at() FROM PUBLIC;
REVOKE ALL ON FUNCTION public.handle_new_user() FROM PUBLIC;
REVOKE ALL ON FUNCTION public.enforce_staple_on_recurring() FROM PUBLIC;

DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
        EXECUTE 'GRANT EXECUTE ON FUNCTION public.is_workspace_member(UUID) TO authenticated';
        EXECUTE 'GRANT EXECUTE ON FUNCTION public.create_workspace_with_member(TEXT, TEXT, NUMERIC, INT) TO authenticated';
        EXECUTE 'GRANT EXECUTE ON FUNCTION public.join_workspace_by_code(TEXT) TO authenticated';
        EXECUTE 'GRANT EXECUTE ON FUNCTION public.list_my_workspaces() TO authenticated';
        EXECUTE 'GRANT EXECUTE ON FUNCTION public.purchase_order(UUID, UUID, NUMERIC, NUMERIC) TO authenticated';
        EXECUTE 'GRANT EXECUTE ON FUNCTION public.get_reports_summary(TEXT, TEXT) TO authenticated';
        EXECUTE 'GRANT EXECUTE ON FUNCTION public.get_consumption_report(TEXT) TO authenticated';

        EXECUTE 'REVOKE ALL ON FUNCTION public._build_workspace_json(UUID) FROM authenticated';
        EXECUTE 'REVOKE ALL ON FUNCTION public.run_daily_recurring_renewal() FROM authenticated';
    END IF;

    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
        EXECUTE 'REVOKE ALL ON FUNCTION public.is_workspace_member(UUID) FROM anon';
        EXECUTE 'REVOKE ALL ON FUNCTION public.create_workspace_with_member(TEXT, TEXT, NUMERIC, INT) FROM anon';
        EXECUTE 'REVOKE ALL ON FUNCTION public.join_workspace_by_code(TEXT) FROM anon';
        EXECUTE 'REVOKE ALL ON FUNCTION public.list_my_workspaces() FROM anon';
        EXECUTE 'REVOKE ALL ON FUNCTION public.purchase_order(UUID, UUID, NUMERIC, NUMERIC) FROM anon';
        EXECUTE 'REVOKE ALL ON FUNCTION public.get_reports_summary(TEXT, TEXT) FROM anon';
        EXECUTE 'REVOKE ALL ON FUNCTION public.get_consumption_report(TEXT) FROM anon';
        EXECUTE 'REVOKE ALL ON FUNCTION public._build_workspace_json(UUID) FROM anon';
        EXECUTE 'REVOKE ALL ON FUNCTION public.run_daily_recurring_renewal() FROM anon';
    END IF;

    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'service_role') THEN
        EXECUTE 'GRANT EXECUTE ON FUNCTION public.is_workspace_member(UUID) TO service_role';
        EXECUTE 'GRANT EXECUTE ON FUNCTION public.create_workspace_with_member(TEXT, TEXT, NUMERIC, INT) TO service_role';
        EXECUTE 'GRANT EXECUTE ON FUNCTION public.join_workspace_by_code(TEXT) TO service_role';
        EXECUTE 'GRANT EXECUTE ON FUNCTION public.list_my_workspaces() TO service_role';
        EXECUTE 'GRANT EXECUTE ON FUNCTION public.purchase_order(UUID, UUID, NUMERIC, NUMERIC) TO service_role';
        EXECUTE 'GRANT EXECUTE ON FUNCTION public.get_reports_summary(TEXT, TEXT) TO service_role';
        EXECUTE 'GRANT EXECUTE ON FUNCTION public.get_consumption_report(TEXT) TO service_role';
        EXECUTE 'GRANT EXECUTE ON FUNCTION public._build_workspace_json(UUID) TO service_role';
        EXECUTE 'GRANT EXECUTE ON FUNCTION public.run_daily_recurring_renewal() TO service_role';
    END IF;
END;
$$;

COMMIT;
