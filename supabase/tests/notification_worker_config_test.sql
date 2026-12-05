-- Verification for 0008_notification_worker_config.sql
-- Private worker config is not readable by authenticated; allowlist + setter work.

BEGIN;

DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
        CREATE ROLE authenticated NOLOGIN;
    END IF;
END;
$$;

-- Privileged role can set config.
SELECT private.set_notification_worker_config(
    'https://example.supabase.co/functions/v1',
    'test-worker-secret'
);

DO $$
DECLARE
    v_url TEXT;
    v_secret TEXT;
BEGIN
    SELECT edge_functions_base_url, notification_worker_secret
    INTO v_url, v_secret
    FROM private.notification_worker_config
    WHERE id = 1;

    IF v_url IS DISTINCT FROM 'https://example.supabase.co/functions/v1'
        OR v_secret IS DISTINCT FROM 'test-worker-secret'
    THEN
        RAISE EXCEPTION 'private.notification_worker_config not updated';
    END IF;
END;
$$;

-- authenticated cannot read private config or call the setter.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', true);

DO $$
BEGIN
    BEGIN
        PERFORM edge_functions_base_url
        FROM private.notification_worker_config
        WHERE id = 1;
        RAISE EXCEPTION 'authenticated must not SELECT private.notification_worker_config';
    EXCEPTION
        WHEN insufficient_privilege THEN NULL;
        WHEN invalid_schema_name THEN NULL;
    END;

    BEGIN
        PERFORM private.set_notification_worker_config(
            'https://evil.example/functions/v1',
            'stolen'
        );
        RAISE EXCEPTION 'authenticated must not EXECUTE set_notification_worker_config';
    EXCEPTION
        WHEN insufficient_privilege THEN NULL;
    END;

    BEGIN
        PERFORM public.invoke_notification_worker('notify-shopping');
        RAISE EXCEPTION 'authenticated must not EXECUTE invoke_notification_worker';
    EXCEPTION
        WHEN insufficient_privilege THEN NULL;
    END;
END;
$$;

RESET ROLE;

-- Allowlist rejects unknown function names (as DEFINER/owner).
DO $$
BEGIN
    BEGIN
        PERFORM public.invoke_notification_worker('notify-shopping');
        RAISE EXCEPTION 'Expected INVALID_FUNCTION_NAME for notify-shopping';
    EXCEPTION
        WHEN invalid_parameter_value THEN NULL;
    END;

    BEGIN
        PERFORM public.invoke_notification_worker('delete-account');
        RAISE EXCEPTION 'Expected INVALID_FUNCTION_NAME for delete-account';
    EXCEPTION
        WHEN invalid_parameter_value THEN NULL;
    END;
END;
$$;

ROLLBACK;
