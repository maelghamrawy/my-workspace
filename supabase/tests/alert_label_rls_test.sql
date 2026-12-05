-- RLS + constraint tests for workspaces.alert_label (migration 0004).
-- Expects 0001–0004 applied. Runs in a transaction and rolls back.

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
GRANT EXECUTE ON FUNCTION
    public.is_workspace_member(UUID),
    public.create_workspace_with_member(TEXT, TEXT, NUMERIC, INT, TEXT),
    public.join_workspace_by_code(TEXT)
TO authenticated;

INSERT INTO auth.users (id, email, raw_user_meta_data)
VALUES
    ('11111111-1111-1111-1111-111111111111', 'alice@example.com', '{"display_name": "Alice"}'::jsonb),
    ('22222222-2222-2222-2222-222222222222', 'bob@example.com', '{"display_name": "Bob"}'::jsonb);

INSERT INTO public.workspaces (id, name, type, budget_amount, renewal_day, invite_code, created_by, alert_label)
VALUES (
    'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa',
    'Home Groceries',
    'recurring',
    500.00,
    1,
    'HOME01',
    '11111111-1111-1111-1111-111111111111',
    NULL
);

INSERT INTO public.workspace_members (workspace_id, user_id)
VALUES
    ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', '11111111-1111-1111-1111-111111111111');

-- Default stays NULL (button hidden) for existing-style rows.
DO $$
DECLARE
    v_label TEXT;
BEGIN
    SELECT alert_label INTO v_label
    FROM public.workspaces
    WHERE id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa';
    IF v_label IS NOT NULL THEN
        RAISE EXCEPTION 'Expected NULL alert_label default, got %', v_label;
    END IF;
END;
$$;

-- Constraint: trimmed length > 60 rejected.
DO $$
BEGIN
    BEGIN
        UPDATE public.workspaces
        SET alert_label = repeat('x', 61)
        WHERE id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa';
        RAISE EXCEPTION 'Expected alert_label length check to fail';
    EXCEPTION
        WHEN check_violation THEN NULL;
    END;
END;
$$;

-- Constraint: leading/trailing whitespace rejected (must be pre-trimmed).
DO $$
BEGIN
    BEGIN
        UPDATE public.workspaces
        SET alert_label = '  padded  '
        WHERE id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa';
        RAISE EXCEPTION 'Expected alert_label trim check to fail';
    EXCEPTION
        WHEN check_violation THEN NULL;
    END;
END;
$$;

-- Member (Alice) can set and read alert_label.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', '11111111-1111-1111-1111-111111111111', true);

DO $$
DECLARE
    v_label TEXT;
BEGIN
    UPDATE public.workspaces
    SET alert_label = 'I''m at the supermarket'
    WHERE id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa';

    SELECT alert_label INTO v_label
    FROM public.workspaces
    WHERE id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa';

    IF v_label <> 'I''m at the supermarket' THEN
        RAISE EXCEPTION 'Member should read updated alert_label, got %', v_label;
    END IF;
END;
$$;

-- Non-member (Bob) cannot read or update alert_label.
SELECT set_config('request.jwt.claim.sub', '22222222-2222-2222-2222-222222222222', true);

DO $$
DECLARE
    v_cnt INT;
BEGIN
    SELECT count(*) INTO v_cnt FROM public.workspaces
    WHERE id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa';
    IF v_cnt <> 0 THEN
        RAISE EXCEPTION 'Non-member should not SELECT workspace/alert_label';
    END IF;

    UPDATE public.workspaces
    SET alert_label = 'Hacked'
    WHERE id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa';

    IF FOUND THEN
        RAISE EXCEPTION 'Non-member should not UPDATE alert_label';
    END IF;
END;
$$;

-- Create RPC accepts optional alert_label and returns it in JSON.
SELECT set_config('request.jwt.claim.sub', '11111111-1111-1111-1111-111111111111', true);

DO $$
DECLARE
    v_ws JSONB;
BEGIN
    v_ws := public.create_workspace_with_member(
        'Airport Trip',
        'one_time',
        100.00,
        NULL,
        'I''m at the airport'
    );
    IF (v_ws ->> 'alert_label') <> 'I''m at the airport' THEN
        RAISE EXCEPTION 'RPC should persist alert_label, got %', v_ws;
    END IF;

    v_ws := public.create_workspace_with_member(
        'No Alert',
        'one_time',
        50.00,
        NULL,
        NULL
    );
    IF (v_ws ->> 'alert_label') IS NOT NULL THEN
        RAISE EXCEPTION 'RPC NULL alert_label should stay null, got %', v_ws;
    END IF;
END;
$$;

ROLLBACK;
