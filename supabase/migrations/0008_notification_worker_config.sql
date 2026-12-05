-- Move worker secret + Edge base URL out of readable DB GUCs into a private
-- single-row config table (Issue #33 security follow-up). Only SECURITY DEFINER
-- helpers / service_role may read it; authenticated/anon have no access.

BEGIN;

CREATE SCHEMA IF NOT EXISTS private;

REVOKE ALL ON SCHEMA private FROM PUBLIC;
DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
        EXECUTE 'REVOKE ALL ON SCHEMA private FROM authenticated';
    END IF;
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
        EXECUTE 'REVOKE ALL ON SCHEMA private FROM anon';
    END IF;
END;
$$;

CREATE TABLE IF NOT EXISTS private.notification_worker_config (
    id                          INT PRIMARY KEY DEFAULT 1 CHECK (id = 1),
    edge_functions_base_url     TEXT,
    notification_worker_secret  TEXT,
    updated_at                  TIMESTAMPTZ NOT NULL DEFAULT now()
);

ALTER TABLE private.notification_worker_config ENABLE ROW LEVEL SECURITY;
ALTER TABLE private.notification_worker_config FORCE ROW LEVEL SECURITY;
-- No policies: only BYPASSRLS / table owner / SECURITY DEFINER may access.

REVOKE ALL ON TABLE private.notification_worker_config FROM PUBLIC;
DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
        EXECUTE 'REVOKE ALL ON TABLE private.notification_worker_config FROM authenticated';
    END IF;
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
        EXECUTE 'REVOKE ALL ON TABLE private.notification_worker_config FROM anon';
    END IF;
END;
$$;

DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'service_role') THEN
        EXECUTE 'GRANT USAGE ON SCHEMA private TO service_role';
        EXECUTE 'GRANT SELECT, INSERT, UPDATE ON TABLE private.notification_worker_config TO service_role';
    END IF;
END;
$$;

INSERT INTO private.notification_worker_config (id)
VALUES (1)
ON CONFLICT (id) DO NOTHING;

-- Owner bootstrap helper: write URL + secret without exposing them via GUCs.
CREATE OR REPLACE FUNCTION private.set_notification_worker_config(
    p_edge_functions_base_url    TEXT,
    p_notification_worker_secret TEXT
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = private, public
AS $$
BEGIN
    IF p_edge_functions_base_url IS NULL
        OR trim(p_edge_functions_base_url) = ''
        OR p_notification_worker_secret IS NULL
        OR trim(p_notification_worker_secret) = ''
    THEN
        RAISE EXCEPTION 'INVALID_WORKER_CONFIG' USING ERRCODE = '22023';
    END IF;

    INSERT INTO private.notification_worker_config (
        id,
        edge_functions_base_url,
        notification_worker_secret,
        updated_at
    )
    VALUES (
        1,
        trim(p_edge_functions_base_url),
        trim(p_notification_worker_secret),
        now()
    )
    ON CONFLICT (id) DO UPDATE
    SET edge_functions_base_url = EXCLUDED.edge_functions_base_url,
        notification_worker_secret = EXCLUDED.notification_worker_secret,
        updated_at = now();
END;
$$;

REVOKE ALL ON FUNCTION private.set_notification_worker_config(TEXT, TEXT) FROM PUBLIC;
DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
        EXECUTE 'REVOKE ALL ON FUNCTION private.set_notification_worker_config(TEXT, TEXT) FROM authenticated';
    END IF;
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
        EXECUTE 'REVOKE ALL ON FUNCTION private.set_notification_worker_config(TEXT, TEXT) FROM anon';
    END IF;
END;
$$;

COMMENT ON FUNCTION private.set_notification_worker_config(TEXT, TEXT) IS
    'Owner-only bootstrap for Edge base URL + worker secret. Run as postgres/service_role from SQL editor; never commit secrets.';

-- Replace invoke helper: private config + function-name allowlist.
CREATE OR REPLACE FUNCTION public.invoke_notification_worker(p_function_name TEXT)
RETURNS BIGINT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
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

    SELECT
        NULLIF(trim(c.edge_functions_base_url), ''),
        NULLIF(trim(c.notification_worker_secret), '')
    INTO v_base, v_secret
    FROM private.notification_worker_config c
    WHERE c.id = 1;

    -- Backward-compatible fallback while owners migrate off GUCs.
    IF v_base IS NULL THEN
        v_base := NULLIF(current_setting('app.settings.edge_functions_base_url', true), '');
    END IF;
    IF v_secret IS NULL THEN
        v_secret := NULLIF(current_setting('app.settings.notification_worker_secret', true), '');
    END IF;

    IF v_base IS NULL OR v_secret IS NULL THEN
        RAISE NOTICE
            'invoke_notification_worker skipped: call private.set_notification_worker_config(url, secret)';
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

REVOKE ALL ON FUNCTION public.invoke_notification_worker(TEXT) FROM PUBLIC;
DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
        EXECUTE 'REVOKE ALL ON FUNCTION public.invoke_notification_worker(TEXT) FROM authenticated';
    END IF;
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
        EXECUTE 'REVOKE ALL ON FUNCTION public.invoke_notification_worker(TEXT) FROM anon';
    END IF;
END;
$$;

DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'service_role') THEN
        EXECUTE 'GRANT EXECUTE ON FUNCTION public.invoke_notification_worker(TEXT) TO service_role';
        EXECUTE 'GRANT EXECUTE ON FUNCTION private.set_notification_worker_config(TEXT, TEXT) TO service_role';
    END IF;
END;
$$;

COMMIT;
