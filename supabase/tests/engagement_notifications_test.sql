-- Verification for 0007_engagement_notifications.sql
-- Budget thresholds + dedupe, new-order enqueue, preferences RLS, weekly enqueue.
-- Runs inside a transaction and rolls back.

BEGIN;

DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
        CREATE ROLE authenticated NOLOGIN;
    END IF;
END;
$$;

GRANT USAGE ON SCHEMA public TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public TO authenticated;
REVOKE ALL ON TABLE public.notification_outbox FROM authenticated;

GRANT EXECUTE ON FUNCTION
    public.is_workspace_member(UUID),
    public.create_workspace_with_member(TEXT, TEXT, NUMERIC, INT, TEXT),
    public.join_workspace_by_code(TEXT),
    public.list_my_workspaces(),
    public.purchase_order(UUID, UUID, NUMERIC, NUMERIC),
    public.get_reports_summary(TEXT, TEXT),
    public.get_consumption_report(TEXT)
TO authenticated;

INSERT INTO auth.users (id, email, raw_user_meta_data)
VALUES
    ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'alice@example.com', '{"display_name": "Alice"}'::jsonb),
    ('bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb', 'bob@example.com', '{"display_name": "Bob"}'::jsonb),
    ('cccccccc-cccc-cccc-cccc-cccccccccccc', 'cara@example.com', '{"display_name": "Cara"}'::jsonb);

DO $$
BEGIN
    IF (
        SELECT COUNT(*) FROM public.notification_preferences
        WHERE user_id IN (
            'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa',
            'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb',
            'cccccccc-cccc-cccc-cccc-cccccccccccc'
        )
    ) <> 3 THEN
        RAISE EXCEPTION 'Expected default notification_preferences for 3 users';
    END IF;
END;
$$;

-- ---------------------------------------------------------------------------
-- Alice creates workspace + purchases that cross thresholds
-- ---------------------------------------------------------------------------
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', true);

DO $$
DECLARE
    v_ws    JSONB;
    v_ws_id UUID;
    v_cycle TEXT := to_char(now() AT TIME ZONE 'UTC', 'YYYY-MM');
    v_order UUID;
    v_code  TEXT;
BEGIN
    v_ws := public.create_workspace_with_member('Budget Home', 'recurring', 100.00, 10);
    v_ws_id := (v_ws ->> 'id')::UUID;
    v_code := v_ws ->> 'invite_code';
    PERFORM set_config('app.test_ws_id', v_ws_id::TEXT, true);
    PERFORM set_config('app.test_invite_code', v_code, true);
    PERFORM set_config('app.test_cycle', v_cycle, true);

    INSERT INTO public.orders (
        workspace_id, billing_cycle, name, status, quantity, unit_price,
        purchased_by, purchased_at, created_by
    ) VALUES (
        v_ws_id, v_cycle, 'Item80', 'purchased', 1, 80.00,
        'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', now(),
        'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'
    );

    INSERT INTO public.orders (
        workspace_id, billing_cycle, name, status, quantity, unit_price,
        purchased_by, purchased_at, created_by
    ) VALUES (
        v_ws_id, v_cycle, 'ItemOver', 'purchased', 1, 30.00,
        'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', now(),
        'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'
    );

    INSERT INTO public.orders (workspace_id, billing_cycle, name, status, created_by)
    VALUES (v_ws_id, v_cycle, 'Milk', 'pending', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa')
    RETURNING id INTO v_order;
    PERFORM set_config('app.test_order_id', v_order::TEXT, true);
END;
$$;

RESET ROLE;

-- Outbox assertions as table owner / superuser (clients have no policies).
DO $$
DECLARE
    v_ws_id UUID := current_setting('app.test_ws_id')::UUID;
    v_cycle TEXT := current_setting('app.test_cycle');
    v_order UUID := current_setting('app.test_order_id')::UUID;
    v_count INT;
    v_row   public.notification_outbox%ROWTYPE;
BEGIN
    SELECT COUNT(*) INTO v_count
    FROM public.notification_outbox
    WHERE dedupe_key = format('budget:%s:%s:80', v_ws_id, v_cycle);
    IF v_count <> 1 THEN
        RAISE EXCEPTION 'Expected one 80%% budget outbox row, got %', v_count;
    END IF;

    SELECT COUNT(*) INTO v_count
    FROM public.notification_outbox
    WHERE dedupe_key = format('budget:%s:%s:exceeded', v_ws_id, v_cycle);
    IF v_count <> 1 THEN
        RAISE EXCEPTION 'Expected one exceeded alert, got %', v_count;
    END IF;

    PERFORM public.evaluate_budget_alerts(v_ws_id);
    SELECT COUNT(*) INTO v_count
    FROM public.notification_outbox
    WHERE kind = 'budget_threshold'
      AND payload ->> 'workspace_id' = v_ws_id::TEXT;
    IF v_count <> 2 THEN
        RAISE EXCEPTION 'Budget alerts must stay at 2 after re-eval, got %', v_count;
    END IF;

    SELECT * INTO v_row
    FROM public.notification_outbox
    WHERE dedupe_key = format('new_order:%s', v_order);
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Expected new_order outbox row';
    END IF;
    IF (v_row.payload ->> 'created_by') <> 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa' THEN
        RAISE EXCEPTION 'new_order payload missing created_by';
    END IF;

    PERFORM public.enqueue_notification(
        'new_order',
        format('new_order:%s', v_order),
        '{"noop": true}'::jsonb
    );
    SELECT COUNT(*) INTO v_count
    FROM public.notification_outbox
    WHERE dedupe_key = format('new_order:%s', v_order);
    IF v_count <> 1 THEN
        RAISE EXCEPTION 'new_order dedupe failed, count=%', v_count;
    END IF;
END;
$$;

-- ---------------------------------------------------------------------------
-- Preferences RLS
-- ---------------------------------------------------------------------------
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb', true);

DO $$
DECLARE
    v_code TEXT := current_setting('app.test_invite_code');
    v_cnt  INT;
BEGIN
    PERFORM public.join_workspace_by_code(v_code);

    UPDATE public.notification_preferences
    SET budget_alert = FALSE, new_order = FALSE, weekly_summary = TRUE
    WHERE user_id = 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb';

    SELECT COUNT(*) INTO v_cnt
    FROM public.notification_preferences
    WHERE user_id = 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb'
      AND budget_alert = FALSE
      AND new_order = FALSE;
    IF v_cnt <> 1 THEN
        RAISE EXCEPTION 'Bob failed to update own preferences';
    END IF;

    SELECT COUNT(*) INTO v_cnt
    FROM public.notification_preferences
    WHERE user_id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa';
    IF v_cnt <> 0 THEN
        RAISE EXCEPTION 'Bob must not read Alice notification_preferences';
    END IF;

    UPDATE public.notification_preferences
    SET budget_alert = FALSE
    WHERE user_id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa';
    GET DIAGNOSTICS v_cnt = ROW_COUNT;
    IF v_cnt <> 0 THEN
        RAISE EXCEPTION 'Bob must not update Alice preferences';
    END IF;

    BEGIN
        PERFORM COUNT(*) FROM public.notification_outbox;
        RAISE EXCEPTION 'authenticated must not have table privilege on notification_outbox';
    EXCEPTION
        WHEN insufficient_privilege THEN
            NULL; -- expected: REVOKE ALL + no RLS policies
    END;
END;
$$;

RESET ROLE;

-- ---------------------------------------------------------------------------
-- Weekly summary enqueue
-- ---------------------------------------------------------------------------
UPDATE public.profiles
SET fcm_token = 'token-alice', locale = 'en-US'
WHERE id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa';

UPDATE public.profiles
SET fcm_token = 'token-bob', locale = 'ar-EG'
WHERE id = 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb';

UPDATE public.notification_preferences
SET weekly_summary = FALSE
WHERE user_id = 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb';

DO $$
DECLARE
    v_res  JSONB;
    v_cnt  INT;
    v_week TEXT := to_char(now() AT TIME ZONE 'UTC', 'IYYY-"W"IW');
BEGIN
    v_res := public.enqueue_weekly_summaries();
    IF (v_res ->> 'enqueued')::INT <> 1 THEN
        RAISE EXCEPTION 'Expected 1 weekly enqueue (Alice only), got %', v_res;
    END IF;

    SELECT COUNT(*) INTO v_cnt
    FROM public.notification_outbox
    WHERE dedupe_key = format(
        'weekly:%s:%s',
        'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa',
        v_week
    );
    IF v_cnt <> 1 THEN
        RAISE EXCEPTION 'Missing weekly outbox for Alice';
    END IF;

    v_res := public.enqueue_weekly_summaries();
    IF (v_res ->> 'enqueued')::INT <> 0 THEN
        RAISE EXCEPTION 'Weekly enqueue must dedupe within the same week: %', v_res;
    END IF;
END;
$$;

ROLLBACK;
