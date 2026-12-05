-- Engagement notifications: preferences, outbox, budget/new-order triggers,
-- weekly summary enqueue + pg_cron/pg_net dispatch (Issue #33).
--
-- Design: DB-side detection writes to notification_outbox with unique dedupe
-- keys; Edge Functions send FCM. Cron + optional pg_net invoke the workers
-- with NOTIFICATION_WORKER_SECRET (owner-configured; never committed).

BEGIN;

-- ---------------------------------------------------------------------------
-- 1. Per-user notification preferences (RLS: own rows only)
-- ---------------------------------------------------------------------------

CREATE TABLE IF NOT EXISTS public.notification_preferences (
    user_id         UUID PRIMARY KEY REFERENCES public.profiles (id) ON DELETE CASCADE,
    budget_alert    BOOLEAN NOT NULL DEFAULT TRUE,
    weekly_summary  BOOLEAN NOT NULL DEFAULT TRUE,
    new_order       BOOLEAN NOT NULL DEFAULT TRUE,
    created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at      TIMESTAMPTZ NOT NULL DEFAULT now()
);

DROP TRIGGER IF EXISTS trg_notification_preferences_updated_at
    ON public.notification_preferences;
CREATE TRIGGER trg_notification_preferences_updated_at
BEFORE UPDATE ON public.notification_preferences
FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

ALTER TABLE public.notification_preferences ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.notification_preferences FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS notification_preferences_select_own
    ON public.notification_preferences;
CREATE POLICY notification_preferences_select_own
    ON public.notification_preferences
    FOR SELECT
    USING (user_id = auth.uid());

DROP POLICY IF EXISTS notification_preferences_insert_own
    ON public.notification_preferences;
CREATE POLICY notification_preferences_insert_own
    ON public.notification_preferences
    FOR INSERT
    WITH CHECK (user_id = auth.uid());

DROP POLICY IF EXISTS notification_preferences_update_own
    ON public.notification_preferences;
CREATE POLICY notification_preferences_update_own
    ON public.notification_preferences
    FOR UPDATE
    USING (user_id = auth.uid())
    WITH CHECK (user_id = auth.uid());

DROP POLICY IF EXISTS notification_preferences_delete_own
    ON public.notification_preferences;
CREATE POLICY notification_preferences_delete_own
    ON public.notification_preferences
    FOR DELETE
    USING (user_id = auth.uid());

-- Seed defaults for existing profiles and for every new profile.
INSERT INTO public.notification_preferences (user_id)
SELECT p.id FROM public.profiles p
ON CONFLICT (user_id) DO NOTHING;

CREATE OR REPLACE FUNCTION public.ensure_notification_preferences()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
    INSERT INTO public.notification_preferences (user_id)
    VALUES (NEW.id)
    ON CONFLICT (user_id) DO NOTHING;
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_profiles_notification_preferences ON public.profiles;
CREATE TRIGGER trg_profiles_notification_preferences
AFTER INSERT ON public.profiles
FOR EACH ROW EXECUTE FUNCTION public.ensure_notification_preferences();

-- ---------------------------------------------------------------------------
-- 2. Notification outbox (service_role / SECURITY DEFINER only; no client RLS)
-- ---------------------------------------------------------------------------

CREATE TABLE IF NOT EXISTS public.notification_outbox (
    id           UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    kind         TEXT NOT NULL CHECK (
        kind IN ('budget_threshold', 'new_order', 'weekly_summary')
    ),
    dedupe_key   TEXT NOT NULL,
    payload      JSONB NOT NULL DEFAULT '{}'::JSONB,
    status       TEXT NOT NULL DEFAULT 'pending' CHECK (
        status IN ('pending', 'processing', 'sent', 'failed', 'skipped')
    ),
    attempts     INT NOT NULL DEFAULT 0 CHECK (attempts >= 0),
    last_error   TEXT,
    created_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
    processed_at TIMESTAMPTZ
);

CREATE UNIQUE INDEX IF NOT EXISTS notification_outbox_dedupe_uidx
    ON public.notification_outbox (dedupe_key);

CREATE INDEX IF NOT EXISTS notification_outbox_pending_idx
    ON public.notification_outbox (created_at)
    WHERE status = 'pending';

DROP TRIGGER IF EXISTS trg_notification_outbox_updated_at ON public.notification_outbox;
CREATE TRIGGER trg_notification_outbox_updated_at
BEFORE UPDATE ON public.notification_outbox
FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

ALTER TABLE public.notification_outbox ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.notification_outbox FORCE ROW LEVEL SECURITY;
-- Intentionally no policies for authenticated/anon: clients cannot read/write.

COMMENT ON TABLE public.notification_outbox IS
    'Server-side push queue. Clients have no RLS policies; Edge Functions use service_role.';

-- ---------------------------------------------------------------------------
-- 3. Grants
-- ---------------------------------------------------------------------------

DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
        EXECUTE $g$
            GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE
                public.notification_preferences
            TO authenticated
        $g$;
        EXECUTE 'REVOKE ALL ON TABLE public.notification_outbox FROM authenticated';
    END IF;

    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
        EXECUTE 'REVOKE ALL ON TABLE public.notification_preferences FROM anon';
        EXECUTE 'REVOKE ALL ON TABLE public.notification_outbox FROM anon';
    END IF;

    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'service_role') THEN
        EXECUTE $g$
            GRANT ALL ON TABLE
                public.notification_preferences,
                public.notification_outbox
            TO service_role
        $g$;
    END IF;
END;
$$;

-- ---------------------------------------------------------------------------
-- 4. Internal helpers
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public._workspace_billing_cycle(p_workspace_id UUID)
RETURNS TEXT
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_active TEXT;
BEGIN
    SELECT active_month INTO v_active
    FROM public.workspaces
    WHERE id = p_workspace_id;

    RETURN COALESCE(v_active, to_char(now() AT TIME ZONE 'UTC', 'YYYY-MM'));
END;
$$;

CREATE OR REPLACE FUNCTION public._workspace_spent_in_cycle(
    p_workspace_id UUID,
    p_cycle TEXT
)
RETURNS NUMERIC(12, 2)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
    SELECT COALESCE(
        SUM(CASE WHEN o.status = 'purchased' THEN o.total_price ELSE 0 END),
        0
    )::NUMERIC(12, 2)
    FROM public.orders o
    WHERE o.workspace_id = p_workspace_id
      AND o.billing_cycle = p_cycle;
$$;

CREATE OR REPLACE FUNCTION public.enqueue_notification(
    p_kind       TEXT,
    p_dedupe_key TEXT,
    p_payload    JSONB DEFAULT '{}'::JSONB
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_id UUID;
BEGIN
    IF p_kind IS NULL OR p_kind NOT IN ('budget_threshold', 'new_order', 'weekly_summary') THEN
        RAISE EXCEPTION 'INVALID_NOTIFICATION_KIND' USING ERRCODE = '22023';
    END IF;

    IF p_dedupe_key IS NULL OR trim(p_dedupe_key) = '' THEN
        RAISE EXCEPTION 'INVALID_DEDUPE_KEY' USING ERRCODE = '22023';
    END IF;

    INSERT INTO public.notification_outbox (kind, dedupe_key, payload)
    VALUES (p_kind, trim(p_dedupe_key), COALESCE(p_payload, '{}'::JSONB))
    ON CONFLICT (dedupe_key) DO NOTHING
    RETURNING id INTO v_id;

    RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.evaluate_budget_alerts(p_workspace_id UUID)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_budget   NUMERIC(12, 2);
    v_name     TEXT;
    v_cycle    TEXT;
    v_spent    NUMERIC(12, 2);
    v_ratio    NUMERIC;
    v_id_80    UUID;
    v_id_ex    UUID;
BEGIN
    SELECT budget_amount, name
    INTO v_budget, v_name
    FROM public.workspaces
    WHERE id = p_workspace_id;

    IF NOT FOUND THEN
        RETURN jsonb_build_object('enqueued', 0, 'reason', 'workspace_not_found');
    END IF;

    IF v_budget IS NULL OR v_budget <= 0 THEN
        RETURN jsonb_build_object('enqueued', 0, 'reason', 'no_budget');
    END IF;

    v_cycle := public._workspace_billing_cycle(p_workspace_id);
    v_spent := public._workspace_spent_in_cycle(p_workspace_id, v_cycle);
    v_ratio := v_spent / v_budget;

    IF v_ratio >= 0.80 THEN
        v_id_80 := public.enqueue_notification(
            'budget_threshold',
            format('budget:%s:%s:80', p_workspace_id, v_cycle),
            jsonb_build_object(
                'workspace_id', p_workspace_id,
                'workspace_name', v_name,
                'billing_cycle', v_cycle,
                'threshold', '80',
                'spent_amount', v_spent,
                'budget_amount', v_budget
            )
        );
    END IF;

    IF v_spent > v_budget THEN
        v_id_ex := public.enqueue_notification(
            'budget_threshold',
            format('budget:%s:%s:exceeded', p_workspace_id, v_cycle),
            jsonb_build_object(
                'workspace_id', p_workspace_id,
                'workspace_name', v_name,
                'billing_cycle', v_cycle,
                'threshold', 'exceeded',
                'spent_amount', v_spent,
                'budget_amount', v_budget
            )
        );
    END IF;

    RETURN jsonb_build_object(
        'billing_cycle', v_cycle,
        'spent_amount', v_spent,
        'budget_amount', v_budget,
        'enqueued_80', v_id_80 IS NOT NULL,
        'enqueued_exceeded', v_id_ex IS NOT NULL
    );
END;
$$;

-- ---------------------------------------------------------------------------
-- 5. Order triggers → outbox
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.trg_orders_engagement_notifications()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_ws_name TEXT;
BEGIN
    IF TG_OP = 'INSERT' AND NEW.status = 'pending' THEN
        SELECT name INTO v_ws_name
        FROM public.workspaces
        WHERE id = NEW.workspace_id;

        PERFORM public.enqueue_notification(
            'new_order',
            format('new_order:%s', NEW.id),
            jsonb_build_object(
                'workspace_id', NEW.workspace_id,
                'workspace_name', COALESCE(v_ws_name, ''),
                'order_id', NEW.id,
                'order_name', NEW.name,
                'created_by', NEW.created_by
            )
        );
    END IF;

    IF TG_OP = 'INSERT' AND NEW.status = 'purchased' THEN
        PERFORM public.evaluate_budget_alerts(NEW.workspace_id);
    ELSIF TG_OP = 'UPDATE'
        AND (
            NEW.status IS DISTINCT FROM OLD.status
            OR NEW.quantity IS DISTINCT FROM OLD.quantity
            OR NEW.unit_price IS DISTINCT FROM OLD.unit_price
            OR NEW.billing_cycle IS DISTINCT FROM OLD.billing_cycle
        )
        AND NEW.status = 'purchased'
    THEN
        PERFORM public.evaluate_budget_alerts(NEW.workspace_id);
    END IF;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_orders_engagement_notifications ON public.orders;
CREATE TRIGGER trg_orders_engagement_notifications
AFTER INSERT OR UPDATE OF status, quantity, unit_price, billing_cycle
ON public.orders
FOR EACH ROW EXECUTE FUNCTION public.trg_orders_engagement_notifications();

-- ---------------------------------------------------------------------------
-- 6. Weekly summary enqueue (called by pg_cron)
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.enqueue_weekly_summaries()
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_week_key TEXT;
    v_enqueued INT := 0;
    v_user     RECORD;
    v_spent    NUMERIC(12, 2);
    v_pending  INT;
    v_id       UUID;
BEGIN
    -- ISO week label in UTC, e.g. 2026-W49
    v_week_key := to_char(now() AT TIME ZONE 'UTC', 'IYYY-"W"IW');

    FOR v_user IN
        SELECT p.id AS user_id
        FROM public.profiles p
        JOIN public.notification_preferences np ON np.user_id = p.id
        WHERE np.weekly_summary = TRUE
          AND p.fcm_token IS NOT NULL
          AND trim(p.fcm_token) <> ''
    LOOP
        SELECT
            COALESCE(SUM(spent), 0)::NUMERIC(12, 2),
            COALESCE(SUM(pending), 0)::INT
        INTO v_spent, v_pending
        FROM (
            SELECT
                public._workspace_spent_in_cycle(
                    w.id,
                    public._workspace_billing_cycle(w.id)
                ) AS spent,
                (
                    SELECT COUNT(*)::INT
                    FROM public.orders o
                    WHERE o.workspace_id = w.id
                      AND o.status = 'pending'
                      AND o.billing_cycle = public._workspace_billing_cycle(w.id)
                ) AS pending
            FROM public.workspaces w
            JOIN public.workspace_members wm ON wm.workspace_id = w.id
            WHERE wm.user_id = v_user.user_id
        ) agg;

        v_id := public.enqueue_notification(
            'weekly_summary',
            format('weekly:%s:%s', v_user.user_id, v_week_key),
            jsonb_build_object(
                'user_id', v_user.user_id,
                'week_key', v_week_key,
                'total_spent', v_spent,
                'pending_orders', v_pending
            )
        );

        IF v_id IS NOT NULL THEN
            v_enqueued := v_enqueued + 1;
        END IF;
    END LOOP;

    RETURN jsonb_build_object(
        'week_key', v_week_key,
        'enqueued', v_enqueued
    );
END;
$$;

-- ---------------------------------------------------------------------------
-- 7. Outbox claim helper for Edge Function (service_role)
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.claim_notification_outbox(p_limit INT DEFAULT 50)
RETURNS SETOF public.notification_outbox
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
    IF p_limit IS NULL OR p_limit < 1 THEN
        p_limit := 50;
    END IF;
    IF p_limit > 200 THEN
        p_limit := 200;
    END IF;

    RETURN QUERY
    WITH picked AS (
        SELECT o.id
        FROM public.notification_outbox o
        WHERE o.status = 'pending'
        ORDER BY o.created_at ASC
        FOR UPDATE SKIP LOCKED
        LIMIT p_limit
    )
    UPDATE public.notification_outbox o
    SET status = 'processing',
        attempts = o.attempts + 1
    FROM picked
    WHERE o.id = picked.id
    RETURNING o.*;
END;
$$;

CREATE OR REPLACE FUNCTION public.complete_notification_outbox(
    p_id     UUID,
    p_status TEXT,
    p_error  TEXT DEFAULT NULL
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
    IF p_status IS NULL OR p_status NOT IN ('sent', 'failed', 'skipped') THEN
        RAISE EXCEPTION 'INVALID_OUTBOX_STATUS' USING ERRCODE = '22023';
    END IF;

    UPDATE public.notification_outbox
    SET status = p_status,
        last_error = CASE WHEN p_status = 'failed' THEN p_error ELSE NULL END,
        processed_at = now()
    WHERE id = p_id;
END;
$$;

-- ---------------------------------------------------------------------------
-- 8. Edge Function invoke via pg_net
-- Secrets live in Supabase Vault (vault.secrets / vault.decrypted_secrets),
-- NOT in GUCs readable by authenticated. Owner setup:
--   SELECT vault.create_secret(
--     'https://<PROJECT_REF>.supabase.co/functions/v1',
--     'edge_functions_base_url',
--     'Bayt engagement Edge Functions base URL'
--   );
--   SELECT vault.create_secret(
--     '<NOTIFICATION_WORKER_SECRET>',
--     'notification_worker_secret',
--     'Bayt engagement worker Bearer secret'
--   );
-- ---------------------------------------------------------------------------

-- Prefer real supabase_vault when available; otherwise a local-compatible stub
-- so SQL tests on vanilla Postgres still exercise the DEFINER path.
DO $$
BEGIN
    IF EXISTS (
        SELECT 1 FROM pg_available_extensions WHERE name = 'supabase_vault'
    ) THEN
        CREATE EXTENSION IF NOT EXISTS supabase_vault WITH SCHEMA vault;
    ELSE
        CREATE SCHEMA IF NOT EXISTS vault;

        CREATE TABLE IF NOT EXISTS vault.secrets (
            id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
            name        TEXT UNIQUE,
            description TEXT,
            secret      TEXT NOT NULL,
            key_id      UUID,
            nonce       BYTEA,
            created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
            updated_at  TIMESTAMPTZ NOT NULL DEFAULT now()
        );

        CREATE OR REPLACE VIEW vault.decrypted_secrets AS
        SELECT
            id,
            name,
            description,
            secret,
            secret AS decrypted_secret,
            key_id,
            nonce,
            created_at,
            updated_at
        FROM vault.secrets;

        CREATE OR REPLACE FUNCTION vault.create_secret(
            new_secret      TEXT,
            new_name        TEXT DEFAULT NULL,
            new_description TEXT DEFAULT NULL,
            new_key_id      UUID DEFAULT NULL
        )
        RETURNS UUID
        LANGUAGE plpgsql
        SECURITY DEFINER
        SET search_path = vault
        AS $fn$
        DECLARE
            v_id UUID;
        BEGIN
            IF new_secret IS NULL OR trim(new_secret) = '' THEN
                RAISE EXCEPTION 'INVALID_SECRET' USING ERRCODE = '22023';
            END IF;
            IF new_name IS NULL OR trim(new_name) = '' THEN
                RAISE EXCEPTION 'INVALID_SECRET_NAME' USING ERRCODE = '22023';
            END IF;

            INSERT INTO vault.secrets (name, description, secret, key_id)
            VALUES (trim(new_name), new_description, new_secret, new_key_id)
            ON CONFLICT (name) DO UPDATE
            SET secret = EXCLUDED.secret,
                description = COALESCE(EXCLUDED.description, vault.secrets.description),
                updated_at = now()
            RETURNING id INTO v_id;

            RETURN v_id;
        END;
        $fn$;

        -- Stub only: lock down create_secret the same way hosted Vault does.
        REVOKE ALL ON FUNCTION vault.create_secret(TEXT, TEXT, TEXT, UUID) FROM PUBLIC;
        IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
            EXECUTE 'REVOKE ALL ON FUNCTION vault.create_secret(TEXT, TEXT, TEXT, UUID) FROM authenticated';
        END IF;
        IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
            EXECUTE 'REVOKE ALL ON FUNCTION vault.create_secret(TEXT, TEXT, TEXT, UUID) FROM anon';
        END IF;
    END IF;

    -- Clients must never read vault secrets directly.
    REVOKE ALL ON SCHEMA vault FROM PUBLIC;
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
        EXECUTE 'REVOKE ALL ON SCHEMA vault FROM authenticated';
    END IF;
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
        EXECUTE 'REVOKE ALL ON SCHEMA vault FROM anon';
    END IF;

    -- Harden stub tables/views when present (hosted supabase_vault already restricts).
    IF to_regclass('vault.secrets') IS NOT NULL THEN
        EXECUTE 'REVOKE ALL ON TABLE vault.secrets FROM PUBLIC';
        IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
            EXECUTE 'REVOKE ALL ON TABLE vault.secrets FROM authenticated';
        END IF;
        IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
            EXECUTE 'REVOKE ALL ON TABLE vault.secrets FROM anon';
        END IF;
    END IF;
    IF to_regclass('vault.decrypted_secrets') IS NOT NULL THEN
        BEGIN
            EXECUTE 'REVOKE ALL ON vault.decrypted_secrets FROM PUBLIC';
            IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
                EXECUTE 'REVOKE ALL ON vault.decrypted_secrets FROM authenticated';
            END IF;
            IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
                EXECUTE 'REVOKE ALL ON vault.decrypted_secrets FROM anon';
            END IF;
        EXCEPTION
            WHEN undefined_table THEN NULL;
            WHEN insufficient_privilege THEN NULL;
        END;
    END IF;
END;
$$;

CREATE OR REPLACE FUNCTION public._vault_secret(p_name TEXT)
RETURNS TEXT
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = vault, public
AS $$
DECLARE
    v_value TEXT;
BEGIN
    IF p_name IS NULL OR trim(p_name) = '' THEN
        RETURN NULL;
    END IF;

    SELECT NULLIF(trim(d.decrypted_secret), '')
    INTO v_value
    FROM vault.decrypted_secrets d
    WHERE d.name = trim(p_name)
    LIMIT 1;

    RETURN v_value;
END;
$$;

CREATE OR REPLACE FUNCTION public.invoke_notification_worker(p_function_name TEXT)
RETURNS BIGINT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, vault
AS $$
DECLARE
    v_base   TEXT;
    v_secret TEXT;
    v_name   TEXT;
    v_url    TEXT;
    v_req_id BIGINT;
BEGIN
    v_name := trim(COALESCE(p_function_name, ''));
    IF v_name NOT IN ('process-notification-outbox', 'send-weekly-summary') THEN
        RAISE EXCEPTION 'INVALID_FUNCTION_NAME' USING ERRCODE = '22023';
    END IF;

    v_base := public._vault_secret('edge_functions_base_url');
    v_secret := public._vault_secret('notification_worker_secret');

    IF v_base IS NULL OR v_secret IS NULL THEN
        RAISE NOTICE
            'invoke_notification_worker skipped: create vault secrets edge_functions_base_url and notification_worker_secret';
        RETURN NULL;
    END IF;

    IF NOT EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_net') THEN
        RAISE NOTICE 'invoke_notification_worker skipped: pg_net extension not installed';
        RETURN NULL;
    END IF;

    v_url := rtrim(v_base, '/') || '/' || v_name;

    SELECT net.http_post(
        url := v_url,
        headers := jsonb_build_object(
            'Content-Type', 'application/json',
            'Authorization', 'Bearer ' || v_secret
        ),
        body := '{}'::jsonb
    )
    INTO v_req_id;

    RETURN v_req_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.dispatch_pending_notifications()
RETURNS BIGINT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
    -- Only invoke when there is work; avoids noisy empty POSTs.
    IF NOT EXISTS (
        SELECT 1 FROM public.notification_outbox WHERE status = 'pending' LIMIT 1
    ) THEN
        RETURN NULL;
    END IF;
    RETURN public.invoke_notification_worker('process-notification-outbox');
END;
$$;

CREATE OR REPLACE FUNCTION public.run_weekly_summary_job()
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_result JSONB;
    v_req    BIGINT;
BEGIN
    v_result := public.enqueue_weekly_summaries();
    v_req := public.dispatch_pending_notifications();
    RETURN v_result || jsonb_build_object('dispatch_request_id', v_req);
END;
$$;

-- Fire-and-forget dispatch when a new outbox row lands (best-effort).
CREATE OR REPLACE FUNCTION public.trg_notification_outbox_dispatch()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
    PERFORM public.dispatch_pending_notifications();
    RETURN NEW;
EXCEPTION
    WHEN OTHERS THEN
        -- Never fail the enqueue path because of dispatch errors.
        RAISE NOTICE 'outbox dispatch failed: %', SQLERRM;
        RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_notification_outbox_dispatch ON public.notification_outbox;
CREATE TRIGGER trg_notification_outbox_dispatch
AFTER INSERT ON public.notification_outbox
FOR EACH ROW
WHEN (NEW.status = 'pending')
EXECUTE FUNCTION public.trg_notification_outbox_dispatch();

-- ---------------------------------------------------------------------------
-- 9. Lock down internals; schedule cron when available
-- ---------------------------------------------------------------------------

REVOKE ALL ON FUNCTION public._workspace_billing_cycle(UUID) FROM PUBLIC;
REVOKE ALL ON FUNCTION public._workspace_spent_in_cycle(UUID, TEXT) FROM PUBLIC;
REVOKE ALL ON FUNCTION public._vault_secret(TEXT) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.enqueue_notification(TEXT, TEXT, JSONB) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.evaluate_budget_alerts(UUID) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.enqueue_weekly_summaries() FROM PUBLIC;
REVOKE ALL ON FUNCTION public.claim_notification_outbox(INT) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.complete_notification_outbox(UUID, TEXT, TEXT) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.invoke_notification_worker(TEXT) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.dispatch_pending_notifications() FROM PUBLIC;
REVOKE ALL ON FUNCTION public.run_weekly_summary_job() FROM PUBLIC;
REVOKE ALL ON FUNCTION public.ensure_notification_preferences() FROM PUBLIC;
REVOKE ALL ON FUNCTION public.trg_orders_engagement_notifications() FROM PUBLIC;
REVOKE ALL ON FUNCTION public.trg_notification_outbox_dispatch() FROM PUBLIC;

DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
        EXECUTE 'REVOKE ALL ON FUNCTION public._workspace_billing_cycle(UUID) FROM authenticated';
        EXECUTE 'REVOKE ALL ON FUNCTION public._workspace_spent_in_cycle(UUID, TEXT) FROM authenticated';
        EXECUTE 'REVOKE ALL ON FUNCTION public._vault_secret(TEXT) FROM authenticated';
        EXECUTE 'REVOKE ALL ON FUNCTION public.enqueue_notification(TEXT, TEXT, JSONB) FROM authenticated';
        EXECUTE 'REVOKE ALL ON FUNCTION public.evaluate_budget_alerts(UUID) FROM authenticated';
        EXECUTE 'REVOKE ALL ON FUNCTION public.enqueue_weekly_summaries() FROM authenticated';
        EXECUTE 'REVOKE ALL ON FUNCTION public.claim_notification_outbox(INT) FROM authenticated';
        EXECUTE 'REVOKE ALL ON FUNCTION public.complete_notification_outbox(UUID, TEXT, TEXT) FROM authenticated';
        EXECUTE 'REVOKE ALL ON FUNCTION public.invoke_notification_worker(TEXT) FROM authenticated';
        EXECUTE 'REVOKE ALL ON FUNCTION public.dispatch_pending_notifications() FROM authenticated';
        EXECUTE 'REVOKE ALL ON FUNCTION public.run_weekly_summary_job() FROM authenticated';
    END IF;
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
        EXECUTE 'REVOKE ALL ON FUNCTION public._vault_secret(TEXT) FROM anon';
        EXECUTE 'REVOKE ALL ON FUNCTION public.invoke_notification_worker(TEXT) FROM anon';
        EXECUTE 'REVOKE ALL ON FUNCTION public.dispatch_pending_notifications() FROM anon';
        EXECUTE 'REVOKE ALL ON FUNCTION public.run_weekly_summary_job() FROM anon';
    END IF;

    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'service_role') THEN
        EXECUTE 'GRANT EXECUTE ON FUNCTION public.claim_notification_outbox(INT) TO service_role';
        EXECUTE 'GRANT EXECUTE ON FUNCTION public.complete_notification_outbox(UUID, TEXT, TEXT) TO service_role';
        EXECUTE 'GRANT EXECUTE ON FUNCTION public.enqueue_weekly_summaries() TO service_role';
        EXECUTE 'GRANT EXECUTE ON FUNCTION public.dispatch_pending_notifications() TO service_role';
        EXECUTE 'GRANT EXECUTE ON FUNCTION public.run_weekly_summary_job() TO service_role';
        EXECUTE 'GRANT EXECUTE ON FUNCTION public.evaluate_budget_alerts(UUID) TO service_role';
        EXECUTE 'GRANT EXECUTE ON FUNCTION public.enqueue_notification(TEXT, TEXT, JSONB) TO service_role';
    END IF;
END;
$$;

DO $$
DECLARE
    v_job_id BIGINT;
BEGIN
    IF EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_cron') THEN
        -- Safety-net: process stuck pending outbox every 2 minutes.
        SELECT jobid INTO v_job_id
        FROM cron.job
        WHERE jobname = 'dispatch-notification-outbox'
        LIMIT 1;
        IF v_job_id IS NOT NULL THEN
            PERFORM cron.unschedule(v_job_id);
        END IF;
        PERFORM cron.schedule(
            'dispatch-notification-outbox',
            '*/2 * * * *',
            'SELECT public.dispatch_pending_notifications();'
        );

        -- Weekly summary: Sundays 09:00 UTC.
        SELECT jobid INTO v_job_id
        FROM cron.job
        WHERE jobname = 'weekly-engagement-summary'
        LIMIT 1;
        IF v_job_id IS NOT NULL THEN
            PERFORM cron.unschedule(v_job_id);
        END IF;
        PERFORM cron.schedule(
            'weekly-engagement-summary',
            '0 9 * * 0',
            'SELECT public.run_weekly_summary_job();'
        );
    END IF;
END;
$$;

COMMIT;
