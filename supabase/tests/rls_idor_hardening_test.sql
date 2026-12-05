-- RLS / IDOR hardening tests for migrations 0001–0003 (Issue #22).
-- Covers User B UPDATE/DELETE isolation, RPC grant lockdown, and report IDOR.
-- Expects 0001_schema_and_rls.sql, 0002_rpc_and_cron.sql, and
-- 0003_rls_hardening_and_grants.sql to already be applied.
-- Runs inside a transaction and rolls back.

BEGIN;

DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
        CREATE ROLE authenticated NOLOGIN;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
        CREATE ROLE anon NOLOGIN;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'service_role') THEN
        CREATE ROLE service_role NOLOGIN BYPASSRLS;
    END IF;
END;
$$;

-- Re-apply grants from 0003 so this file is self-contained after role creation.
GRANT USAGE ON SCHEMA public TO authenticated, anon, service_role;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE
    public.profiles, public.workspaces, public.workspace_members,
    public.orders, public.staples
TO authenticated;
GRANT EXECUTE ON FUNCTION
    public.is_workspace_member(UUID),
    public.create_workspace_with_member(TEXT, TEXT, NUMERIC, INT, TEXT),
    public.join_workspace_by_code(TEXT),
    public.list_my_workspaces(),
    public.purchase_order(UUID, UUID, NUMERIC, NUMERIC),
    public.get_reports_summary(TEXT, TEXT),
    public.get_consumption_report(TEXT)
TO authenticated;
REVOKE ALL ON FUNCTION public._build_workspace_json(UUID) FROM PUBLIC, authenticated, anon;
REVOKE ALL ON FUNCTION public.run_daily_recurring_renewal() FROM PUBLIC, authenticated, anon;
GRANT EXECUTE ON FUNCTION public._build_workspace_json(UUID) TO service_role;
GRANT EXECUTE ON FUNCTION public.run_daily_recurring_renewal() TO service_role;

INSERT INTO auth.users (id, email, raw_user_meta_data)
VALUES
    ('11111111-1111-1111-1111-111111111111', 'alice@example.com', '{"display_name": "Alice"}'::jsonb),
    ('22222222-2222-2222-2222-222222222222', 'bob@example.com', '{"display_name": "Bob"}'::jsonb);

INSERT INTO public.workspaces (id, name, type, budget_amount, renewal_day, invite_code, created_by)
VALUES (
    'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa',
    'Alice Home',
    'recurring',
    1000.00,
    1,
    'ALICE1',
    '11111111-1111-1111-1111-111111111111'
);

INSERT INTO public.workspace_members (workspace_id, user_id)
VALUES ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', '11111111-1111-1111-1111-111111111111');

INSERT INTO public.staples (id, workspace_id, name, default_qty, created_by)
VALUES (
    'cccccccc-cccc-cccc-cccc-cccccccccccc',
    'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa',
    'Milk',
    1,
    '11111111-1111-1111-1111-111111111111'
);

INSERT INTO public.orders (
    id, workspace_id, billing_cycle, name, status, quantity, unit_price,
    purchased_by, purchased_at, created_by
)
VALUES (
    'dddddddd-dddd-dddd-dddd-dddddddddddd',
    'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa',
    to_char(now() AT TIME ZONE 'UTC', 'YYYY-MM'),
    'Milk',
    'purchased',
    2,
    20.00,
    '11111111-1111-1111-1111-111111111111',
    now(),
    '11111111-1111-1111-1111-111111111111'
);

-- ---------------------------------------------------------------------------
-- User B: cannot UPDATE/DELETE Alice's workspace, order, or staple
-- ---------------------------------------------------------------------------
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', '22222222-2222-2222-2222-222222222222', true);

DO $$
DECLARE
    v_updated INT;
BEGIN
    UPDATE public.workspaces
    SET name = 'Hijacked'
    WHERE id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa';
    GET DIAGNOSTICS v_updated = ROW_COUNT;
    IF v_updated <> 0 THEN
        RAISE EXCEPTION 'User B should not UPDATE Alice workspace (rows=%)', v_updated;
    END IF;

    DELETE FROM public.workspaces
    WHERE id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa';
    GET DIAGNOSTICS v_updated = ROW_COUNT;
    IF v_updated <> 0 THEN
        RAISE EXCEPTION 'User B should not DELETE Alice workspace (rows=%)', v_updated;
    END IF;

    UPDATE public.orders
    SET name = 'Hijacked Order'
    WHERE id = 'dddddddd-dddd-dddd-dddd-dddddddddddd';
    GET DIAGNOSTICS v_updated = ROW_COUNT;
    IF v_updated <> 0 THEN
        RAISE EXCEPTION 'User B should not UPDATE Alice order (rows=%)', v_updated;
    END IF;

    DELETE FROM public.orders
    WHERE id = 'dddddddd-dddd-dddd-dddd-dddddddddddd';
    GET DIAGNOSTICS v_updated = ROW_COUNT;
    IF v_updated <> 0 THEN
        RAISE EXCEPTION 'User B should not DELETE Alice order (rows=%)', v_updated;
    END IF;

    UPDATE public.staples
    SET name = 'Hijacked Staple'
    WHERE id = 'cccccccc-cccc-cccc-cccc-cccccccccccc';
    GET DIAGNOSTICS v_updated = ROW_COUNT;
    IF v_updated <> 0 THEN
        RAISE EXCEPTION 'User B should not UPDATE Alice staple (rows=%)', v_updated;
    END IF;

    DELETE FROM public.staples
    WHERE id = 'cccccccc-cccc-cccc-cccc-cccccccccccc';
    GET DIAGNOSTICS v_updated = ROW_COUNT;
    IF v_updated <> 0 THEN
        RAISE EXCEPTION 'User B should not DELETE Alice staple (rows=%)', v_updated;
    END IF;

    -- Reports IDOR: Bob sees empty summary / consumption.
    IF jsonb_array_length(public.get_reports_summary(NULL, NULL) -> 'workspaces') <> 0 THEN
        RAISE EXCEPTION 'Reports summary leaked Alice workspaces to Bob';
    END IF;
    IF jsonb_array_length(public.get_consumption_report(NULL) -> 'items') <> 0 THEN
        RAISE EXCEPTION 'Consumption report leaked Alice items to Bob';
    END IF;
END;
$$;

-- ---------------------------------------------------------------------------
-- Alice still sees her data after Bob's failed mutations
-- ---------------------------------------------------------------------------
SELECT set_config('request.jwt.claim.sub', '11111111-1111-1111-1111-111111111111', true);

DO $$
DECLARE
    v_name TEXT;
    v_summary JSONB;
BEGIN
    SELECT name INTO v_name FROM public.workspaces
    WHERE id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa';
    IF v_name <> 'Alice Home' THEN
        RAISE EXCEPTION 'Alice workspace name corrupted: %', v_name;
    END IF;

    v_summary := public.get_reports_summary(NULL, NULL);
    IF jsonb_array_length(v_summary -> 'workspaces') <> 1 THEN
        RAISE EXCEPTION 'Alice should see 1 workspace in reports, got %', v_summary;
    END IF;
END;
$$;

-- ---------------------------------------------------------------------------
-- Internal helpers must not be executable as authenticated
-- ---------------------------------------------------------------------------
DO $$
BEGIN
    BEGIN
        PERFORM public._build_workspace_json('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa');
        RAISE EXCEPTION 'authenticated must not EXECUTE _build_workspace_json';
    EXCEPTION
        WHEN insufficient_privilege THEN NULL;
    END;

    BEGIN
        PERFORM public.run_daily_recurring_renewal();
        RAISE EXCEPTION 'authenticated must not EXECUTE run_daily_recurring_renewal';
    EXCEPTION
        WHEN insufficient_privilege THEN NULL;
    END;
END;
$$;

RESET ROLE;

ROLLBACK;
