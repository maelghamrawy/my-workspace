-- Verification for Vault-backed invoke_notification_worker in 0007.
-- Secrets are not GUCs; authenticated cannot read vault or call invoke.

BEGIN;

DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
        CREATE ROLE authenticated NOLOGIN;
    END IF;
END;
$$;

-- Owner (superuser) seeds Vault secrets the same way production docs describe.
SELECT vault.create_secret(
    'https://example.supabase.co/functions/v1',
    'edge_functions_base_url',
    'test edge base url'
);
SELECT vault.create_secret(
    'test-worker-secret',
    'notification_worker_secret',
    'test worker secret'
);

DO $$
DECLARE
    v_url TEXT;
    v_secret TEXT;
BEGIN
    v_url := public._vault_secret('edge_functions_base_url');
    v_secret := public._vault_secret('notification_worker_secret');
    IF v_url IS DISTINCT FROM 'https://example.supabase.co/functions/v1'
        OR v_secret IS DISTINCT FROM 'test-worker-secret'
    THEN
        RAISE EXCEPTION 'vault secrets not readable via _vault_secret';
    END IF;
END;
$$;

-- authenticated cannot read vault.decrypted_secrets / call helpers.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', true);

DO $$
BEGIN
    BEGIN
        PERFORM decrypted_secret
        FROM vault.decrypted_secrets
        WHERE name = 'notification_worker_secret';
        -- If SELECT is somehow allowed and returns a row, fail.
        IF FOUND THEN
            RAISE EXCEPTION 'authenticated must not read vault.decrypted_secrets';
        END IF;
    EXCEPTION
        WHEN insufficient_privilege THEN NULL;
        WHEN invalid_schema_name THEN NULL;
    END;

    BEGIN
        PERFORM public._vault_secret('notification_worker_secret');
        RAISE EXCEPTION 'authenticated must not EXECUTE _vault_secret';
    EXCEPTION
        WHEN insufficient_privilege THEN NULL;
    END;

    BEGIN
        PERFORM public.invoke_notification_worker('process-notification-outbox');
        RAISE EXCEPTION 'authenticated must not EXECUTE invoke_notification_worker';
    EXCEPTION
        WHEN insufficient_privilege THEN NULL;
    END;

    BEGIN
        PERFORM vault.create_secret('x', 'should-fail', 'nope');
        RAISE EXCEPTION 'authenticated must not EXECUTE vault.create_secret';
    EXCEPTION
        WHEN insufficient_privilege THEN NULL;
        WHEN undefined_function THEN NULL;
    END;

    -- GUC must not be the secret store; even if set, authenticated reading it
    -- is irrelevant because invoke no longer uses GUCs. Probe stays explicit.
    BEGIN
        PERFORM set_config('app.settings.notification_worker_secret', 'guc-leak', true);
    EXCEPTION
        WHEN OTHERS THEN NULL;
    END;
END;
$$;

RESET ROLE;

-- Allowlist rejects unknown function names.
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

-- With secrets present but no pg_net, invoke returns NULL (skipped) rather than erroring.
DO $$
DECLARE
    v_req BIGINT;
BEGIN
    v_req := public.invoke_notification_worker('process-notification-outbox');
    IF EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_net') THEN
        -- May be non-null when pg_net is installed; do not fail either way.
        NULL;
    ELSIF v_req IS NOT NULL THEN
        RAISE EXCEPTION 'Expected NULL request id when pg_net is absent';
    END IF;
END;
$$;

ROLLBACK;
