-- RLS Smoke Test for 0001_schema_and_rls.sql
-- Simulates two authenticated users (User A and User B) via request.jwt.claim.sub.
-- Expects the schema migration 0001_schema_and_rls.sql to already be applied.
-- Runs inside a transaction and rolls back at the end so it leaves no test data.

BEGIN;

-- Ensure an authenticated role exists for RLS enforcement (non-superuser).
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
        CREATE ROLE authenticated NOLOGIN;
    END IF;
END;
$$;

GRANT USAGE ON SCHEMA public TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public TO authenticated;
GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA public TO authenticated;

-- 1. Seed two users via auth.users and verify handle_new_user trigger populates public.profiles.
INSERT INTO auth.users (id, email, raw_user_meta_data)
VALUES
    ('11111111-1111-1111-1111-111111111111', 'usera@example.com', '{"display_name": "User A"}'::jsonb),
    ('22222222-2222-2222-2222-222222222222', 'userb@example.com', '{}'::jsonb);

DO $$
DECLARE
    v_count INT;
    v_name_a TEXT;
    v_name_b TEXT;
BEGIN
    SELECT count(*) INTO v_count
    FROM public.profiles
    WHERE id IN (
        '11111111-1111-1111-1111-111111111111',
        '22222222-2222-2222-2222-222222222222'
    );
    IF v_count <> 2 THEN
        RAISE EXCEPTION 'Expected 2 auto-created profiles, got %', v_count;
    END IF;

    SELECT display_name INTO v_name_a FROM public.profiles WHERE id = '11111111-1111-1111-1111-111111111111';
    SELECT display_name INTO v_name_b FROM public.profiles WHERE id = '22222222-2222-2222-2222-222222222222';
    IF v_name_a <> 'User A' OR v_name_b <> '' THEN
        RAISE EXCEPTION 'Unexpected profile display_name values: A=%, B=%', v_name_a, v_name_b;
    END IF;
END;
$$;

-- Seed a recurring workspace and a one_time workspace owned by User A, with User A as member.
INSERT INTO public.workspaces (id, name, type, budget_amount, renewal_day, invite_code, created_by)
VALUES (
    'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa',
    'Home Groceries',
    'recurring',
    5000.00,
    1,
    'HOME01',
    '11111111-1111-1111-1111-111111111111'
);

INSERT INTO public.workspaces (id, name, type, budget_amount, active_month, invite_code, created_by)
VALUES (
    'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb',
    'Eid Trip',
    'one_time',
    2500.00,
    '2026-04',
    'TRIP01',
    '11111111-1111-1111-1111-111111111111'
);

INSERT INTO public.workspace_members (workspace_id, user_id)
VALUES
    ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', '11111111-1111-1111-1111-111111111111'),
    ('bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb', '11111111-1111-1111-1111-111111111111');

-- 2. Switch to authenticated role as User A.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', '11111111-1111-1111-1111-111111111111', true);

-- User A can see only their own profile, both workspaces, and can create staples/orders on recurring workspace.
DO $$
DECLARE
    v_cnt INT;
    v_staple_id UUID;
    v_total NUMERIC(12, 2);
BEGIN
    SELECT count(*) INTO v_cnt FROM public.profiles;
    IF v_cnt <> 1 THEN
        RAISE EXCEPTION 'User A should see exactly 1 profile, got %', v_cnt;
    END IF;

    SELECT count(*) INTO v_cnt FROM public.workspaces;
    IF v_cnt <> 2 THEN
        RAISE EXCEPTION 'User A should see 2 workspaces, got %', v_cnt;
    END IF;

    -- Create staple on recurring workspace (should succeed).
    INSERT INTO public.staples (workspace_id, name, default_qty, created_by)
    VALUES ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'Milk', 2, '11111111-1111-1111-1111-111111111111')
    RETURNING id INTO v_staple_id;

    -- Create pending order from staple (should succeed).
    INSERT INTO public.orders (workspace_id, billing_cycle, name, status, staple_id, created_by)
    VALUES ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', '2026-04', 'Milk', 'pending', v_staple_id, '11111111-1111-1111-1111-111111111111');

    -- Mark order purchased and verify generated total_price.
    UPDATE public.orders
    SET status = 'purchased',
        quantity = 2.5,
        unit_price = 40.00,
        purchased_by = '11111111-1111-1111-1111-111111111111',
        purchased_at = now()
    WHERE staple_id = v_staple_id
    RETURNING total_price INTO v_total;

    IF v_total <> 100.00 THEN
        RAISE EXCEPTION 'Expected total_price 100.00, got %', v_total;
    END IF;

    -- Staple on one_time workspace must fail (RLS or trigger).
    BEGIN
        INSERT INTO public.staples (workspace_id, name, created_by)
        VALUES ('bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb', 'Snacks', '11111111-1111-1111-1111-111111111111');
        RAISE EXCEPTION 'Expected staple insert on one_time workspace to fail';
    EXCEPTION
        WHEN insufficient_privilege OR raise_exception THEN
            NULL; -- expected
    END;
END;
$$;

-- 3. Switch to User B and verify complete isolation (0 rows visible, writes rejected by RLS).
SELECT set_config('request.jwt.claim.sub', '22222222-2222-2222-2222-222222222222', true);

DO $$
DECLARE
    v_cnt INT;
BEGIN
    SELECT count(*) INTO v_cnt FROM public.profiles;
    IF v_cnt <> 1 THEN
        RAISE EXCEPTION 'User B should see only their own profile, got %', v_cnt;
    END IF;

    SELECT count(*) INTO v_cnt FROM public.workspaces;
    IF v_cnt <> 0 THEN
        RAISE EXCEPTION 'User B should see 0 workspaces, got %', v_cnt;
    END IF;

    SELECT count(*) INTO v_cnt FROM public.workspace_members;
    IF v_cnt <> 0 THEN
        RAISE EXCEPTION 'User B should see 0 workspace_members, got %', v_cnt;
    END IF;

    SELECT count(*) INTO v_cnt FROM public.orders;
    IF v_cnt <> 0 THEN
        RAISE EXCEPTION 'User B should see 0 orders, got %', v_cnt;
    END IF;

    SELECT count(*) INTO v_cnt FROM public.staples;
    IF v_cnt <> 0 THEN
        RAISE EXCEPTION 'User B should see 0 staples, got %', v_cnt;
    END IF;

    -- User B cannot insert an order into User A's workspace.
    BEGIN
        INSERT INTO public.orders (workspace_id, billing_cycle, name, created_by)
        VALUES ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', '2026-04', 'Intruder Item', '22222222-2222-2222-2222-222222222222');
        RAISE EXCEPTION 'Expected RLS violation when User B inserts order into User A workspace';
    EXCEPTION
        WHEN insufficient_privilege THEN
            NULL; -- expected RLS violation (42501)
    END;

    -- User B cannot insert a staple into User A's workspace.
    BEGIN
        INSERT INTO public.staples (workspace_id, name, created_by)
        VALUES ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'Intruder Staple', '22222222-2222-2222-2222-222222222222');
        RAISE EXCEPTION 'Expected RLS violation when User B inserts staple into User A workspace';
    EXCEPTION
        WHEN insufficient_privilege THEN
            NULL; -- expected RLS violation (42501)
    END;
END;
$$;

ROLLBACK;
