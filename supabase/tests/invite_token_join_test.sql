-- Security tests for join_workspace_by_token (0005_invite_token.sql).
-- Validates auth, exact-token match, no cross-workspace join, no enumeration
-- via distinct errors, and typed invite_code still works.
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
GRANT EXECUTE ON FUNCTION
    public.is_workspace_member(UUID),
    public.create_workspace_with_member(TEXT, TEXT, NUMERIC, INT, TEXT),
    public.join_workspace_by_code(TEXT),
    public.join_workspace_by_token(TEXT),
    public.list_my_workspaces()
TO authenticated;

INSERT INTO auth.users (id, email, raw_user_meta_data)
VALUES
    ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'owner@example.com', '{"display_name": "Owner"}'::jsonb),
    ('bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb', 'joiner@example.com', '{"display_name": "Joiner"}'::jsonb),
    ('cccccccc-cccc-cccc-cccc-cccccccccccc', 'other@example.com', '{"display_name": "Other"}'::jsonb);

-- Owner creates two workspaces
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', true);

DO $$
DECLARE
    v_ws_a   JSONB;
    v_ws_b   JSONB;
    v_token  TEXT;
    v_code   TEXT;
BEGIN
    v_ws_a := public.create_workspace_with_member('Alpha', 'recurring', 100.00, 10);
    v_ws_b := public.create_workspace_with_member('Beta', 'one_time', 50.00, NULL);

    v_token := v_ws_a ->> 'invite_token';
    v_code  := v_ws_a ->> 'invite_code';

    IF v_token IS NULL OR char_length(v_token) <> 64 OR v_token !~ '^[0-9a-f]+$' THEN
        RAISE EXCEPTION 'Expected 64-char hex invite_token, got %', v_token;
    END IF;
    IF char_length(v_code) <> 8 THEN
        RAISE EXCEPTION 'Expected 8-char invite_code, got %', v_code;
    END IF;
    IF (v_ws_a ->> 'invite_token') = (v_ws_b ->> 'invite_token') THEN
        RAISE EXCEPTION 'invite_token must be unique per workspace';
    END IF;

    PERFORM set_config('app.test_ws_a_id', v_ws_a ->> 'id', true);
    PERFORM set_config('app.test_ws_b_id', v_ws_b ->> 'id', true);
    PERFORM set_config('app.test_token_a', v_token, true);
    PERFORM set_config('app.test_token_b', v_ws_b ->> 'invite_token', true);
    PERFORM set_config('app.test_code_a', v_code, true);
END;
$$;

-- Unauthenticated: empty JWT sub → auth.uid() NULL → UNAUTHENTICATED
SELECT set_config('request.jwt.claim.sub', '', true);

DO $$
DECLARE
    v_token TEXT := current_setting('app.test_token_a');
BEGIN
    BEGIN
        PERFORM public.join_workspace_by_token(v_token);
        RAISE EXCEPTION 'Expected UNAUTHENTICATED';
    EXCEPTION
        WHEN insufficient_privilege THEN NULL; -- SQLSTATE 42501
    END;
END;
$$;

-- Joiner: invalid tokens all raise INVALID_INVITE_TOKEN (P0002 / no_data_found)
SELECT set_config('request.jwt.claim.sub', 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb', true);

DO $$
DECLARE
    v_token_a TEXT := current_setting('app.test_token_a');
    v_token_b TEXT := current_setting('app.test_token_b');
    v_code_a  TEXT := current_setting('app.test_code_a');
    v_ws_a    UUID := current_setting('app.test_ws_a_id')::UUID;
    v_joined  JSONB;
BEGIN
    BEGIN
        PERFORM public.join_workspace_by_token('');
        RAISE EXCEPTION 'Expected INVALID_INVITE_TOKEN for empty token';
    EXCEPTION
        WHEN no_data_found THEN NULL;
    END;

    BEGIN
        PERFORM public.join_workspace_by_token('not-a-valid-token');
        RAISE EXCEPTION 'Expected INVALID_INVITE_TOKEN for malformed token';
    EXCEPTION
        WHEN no_data_found THEN NULL;
    END;

    BEGIN
        PERFORM public.join_workspace_by_token(repeat('0', 64));
        RAISE EXCEPTION 'Expected INVALID_INVITE_TOKEN for unknown token';
    EXCEPTION
        WHEN no_data_found THEN NULL;
    END;

    -- Join Alpha by token (case-normalized)
    v_joined := public.join_workspace_by_token(upper(v_token_a));
    IF (v_joined ->> 'id')::UUID <> v_ws_a THEN
        RAISE EXCEPTION 'Token join must return only the matching workspace, got %', v_joined;
    END IF;
    IF (v_joined ->> 'member_count')::INT <> 2 THEN
        RAISE EXCEPTION 'Expected member_count=2 after token join, got %', v_joined;
    END IF;

    -- Token for Beta joins Beta only (cannot reuse Alpha membership via Beta token)
    v_joined := public.join_workspace_by_token(v_token_b);
    IF (v_joined ->> 'id') <> current_setting('app.test_ws_b_id') THEN
        RAISE EXCEPTION 'Token B must join workspace B only, got %', v_joined;
    END IF;

    -- Typed invite code still works for a third user
    PERFORM set_config('request.jwt.claim.sub', 'cccccccc-cccc-cccc-cccc-cccccccccccc', true);
    v_joined := public.join_workspace_by_code(v_code_a);
    IF (v_joined ->> 'id')::UUID <> v_ws_a THEN
        RAISE EXCEPTION 'Typed code join failed: %', v_joined;
    END IF;
    IF (v_joined ->> 'member_count')::INT <> 3 THEN
        RAISE EXCEPTION 'Expected 3 members on Alpha after code join, got %', v_joined;
    END IF;
END;
$$;

ROLLBACK;
