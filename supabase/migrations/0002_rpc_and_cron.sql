-- My Workspace — Atomic RPC Functions, Reports Queries & pg_cron Renewal
-- Issue: #18 ([Supabase 2/6])

BEGIN;

-- ---------------------------------------------------------------------------
-- Allow recurring workspaces to track active_month alongside renewal_day
-- while keeping one_time workspaces strictly bound to active_month.
-- ---------------------------------------------------------------------------

ALTER TABLE public.workspaces DROP CONSTRAINT IF EXISTS workspaces_type_fields;
ALTER TABLE public.workspaces ADD CONSTRAINT workspaces_type_fields CHECK (
    (
        type = 'recurring'
        AND renewal_day BETWEEN 1 AND 31
        AND (active_month IS NULL OR active_month ~ '^[0-9]{4}-(0[1-9]|1[0-2])$')
    )
    OR
    (
        type = 'one_time'
        AND active_month ~ '^[0-9]{4}-(0[1-9]|1[0-2])$'
        AND renewal_day IS NULL
    )
);

-- ---------------------------------------------------------------------------
-- Internal helper: compute workspace JSON summary matching Flutter Workspace.fromJson
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public._build_workspace_json(p_workspace_id UUID)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_ws              public.workspaces%ROWTYPE;
    v_cycle           TEXT;
    v_spent           NUMERIC(12, 2);
    v_remaining       NUMERIC(12, 2);
    v_pending_count   INT;
    v_purchased_count INT;
    v_member_count    INT;
    v_members         JSONB;
BEGIN
    SELECT * INTO v_ws
    FROM public.workspaces
    WHERE id = p_workspace_id;

    IF NOT FOUND THEN
        RETURN NULL;
    END IF;

    v_cycle := COALESCE(v_ws.active_month, to_char(now() AT TIME ZONE 'UTC', 'YYYY-MM'));

    SELECT
        COALESCE(SUM(CASE WHEN o.status = 'purchased' THEN o.total_price ELSE 0 END), 0)::NUMERIC(12, 2),
        COUNT(*) FILTER (WHERE o.status = 'pending')::INT,
        COUNT(*) FILTER (WHERE o.status = 'purchased')::INT
    INTO v_spent, v_pending_count, v_purchased_count
    FROM public.orders o
    WHERE o.workspace_id = v_ws.id
      AND o.billing_cycle = v_cycle;

    v_remaining := (v_ws.budget_amount - v_spent)::NUMERIC(12, 2);

    SELECT
        COUNT(*)::INT,
        COALESCE(
            jsonb_agg(
                jsonb_build_object(
                    'id', p.id,
                    'user_id', p.id,
                    'display_name', p.display_name,
                    'email', p.email,
                    'joined_at', wm.joined_at
                )
                ORDER BY wm.joined_at ASC
            ),
            '[]'::JSONB
        )
    INTO v_member_count, v_members
    FROM public.workspace_members wm
    JOIN public.profiles p ON p.id = wm.user_id
    WHERE wm.workspace_id = v_ws.id;

    RETURN jsonb_build_object(
        'id', v_ws.id,
        'name', v_ws.name,
        'type', v_ws.type,
        'renewal_day', v_ws.renewal_day,
        'active_month', v_ws.active_month,
        'budget_amount', v_ws.budget_amount::NUMERIC(12, 2)::TEXT,
        'spent_amount', v_spent::TEXT,
        'remaining_budget', v_remaining::TEXT,
        'invite_code', v_ws.invite_code,
        'billing_cycle', v_cycle,
        'pending_count', v_pending_count,
        'purchased_count', v_purchased_count,
        'member_count', v_member_count,
        'members', v_members,
        'created_at', v_ws.created_at
    );
END;
$$;

-- ---------------------------------------------------------------------------
-- 1. Workspace Creation & Joining RPCs
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.create_workspace_with_member(
    p_name          TEXT,
    p_type          TEXT,
    p_budget_amount NUMERIC DEFAULT NULL,
    p_renewal_day   INT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_uid          UUID;
    v_name         TEXT;
    v_budget       NUMERIC(12, 2);
    v_cycle        TEXT;
    v_active_month TEXT;
    v_invite_code  TEXT;
    v_ws_id        UUID;
    v_attempts     INT := 0;
    v_chars        CONSTANT TEXT := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    v_bytes        BYTEA;
    v_i            INT;
BEGIN
    v_uid := auth.uid();
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'UNAUTHENTICATED' USING ERRCODE = '42501';
    END IF;

    v_name := trim(COALESCE(p_name, ''));
    IF char_length(v_name) < 1 OR char_length(v_name) > 100 THEN
        RAISE EXCEPTION 'INVALID_WORKSPACE_NAME' USING ERRCODE = '22023';
    END IF;

    IF p_type IS NULL OR p_type NOT IN ('recurring', 'one_time') THEN
        RAISE EXCEPTION 'INVALID_WORKSPACE_TYPE' USING ERRCODE = '22023';
    END IF;

    IF p_budget_amount IS NOT NULL AND (p_budget_amount < 0 OR p_budget_amount > 9999999999.99) THEN
        RAISE EXCEPTION 'INVALID_BUDGET_AMOUNT' USING ERRCODE = '22003';
    END IF;
    v_budget := round(COALESCE(p_budget_amount, 0), 2)::NUMERIC(12, 2);

    IF p_type = 'recurring' THEN
        IF p_renewal_day IS NULL OR p_renewal_day < 1 OR p_renewal_day > 28 THEN
            RAISE EXCEPTION 'INVALID_RENEWAL_DAY' USING ERRCODE = '22023';
        END IF;
    ELSE
        IF p_renewal_day IS NOT NULL THEN
            RAISE EXCEPTION 'INVALID_RENEWAL_DAY' USING ERRCODE = '22023';
        END IF;
    END IF;

    v_cycle := to_char(now() AT TIME ZONE 'UTC', 'YYYY-MM');
    v_active_month := v_cycle;

    LOOP
        v_attempts := v_attempts + 1;
        IF v_attempts > 10 THEN
            RAISE EXCEPTION 'INVITE_CODE_GENERATION_FAILED' USING ERRCODE = 'P0001';
        END IF;

        v_bytes := gen_random_bytes(8);
        v_invite_code := '';
        FOR v_i IN 0..7 LOOP
            v_invite_code := v_invite_code || substr(v_chars, (get_byte(v_bytes, v_i) % length(v_chars)) + 1, 1);
        END LOOP;

        BEGIN
            INSERT INTO public.workspaces (
                name,
                type,
                budget_amount,
                renewal_day,
                active_month,
                invite_code,
                created_by
            )
            VALUES (
                v_name,
                p_type,
                v_budget,
                p_renewal_day,
                v_active_month,
                v_invite_code,
                v_uid
            )
            RETURNING id INTO v_ws_id;

            EXIT;
        EXCEPTION
            WHEN unique_violation THEN
                -- Retry on rare invite_code collision.
                NULL;
        END;
    END LOOP;

    INSERT INTO public.workspace_members (workspace_id, user_id)
    VALUES (v_ws_id, v_uid);

    RETURN public._build_workspace_json(v_ws_id);
END;
$$;

CREATE OR REPLACE FUNCTION public.join_workspace_by_code(
    p_invite_code TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_uid   UUID;
    v_code  TEXT;
    v_ws_id UUID;
BEGIN
    v_uid := auth.uid();
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'UNAUTHENTICATED' USING ERRCODE = '42501';
    END IF;

    v_code := upper(trim(COALESCE(p_invite_code, '')));
    IF v_code = '' THEN
        RAISE EXCEPTION 'INVALID_INVITE_CODE' USING ERRCODE = 'P0002';
    END IF;

    SELECT w.id INTO v_ws_id
    FROM public.workspaces w
    WHERE upper(w.invite_code) = v_code;

    IF v_ws_id IS NULL THEN
        RAISE EXCEPTION 'INVALID_INVITE_CODE' USING ERRCODE = 'P0002';
    END IF;

    INSERT INTO public.workspace_members (workspace_id, user_id)
    VALUES (v_ws_id, v_uid)
    ON CONFLICT (workspace_id, user_id) DO NOTHING;

    RETURN public._build_workspace_json(v_ws_id);
END;
$$;

-- ---------------------------------------------------------------------------
-- 2. Workspace Listing & Purchase RPCs
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.list_my_workspaces()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_uid    UUID;
    v_result JSONB;
BEGIN
    v_uid := auth.uid();
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'UNAUTHENTICATED' USING ERRCODE = '42501';
    END IF;

    SELECT COALESCE(
        jsonb_agg(public._build_workspace_json(w.id) ORDER BY w.created_at ASC),
        '[]'::JSONB
    )
    INTO v_result
    FROM public.workspaces w
    WHERE public.is_workspace_member(w.id);

    RETURN v_result;
END;
$$;

CREATE OR REPLACE FUNCTION public.purchase_order(
    p_order_id     UUID,
    p_workspace_id UUID,
    p_quantity     NUMERIC,
    p_unit_price   NUMERIC
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_uid             UUID;
    v_order           public.orders%ROWTYPE;
    v_ws              public.workspaces%ROWTYPE;
    v_total           NUMERIC;
    v_spent           NUMERIC(12, 2);
    v_remaining       NUMERIC(12, 2);
    v_pending_count   INT;
    v_purchased_count INT;
BEGIN
    v_uid := auth.uid();
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'UNAUTHENTICATED' USING ERRCODE = '42501';
    END IF;

    IF p_workspace_id IS NULL OR NOT public.is_workspace_member(p_workspace_id) THEN
        RAISE EXCEPTION 'FORBIDDEN' USING ERRCODE = '42501';
    END IF;

    IF p_quantity IS NULL OR p_quantity <= 0 OR p_quantity > 999999999.999 THEN
        RAISE EXCEPTION 'INVALID_QUANTITY' USING ERRCODE = '22003';
    END IF;

    IF p_unit_price IS NULL OR p_unit_price < 0 OR p_unit_price > 9999999999.99 THEN
        RAISE EXCEPTION 'INVALID_UNIT_PRICE' USING ERRCODE = '22003';
    END IF;

    v_total := round(p_quantity * p_unit_price, 2);
    IF v_total > 9999999999.99 THEN
        RAISE EXCEPTION 'NUMERIC_OVERFLOW' USING ERRCODE = '22003';
    END IF;

    UPDATE public.orders
    SET status       = 'purchased',
        quantity     = p_quantity::NUMERIC(12, 3),
        unit_price   = p_unit_price::NUMERIC(12, 2),
        purchased_by = v_uid,
        purchased_at = now()
    WHERE id = p_order_id
      AND workspace_id = p_workspace_id
    RETURNING * INTO v_order;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'ORDER_NOT_FOUND' USING ERRCODE = 'P0002';
    END IF;

    SELECT * INTO v_ws
    FROM public.workspaces
    WHERE id = p_workspace_id;

    SELECT
        COALESCE(SUM(CASE WHEN o.status = 'purchased' THEN o.total_price ELSE 0 END), 0)::NUMERIC(12, 2),
        COUNT(*) FILTER (WHERE o.status = 'pending')::INT,
        COUNT(*) FILTER (WHERE o.status = 'purchased')::INT
    INTO v_spent, v_pending_count, v_purchased_count
    FROM public.orders o
    WHERE o.workspace_id = p_workspace_id
      AND o.billing_cycle = v_order.billing_cycle;

    v_remaining := (v_ws.budget_amount - v_spent)::NUMERIC(12, 2);

    RETURN jsonb_build_object(
        'order', jsonb_build_object(
            'id', v_order.id,
            'workspace_id', v_order.workspace_id,
            'workspace_name', v_ws.name,
            'staple_id', v_order.staple_id,
            'name', v_order.name,
            'status', v_order.status,
            'billing_cycle', v_order.billing_cycle,
            'quantity', v_order.quantity::TEXT,
            'price', v_order.unit_price::TEXT,
            'unit_price', v_order.unit_price::TEXT,
            'total_price', v_order.total_price::TEXT,
            'created_by', v_order.created_by,
            'purchased_by', v_order.purchased_by,
            'purchased_at', v_order.purchased_at,
            'created_at', v_order.created_at
        ),
        'workspace', jsonb_build_object(
            'id', v_ws.id,
            'billing_cycle', v_order.billing_cycle,
            'spent_amount', v_spent::TEXT,
            'remaining_budget', v_remaining::TEXT,
            'pending_count', v_pending_count,
            'purchased_count', v_purchased_count
        )
    );
END;
$$;

-- ---------------------------------------------------------------------------
-- 3. Reports Aggregation RPCs
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.get_reports_summary(
    p_from TEXT DEFAULT NULL,
    p_to   TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_uid           UUID;
    v_from          TEXT;
    v_to            TEXT;
    v_default_cycle TEXT;
    v_workspaces    JSONB;
    v_monthly_trend JSONB;
    v_total_spent   NUMERIC(12, 2);
    v_total_budget  NUMERIC(12, 2);
BEGIN
    v_uid := auth.uid();
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'UNAUTHENTICATED' USING ERRCODE = '42501';
    END IF;

    v_from := NULLIF(trim(COALESCE(p_from, '')), '');
    v_to   := NULLIF(trim(COALESCE(p_to, '')), '');

    IF v_from IS NOT NULL AND v_from !~ '^[0-9]{4}-(0[1-9]|1[0-2])$' THEN
        RAISE EXCEPTION 'INVALID_FROM_CYCLE' USING ERRCODE = '22023';
    END IF;

    IF v_to IS NOT NULL AND v_to !~ '^[0-9]{4}-(0[1-9]|1[0-2])$' THEN
        RAISE EXCEPTION 'INVALID_TO_CYCLE' USING ERRCODE = '22023';
    END IF;

    v_default_cycle := to_char(now() AT TIME ZONE 'UTC', 'YYYY-MM');

    WITH member_ws AS (
        SELECT w.id, w.name, w.type, w.budget_amount, w.created_at
        FROM public.workspaces w
        WHERE public.is_workspace_member(w.id)
    ),
    cycle_agg AS (
        SELECT
            o.workspace_id,
            o.billing_cycle,
            COALESCE(SUM(o.total_price), 0)::NUMERIC(12, 2) AS spent_amount,
            COUNT(*)::INT AS order_count
        FROM public.orders o
        JOIN member_ws mw ON mw.id = o.workspace_id
        WHERE o.status = 'purchased'
          AND (v_from IS NULL OR o.billing_cycle >= v_from)
          AND (v_to IS NULL OR o.billing_cycle <= v_to)
        GROUP BY o.workspace_id, o.billing_cycle
    ),
    ws_json AS (
        SELECT
            mw.id,
            mw.created_at,
            jsonb_build_object(
                'workspace_id', mw.id,
                'workspace_name', mw.name,
                'type', mw.type,
                'cycles', COALESCE(
                    (
                        SELECT jsonb_agg(
                            jsonb_build_object(
                                'billing_cycle', ca.billing_cycle,
                                'budget_amount', mw.budget_amount::NUMERIC(12, 2)::TEXT,
                                'spent_amount', ca.spent_amount::TEXT,
                                'order_count', ca.order_count
                            )
                            ORDER BY ca.billing_cycle ASC
                        )
                        FROM cycle_agg ca
                        WHERE ca.workspace_id = mw.id
                    ),
                    '[]'::JSONB
                )
            ) AS ws_obj
        FROM member_ws mw
    ),
    trend_agg AS (
        SELECT
            ca.billing_cycle,
            SUM(ca.spent_amount)::NUMERIC(12, 2) AS total_spent,
            SUM(ca.order_count)::INT AS order_count
        FROM cycle_agg ca
        GROUP BY ca.billing_cycle
    )
    SELECT
        COALESCE((SELECT jsonb_agg(ws_obj ORDER BY created_at ASC) FROM ws_json), '[]'::JSONB),
        COALESCE(
            (
                SELECT jsonb_agg(
                    jsonb_build_object(
                        'billing_cycle', ta.billing_cycle,
                        'total_spent', ta.total_spent::TEXT,
                        'order_count', ta.order_count
                    )
                    ORDER BY ta.billing_cycle ASC
                )
                FROM trend_agg ta
            ),
            '[]'::JSONB
        ),
        COALESCE((SELECT SUM(ca.spent_amount)::NUMERIC(12, 2) FROM cycle_agg ca), 0.00),
        COALESCE((SELECT SUM(mw.budget_amount)::NUMERIC(12, 2) FROM member_ws mw), 0.00)
    INTO v_workspaces, v_monthly_trend, v_total_spent, v_total_budget;

    RETURN jsonb_build_object(
        'from', COALESCE(v_from, v_default_cycle),
        'to', COALESCE(v_to, v_default_cycle),
        'total_spent', v_total_spent::TEXT,
        'total_budget', v_total_budget::TEXT,
        'workspaces', v_workspaces,
        'monthly_trend', v_monthly_trend
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.get_consumption_report(
    p_billing_cycle TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_uid   UUID;
    v_cycle TEXT;
    v_items JSONB;
BEGIN
    v_uid := auth.uid();
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'UNAUTHENTICATED' USING ERRCODE = '42501';
    END IF;

    v_cycle := COALESCE(
        NULLIF(trim(COALESCE(p_billing_cycle, '')), ''),
        to_char(now() AT TIME ZONE 'UTC', 'YYYY-MM')
    );

    IF v_cycle !~ '^[0-9]{4}-(0[1-9]|1[0-2])$' THEN
        RAISE EXCEPTION 'INVALID_BILLING_CYCLE' USING ERRCODE = '22023';
    END IF;

    WITH agg AS (
        SELECT
            min(o.name) AS item_name,
            SUM(o.quantity)::NUMERIC(12, 3) AS quantity_total,
            SUM(o.total_price)::NUMERIC(12, 2) AS spend_total,
            COUNT(*)::INT AS purchase_count,
            w.id AS workspace_id,
            w.name AS workspace_name
        FROM public.orders o
        JOIN public.workspaces w ON w.id = o.workspace_id
        WHERE public.is_workspace_member(w.id)
          AND o.status = 'purchased'
          AND o.billing_cycle = v_cycle
        GROUP BY w.id, w.name, lower(trim(o.name))
    )
    SELECT COALESCE(
        jsonb_agg(
            jsonb_build_object(
                'name', a.item_name,
                'quantity_total', a.quantity_total::TEXT,
                'spend_total', a.spend_total::TEXT,
                'purchase_count', a.purchase_count,
                'workspace_id', a.workspace_id,
                'workspace_name', a.workspace_name
            )
            ORDER BY a.spend_total DESC, a.item_name ASC
        ),
        '[]'::JSONB
    )
    INTO v_items
    FROM agg a;

    RETURN jsonb_build_object(
        'billing_cycle', v_cycle,
        'items', v_items
    );
END;
$$;

-- ---------------------------------------------------------------------------
-- 4. Automated Daily Recurring Renewal + pg_cron Schedule
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.run_daily_recurring_renewal()
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_day             INT;
    v_cycle           TEXT;
    v_ws_count        INT := 0;
    v_orders_created  INT := 0;
BEGIN
    v_day   := extract(day FROM (now() AT TIME ZONE 'UTC'))::INT;
    v_cycle := to_char(now() AT TIME ZONE 'UTC', 'YYYY-MM');

    WITH due_workspaces AS (
        SELECT w.id
        FROM public.workspaces w
        WHERE w.type = 'recurring'
          AND w.renewal_day = v_day
    ),
    updated_ws AS (
        UPDATE public.workspaces w
        SET active_month = v_cycle
        FROM due_workspaces dw
        WHERE w.id = dw.id
          AND w.active_month IS DISTINCT FROM v_cycle
        RETURNING w.id
    ),
    inserted_orders AS (
        INSERT INTO public.orders (
            workspace_id,
            billing_cycle,
            name,
            status,
            staple_id,
            created_by
        )
        SELECT
            s.workspace_id,
            v_cycle,
            s.name,
            'pending',
            s.id,
            s.created_by
        FROM public.staples s
        JOIN due_workspaces dw ON dw.id = s.workspace_id
        ON CONFLICT (workspace_id, staple_id, billing_cycle)
            WHERE staple_id IS NOT NULL
        DO NOTHING
        RETURNING id
    )
    SELECT
        (SELECT COUNT(*)::INT FROM due_workspaces),
        (SELECT COUNT(*)::INT FROM inserted_orders)
    INTO v_ws_count, v_orders_created;

    RETURN jsonb_build_object(
        'cycle', v_cycle,
        'workspaces_processed', v_ws_count,
        'orders_created', v_orders_created
    );
END;
$$;

-- Restrict direct execution of internal helpers / cron worker from PUBLIC.
REVOKE ALL ON FUNCTION public._build_workspace_json(UUID) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.run_daily_recurring_renewal() FROM PUBLIC;

-- Safely schedule pg_cron job at 00:05 UTC when pg_cron is installed.
DO $$
DECLARE
    v_job_id BIGINT;
BEGIN
    IF EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_cron') THEN
        SELECT jobid INTO v_job_id
        FROM cron.job
        WHERE jobname = 'daily-recurring-workspace-renewal'
        LIMIT 1;

        IF v_job_id IS NOT NULL THEN
            PERFORM cron.unschedule(v_job_id);
        END IF;

        PERFORM cron.schedule(
            'daily-recurring-workspace-renewal',
            '5 0 * * *',
            'SELECT public.run_daily_recurring_renewal();'
        );
    END IF;
END;
$$;

COMMIT;
