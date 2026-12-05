-- Verification Test for 0002_rpc_and_cron.sql
-- Tests atomic workspace RPCs, purchase_order bounds/IDOR, reports isolation,
-- and run_daily_recurring_renewal() idempotency & non-staple exclusion.
-- Runs inside a transaction and rolls back at the end so it leaves no test data.

BEGIN;

-- Ensure authenticated role exists (non-superuser) for RLS & RPC enforcement.
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
        CREATE ROLE authenticated NOLOGIN;
    END IF;
END;
$$;

GRANT USAGE ON SCHEMA public TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public TO authenticated;
GRANT EXECUTE ON FUNCTION
    public.is_workspace_member(UUID),
    public.create_workspace_with_member(TEXT, TEXT, NUMERIC, INT, TEXT),
    public.join_workspace_by_code(TEXT),
    public.list_my_workspaces(),
    public.purchase_order(UUID, UUID, NUMERIC, NUMERIC),
    public.get_reports_summary(TEXT, TEXT),
    public.get_consumption_report(TEXT)
TO authenticated;

-- Seed 3 users via auth.users (handle_new_user trigger populates public.profiles).
INSERT INTO auth.users (id, email, raw_user_meta_data)
VALUES
    ('11111111-1111-1111-1111-111111111111', 'alice@example.com', '{"display_name": "Alice"}'::jsonb),
    ('22222222-2222-2222-2222-222222222222', 'bob@example.com', '{"display_name": "Bob"}'::jsonb),
    ('33333333-3333-3333-3333-333333333333', 'charlie@example.com', '{"display_name": "Charlie"}'::jsonb);

-- ---------------------------------------------------------------------------
-- 1. Alice creates recurring & one_time workspaces; Bob joins via invite code
-- ---------------------------------------------------------------------------
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', '11111111-1111-1111-1111-111111111111', true);

DO $$
DECLARE
    v_ws_rec    JSONB;
    v_ws_one    JSONB;
    v_ws_id     UUID;
    v_code      TEXT;
    v_order_id  UUID;
    v_order2_id UUID;
    v_res       JSONB;
    v_cycle     TEXT := to_char(now() AT TIME ZONE 'UTC', 'YYYY-MM');
BEGIN
    -- Create recurring workspace
    v_ws_rec := public.create_workspace_with_member('Home Groceries', 'recurring', 500.00, 15);
    v_ws_id  := (v_ws_rec ->> 'id')::UUID;
    v_code   := v_ws_rec ->> 'invite_code';

    IF char_length(v_code) <> 8 THEN
        RAISE EXCEPTION 'Expected 8-char invite_code, got %', v_code;
    END IF;
    IF (v_ws_rec ->> 'spent_amount') <> '0.00'
        OR (v_ws_rec ->> 'remaining_budget') <> '500.00'
        OR (v_ws_rec ->> 'pending_count')::INT <> 0
        OR (v_ws_rec ->> 'purchased_count')::INT <> 0
        OR (v_ws_rec ->> 'member_count')::INT <> 1 THEN
        RAISE EXCEPTION 'Unexpected initial workspace summary: %', v_ws_rec;
    END IF;

    -- Create one_time workspace
    v_ws_one := public.create_workspace_with_member('Eid Party', 'one_time', 250.00, NULL);
    IF (v_ws_one ->> 'type') <> 'one_time' OR (v_ws_one ->> 'renewal_day') IS NOT NULL THEN
        RAISE EXCEPTION 'Unexpected one_time workspace: %', v_ws_one;
    END IF;

    -- Validation: recurring without renewal_day must fail
    BEGIN
        PERFORM public.create_workspace_with_member('Bad WS', 'recurring', 100.00, NULL);
        RAISE EXCEPTION 'Expected INVALID_RENEWAL_DAY';
    EXCEPTION
        WHEN invalid_parameter_value THEN NULL;
    END;

    -- Create 2 pending orders in Home Groceries
    INSERT INTO public.orders (workspace_id, billing_cycle, name, status, created_by)
    VALUES (v_ws_id, v_cycle, 'Milk', 'pending', '11111111-1111-1111-1111-111111111111')
    RETURNING id INTO v_order_id;

    INSERT INTO public.orders (workspace_id, billing_cycle, name, status, created_by)
    VALUES (v_ws_id, v_cycle, 'Bread', 'pending', '11111111-1111-1111-1111-111111111111')
    RETURNING id INTO v_order2_id;

    -- Numeric overflow rejection in purchase_order
    BEGIN
        PERFORM public.purchase_order(v_order_id, v_ws_id, 999999999.000, 999999.00);
        RAISE EXCEPTION 'Expected NUMERIC_OVERFLOW to fail';
    EXCEPTION
        WHEN numeric_value_out_of_range THEN NULL;
    END;

    -- Purchase Milk: 2.500 * 40.00 = 100.00
    v_res := public.purchase_order(v_order_id, v_ws_id, 2.5, 40.00);
    IF (v_res -> 'order' ->> 'status') <> 'purchased'
        OR (v_res -> 'order' ->> 'total_price') <> '100.00'
        OR (v_res -> 'order' ->> 'price') <> '40.00'
        OR (v_res -> 'workspace' ->> 'spent_amount') <> '100.00'
        OR (v_res -> 'workspace' ->> 'remaining_budget') <> '400.00'
        OR (v_res -> 'workspace' ->> 'pending_count')::INT <> 1
        OR (v_res -> 'workspace' ->> 'purchased_count')::INT <> 1 THEN
        RAISE EXCEPTION 'Unexpected purchase_order result: %', v_res;
    END IF;

    -- Store workspace id & invite code in session settings for Bob & Charlie tests
    PERFORM set_config('app.test_ws_id', v_ws_id::TEXT, true);
    PERFORM set_config('app.test_invite_code', v_code, true);
    PERFORM set_config('app.test_order2_id', v_order2_id::TEXT, true);
END;
$$;

-- ---------------------------------------------------------------------------
-- 2. Bob joins via invite code (and tests invalid code + list_my_workspaces)
-- ---------------------------------------------------------------------------
SELECT set_config('request.jwt.claim.sub', '22222222-2222-2222-2222-222222222222', true);

DO $$
DECLARE
    v_code   TEXT := current_setting('app.test_invite_code');
    v_joined JSONB;
    v_list   JSONB;
BEGIN
    -- Invalid invite code must raise INVALID_INVITE_CODE
    BEGIN
        PERFORM public.join_workspace_by_code('ZZZZ9999');
        RAISE EXCEPTION 'Expected INVALID_INVITE_CODE';
    EXCEPTION
        WHEN no_data_found THEN NULL;
    END;

    -- Valid join (lowercase + whitespace normalized)
    v_joined := public.join_workspace_by_code('  ' || lower(v_code) || '  ');
    IF (v_joined ->> 'member_count')::INT <> 2 THEN
        RAISE EXCEPTION 'Expected member_count = 2 after Bob joins, got %', v_joined;
    END IF;

    -- Idempotent re-join
    v_joined := public.join_workspace_by_code(v_code);
    IF (v_joined ->> 'member_count')::INT <> 2 THEN
        RAISE EXCEPTION 'Expected member_count = 2 on idempotent re-join, got %', v_joined;
    END IF;

    -- list_my_workspaces includes co-member Alice's display_name & email
    v_list := public.list_my_workspaces();
    IF jsonb_array_length(v_list) <> 1
        OR jsonb_array_length(v_list -> 0 -> 'members') <> 2 THEN
        RAISE EXCEPTION 'Unexpected list_my_workspaces for Bob: %', v_list;
    END IF;
END;
$$;

-- ---------------------------------------------------------------------------
-- 3. Charlie (non-member): IDOR rejection on purchase_order & zero reports data
-- ---------------------------------------------------------------------------
SELECT set_config('request.jwt.claim.sub', '33333333-3333-3333-3333-333333333333', true);

DO $$
DECLARE
    v_ws_id     UUID := current_setting('app.test_ws_id')::UUID;
    v_order2_id UUID := current_setting('app.test_order2_id')::UUID;
    v_summary   JSONB;
    v_consump   JSONB;
BEGIN
    -- IDOR: Charlie cannot purchase an order in Alice's workspace
    BEGIN
        PERFORM public.purchase_order(v_order2_id, v_ws_id, 1, 10.00);
        RAISE EXCEPTION 'Expected FORBIDDEN when non-member calls purchase_order';
    EXCEPTION
        WHEN insufficient_privilege THEN NULL;
    END;

    -- Reports isolation: Charlie sees 0 spend and 0 workspaces/items
    v_summary := public.get_reports_summary(NULL, NULL);
    IF (v_summary ->> 'total_spent') <> '0.00'
        OR jsonb_array_length(v_summary -> 'workspaces') <> 0 THEN
        RAISE EXCEPTION 'Reports summary leaked data to Charlie: %', v_summary;
    END IF;

    v_consump := public.get_consumption_report(NULL);
    IF jsonb_array_length(v_consump -> 'items') <> 0 THEN
        RAISE EXCEPTION 'Consumption report leaked data to Charlie: %', v_consump;
    END IF;
END;
$$;

-- ---------------------------------------------------------------------------
-- 4. Alice verifies reports summary & consumption report
-- ---------------------------------------------------------------------------
SELECT set_config('request.jwt.claim.sub', '11111111-1111-1111-1111-111111111111', true);

DO $$
DECLARE
    v_summary JSONB;
    v_consump JSONB;
BEGIN
    v_summary := public.get_reports_summary(NULL, NULL);
    IF (v_summary ->> 'total_spent') <> '100.00'
        OR jsonb_array_length(v_summary -> 'workspaces') <> 2 THEN
        RAISE EXCEPTION 'Unexpected reports summary for Alice: %', v_summary;
    END IF;

    v_consump := public.get_consumption_report(NULL);
    IF jsonb_array_length(v_consump -> 'items') <> 1
        OR (v_consump -> 'items' -> 0 ->> 'name') <> 'Milk'
        OR (v_consump -> 'items' -> 0 ->> 'quantity_total') <> '2.500'
        OR (v_consump -> 'items' -> 0 ->> 'spend_total') <> '100.00'
        OR (v_consump -> 'items' -> 0 ->> 'purchase_count')::INT <> 1 THEN
        RAISE EXCEPTION 'Unexpected consumption report for Alice: %', v_consump;
    END IF;
END;
$$;

-- ---------------------------------------------------------------------------
-- 5. Daily recurring renewal idempotency & non-staple exclusion (as superuser)
-- ---------------------------------------------------------------------------
RESET ROLE;

DO $$
DECLARE
    v_today_day   INT  := extract(day FROM (now() AT TIME ZONE 'UTC'))::INT;
    v_cycle       TEXT := to_char(now() AT TIME ZONE 'UTC', 'YYYY-MM');
    v_ws_id       UUID;
    v_run1        JSONB;
    v_run2        JSONB;
    v_new_orders  INT;
    v_active_mon  TEXT;
BEGIN
    -- Create a recurring workspace whose renewal_day is today (UTC)
    INSERT INTO public.workspaces (name, type, budget_amount, renewal_day, active_month, invite_code, created_by)
    VALUES ('Cron Test WS', 'recurring', 300.00, v_today_day, '2025-01', 'CRONTEST', '11111111-1111-1111-1111-111111111111')
    RETURNING id INTO v_ws_id;

    INSERT INTO public.workspace_members (workspace_id, user_id)
    VALUES (v_ws_id, '11111111-1111-1111-1111-111111111111');

    -- Add 2 staples
    INSERT INTO public.staples (workspace_id, name, default_qty, created_by)
    VALUES
        (v_ws_id, 'Eggs', 1, '11111111-1111-1111-1111-111111111111'),
        (v_ws_id, 'Coffee', 1, '11111111-1111-1111-1111-111111111111');

    -- Add non-staple ad-hoc pending & purchased orders in an earlier cycle
    INSERT INTO public.orders (workspace_id, billing_cycle, name, status, created_by)
    VALUES (v_ws_id, '2025-01', 'Ad-hoc Pending', 'pending', '11111111-1111-1111-1111-111111111111');

    INSERT INTO public.orders (workspace_id, billing_cycle, name, status, quantity, unit_price, purchased_by, purchased_at, created_by)
    VALUES (v_ws_id, '2025-01', 'Ad-hoc Purchased', 'purchased', 1, 25.00, '11111111-1111-1111-1111-111111111111', now(), '11111111-1111-1111-1111-111111111111');

    -- First run: should create exactly 2 staple orders and update active_month
    v_run1 := public.run_daily_recurring_renewal();
    IF (v_run1 ->> 'cycle') <> v_cycle
        OR (v_run1 ->> 'orders_created')::INT <> 2 THEN
        RAISE EXCEPTION 'Unexpected first renewal result: %', v_run1;
    END IF;

    SELECT active_month INTO v_active_mon FROM public.workspaces WHERE id = v_ws_id;
    IF v_active_mon <> v_cycle THEN
        RAISE EXCEPTION 'Expected active_month = %, got %', v_cycle, v_active_mon;
    END IF;

    -- Verify only staple orders exist in v_cycle (no non-staple carryover)
    SELECT COUNT(*)::INT INTO v_new_orders
    FROM public.orders
    WHERE workspace_id = v_ws_id
      AND billing_cycle = v_cycle;

    IF v_new_orders <> 2 THEN
        RAISE EXCEPTION 'Expected exactly 2 staple orders in %, got %', v_cycle, v_new_orders;
    END IF;

    -- Second run: idempotent, 0 duplicates created
    v_run2 := public.run_daily_recurring_renewal();
    IF (v_run2 ->> 'orders_created')::INT <> 0 THEN
        RAISE EXCEPTION 'Expected 0 orders_created on second renewal run, got %', v_run2;
    END IF;
END;
$$;

ROLLBACK;
