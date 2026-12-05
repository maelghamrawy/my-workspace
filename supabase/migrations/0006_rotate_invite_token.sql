-- Rotate workspace invite_token (invalidates existing deep links).
-- Allowed for the same principals who can UPDATE workspace settings:
-- workspace members (workspaces_update_member RLS).

BEGIN;

CREATE OR REPLACE FUNCTION public.rotate_invite_token(
    p_workspace_id UUID
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_uid          UUID;
    v_invite_token TEXT;
    v_attempts     INT := 0;
BEGIN
    v_uid := auth.uid();
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'UNAUTHENTICATED' USING ERRCODE = '42501';
    END IF;

    IF p_workspace_id IS NULL THEN
        RAISE EXCEPTION 'INVALID_WORKSPACE_ID' USING ERRCODE = '22023';
    END IF;

    -- Same gate as workspaces_update_member.
    IF NOT public.is_workspace_member(p_workspace_id) THEN
        RAISE EXCEPTION 'FORBIDDEN' USING ERRCODE = '42501';
    END IF;

    LOOP
        v_attempts := v_attempts + 1;
        IF v_attempts > 10 THEN
            RAISE EXCEPTION 'INVITE_TOKEN_GENERATION_FAILED' USING ERRCODE = 'P0001';
        END IF;

        v_invite_token := encode(gen_random_bytes(32), 'hex');

        BEGIN
            UPDATE public.workspaces
            SET invite_token = v_invite_token
            WHERE id = p_workspace_id;

            IF NOT FOUND THEN
                RAISE EXCEPTION 'INVALID_WORKSPACE_ID' USING ERRCODE = 'P0002';
            END IF;

            EXIT;
        EXCEPTION
            WHEN unique_violation THEN
                NULL;
        END;
    END LOOP;

    RETURN public._build_workspace_json(p_workspace_id);
END;
$$;

REVOKE ALL ON FUNCTION public.rotate_invite_token(UUID) FROM PUBLIC;

DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
        EXECUTE 'GRANT EXECUTE ON FUNCTION public.rotate_invite_token(UUID) TO authenticated';
    END IF;
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
        EXECUTE 'REVOKE ALL ON FUNCTION public.rotate_invite_token(UUID) FROM anon';
    END IF;
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'service_role') THEN
        EXECUTE 'GRANT EXECUTE ON FUNCTION public.rotate_invite_token(UUID) TO service_role';
    END IF;
END;
$$;

COMMENT ON FUNCTION public.rotate_invite_token(UUID) IS
    'Members only: replace invite_token so prior deep links stop working. Typed invite_code is unchanged.';

COMMIT;
