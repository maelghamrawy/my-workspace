-- Per-workspace custom alert button label (replaces hardcoded supermarket text).
-- Existing rows stay NULL so the button stays hidden until an owner sets a label.

BEGIN;

ALTER TABLE public.workspaces
    ADD COLUMN IF NOT EXISTS alert_label TEXT;

ALTER TABLE public.workspaces
    DROP CONSTRAINT IF EXISTS workspaces_alert_label_len;

ALTER TABLE public.workspaces
    ADD CONSTRAINT workspaces_alert_label_len CHECK (
        alert_label IS NULL
        OR (
            char_length(trim(alert_label)) BETWEEN 1 AND 60
            AND alert_label = trim(alert_label)
        )
    );

COMMENT ON COLUMN public.workspaces.alert_label IS
    'Optional custom text for the workspace alert button and push body. NULL/empty hides the button.';

-- Default for existing workspaces: NULL (hidden). No English backfill —
-- locale-safe and keeps one_time / trip spaces free of grocery copy.
-- Owners can set a label via create/edit workspace.

-- ---------------------------------------------------------------------------
-- Refresh workspace JSON helper to expose alert_label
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
        'alert_label', v_ws.alert_label,
        'created_at', v_ws.created_at
    );
END;
$$;

-- ---------------------------------------------------------------------------
-- Replace create RPC with optional p_alert_label (drop old 4-arg overload)
-- ---------------------------------------------------------------------------

DROP FUNCTION IF EXISTS public.create_workspace_with_member(TEXT, TEXT, NUMERIC, INT);

CREATE OR REPLACE FUNCTION public.create_workspace_with_member(
    p_name          TEXT,
    p_type          TEXT,
    p_budget_amount NUMERIC DEFAULT NULL,
    p_renewal_day   INT DEFAULT NULL,
    p_alert_label   TEXT DEFAULT NULL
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
    v_alert        TEXT;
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

    v_alert := NULLIF(trim(COALESCE(p_alert_label, '')), '');
    IF v_alert IS NOT NULL AND char_length(v_alert) > 60 THEN
        RAISE EXCEPTION 'INVALID_ALERT_LABEL' USING ERRCODE = '22023';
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
                created_by,
                alert_label
            )
            VALUES (
                v_name,
                p_type,
                v_budget,
                p_renewal_day,
                v_active_month,
                v_invite_code,
                v_uid,
                v_alert
            )
            RETURNING id INTO v_ws_id;

            EXIT;
        EXCEPTION
            WHEN unique_violation THEN
                NULL;
        END;
    END LOOP;

    INSERT INTO public.workspace_members (workspace_id, user_id)
    VALUES (v_ws_id, v_uid);

    RETURN public._build_workspace_json(v_ws_id);
END;
$$;

-- RLS: members can SELECT (existing workspaces_select_member).
-- Members can UPDATE settings including alert_label (existing workspaces_update_member).
-- No policy change required; column inherits table policies.

REVOKE ALL ON FUNCTION public.create_workspace_with_member(TEXT, TEXT, NUMERIC, INT, TEXT) FROM PUBLIC;

DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
        EXECUTE 'GRANT EXECUTE ON FUNCTION public.create_workspace_with_member(TEXT, TEXT, NUMERIC, INT, TEXT) TO authenticated';
    END IF;
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
        EXECUTE 'REVOKE ALL ON FUNCTION public.create_workspace_with_member(TEXT, TEXT, NUMERIC, INT, TEXT) FROM anon';
    END IF;
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'service_role') THEN
        EXECUTE 'GRANT EXECUTE ON FUNCTION public.create_workspace_with_member(TEXT, TEXT, NUMERIC, INT, TEXT) TO service_role';
    END IF;
END;
$$;

COMMIT;
