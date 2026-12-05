-- Allowed / denied coverage for rotate_invite_token (0006).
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
    public.join_workspace_by_token(TEXT),
    public.rotate_invite_token(UUID)
TO authenticated;

INSERT INTO auth.users (id, email, raw_user_meta_data)
VALUES
    ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'owner@example.com', '{"display_name": "Owner"}'::jsonb),
    ('bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb', 'member@example.com', '{"display_name": "Member"}'::jsonb),
    ('cccccccc-cccc-cccc-cccc-cccccccccccc', 'outsider@example.com', '{"display_name": "Outsider"}'::jsonb);

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', true);

DO $$
DECLARE
    v_ws     JSONB;
    v_ws_id  UUID;
    v_token  TEXT;
    v_rotated JSONB;
    v_new    TEXT;
BEGIN
    v_ws := public.create_workspace_with_member('Rotate Me', 'recurring', 100.00, 5);
    v_ws_id := (v_ws ->> 'id')::UUID;
    v_token := v_ws ->> 'invite_token';

    v_rotated := public.rotate_invite_token(v_ws_id);
    v_new := v_rotated ->> 'invite_token';

    IF v_new IS NULL OR char_length(v_new) <> 64 OR v_new = v_token THEN
        RAISE EXCEPTION 'Expected new 64-hex token different from %, got %', v_token, v_new;
    END IF;
    -- Typed code must stay stable across rotate.
    IF (v_rotated ->> 'invite_code') <> (v_ws ->> 'invite_code') THEN
        RAISE EXCEPTION 'invite_code must not change on rotate';
    END IF;

    PERFORM set_config('app.test_ws_id', v_ws_id::TEXT, true);
    PERFORM set_config('app.test_old_token', v_token, true);
    PERFORM set_config('app.test_new_token', v_new, true);
END;
$$;

-- Member can also rotate (same update-policy gate: is_workspace_member).
SELECT set_config('request.jwt.claim.sub', 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb', true);

DO $$
DECLARE
    v_ws_id UUID := current_setting('app.test_ws_id')::UUID;
    v_new   TEXT := current_setting('app.test_new_token');
    v_joined JSONB;
    v_rot   JSONB;
BEGIN
    -- Join as member first.
    v_joined := public.join_workspace_by_token(v_new);
    IF (v_joined ->> 'id')::UUID <> v_ws_id THEN
        RAISE EXCEPTION 'Member join failed';
    END IF;

    v_rot := public.rotate_invite_token(v_ws_id);
    IF (v_rot ->> 'invite_token') = v_new THEN
        RAISE EXCEPTION 'Member rotate must change token';
    END IF;
    PERFORM set_config('app.test_newest_token', v_rot ->> 'invite_token', true);
END;
$$;

-- Old token must no longer join.
SELECT set_config('request.jwt.claim.sub', 'cccccccc-cccc-cccc-cccc-cccccccccccc', true);

DO $$
DECLARE
    v_old TEXT := current_setting('app.test_old_token');
BEGIN
    BEGIN
        PERFORM public.join_workspace_by_token(v_old);
        RAISE EXCEPTION 'Expected INVALID_INVITE_TOKEN for rotated-away token';
    EXCEPTION
        WHEN no_data_found THEN NULL;
    END;
END;
$$;

-- Outsider (non-member) cannot rotate.
DO $$
DECLARE
    v_ws_id UUID := current_setting('app.test_ws_id')::UUID;
BEGIN
    BEGIN
        PERFORM public.rotate_invite_token(v_ws_id);
        RAISE EXCEPTION 'Expected FORBIDDEN for non-member rotate';
    EXCEPTION
        WHEN insufficient_privilege THEN NULL; -- 42501
    END;
END;
$$;

-- Unauthenticated cannot rotate.
SELECT set_config('request.jwt.claim.sub', '', true);

DO $$
DECLARE
    v_ws_id UUID := current_setting('app.test_ws_id')::UUID;
BEGIN
    BEGIN
        PERFORM public.rotate_invite_token(v_ws_id);
        RAISE EXCEPTION 'Expected UNAUTHENTICATED';
    EXCEPTION
        WHEN insufficient_privilege THEN NULL;
    END;
END;
$$;

ROLLBACK;
