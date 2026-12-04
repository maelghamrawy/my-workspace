-- My Workspace — Supabase Schema, Auth Profile Trigger & Strict RLS Policies
-- Issue: #17 ([Supabase 1/6])
-- Forward-only migration adapted from docs/DB_SCHEMA.sql + 002_optional_display_name.sql

BEGIN;

CREATE EXTENSION IF NOT EXISTS pgcrypto;

-- ---------------------------------------------------------------------------
-- updated_at trigger helper
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.set_updated_at()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    NEW.updated_at = now();
    RETURN NEW;
END;
$$;

-- ---------------------------------------------------------------------------
-- public.profiles (linked 1:1 with auth.users)
-- ---------------------------------------------------------------------------

CREATE TABLE IF NOT EXISTS public.profiles (
    id           UUID PRIMARY KEY REFERENCES auth.users (id) ON DELETE CASCADE,
    email        TEXT NOT NULL,
    display_name TEXT NOT NULL DEFAULT '' CHECK (char_length(display_name) <= 80),
    locale       TEXT NOT NULL DEFAULT 'ar-EG' CHECK (locale IN ('ar-EG', 'en-US')),
    theme        TEXT NOT NULL DEFAULT 'system' CHECK (theme IN ('light', 'dark', 'system')),
    fcm_token    TEXT,
    created_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at   TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE UNIQUE INDEX IF NOT EXISTS profiles_email_lower_uidx
    ON public.profiles (lower(email));
CREATE INDEX IF NOT EXISTS profiles_created_at_idx
    ON public.profiles (created_at);

DROP TRIGGER IF EXISTS trg_profiles_updated_at ON public.profiles;
CREATE TRIGGER trg_profiles_updated_at
BEFORE UPDATE ON public.profiles
FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

-- ---------------------------------------------------------------------------
-- Auth Trigger: auto-create public.profiles row on auth.users insert
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_display_name TEXT;
BEGIN
    v_display_name := COALESCE(NEW.raw_user_meta_data ->> 'display_name', '');
    IF char_length(v_display_name) > 80 THEN
        v_display_name := left(v_display_name, 80);
    END IF;

    INSERT INTO public.profiles (id, email, display_name)
    VALUES (NEW.id, COALESCE(NEW.email, ''), v_display_name)
    ON CONFLICT (id) DO NOTHING;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS on_auth_user_created ON auth.users;
CREATE TRIGGER on_auth_user_created
AFTER INSERT ON auth.users
FOR EACH ROW EXECUTE FUNCTION public.handle_new_user();

-- ---------------------------------------------------------------------------
-- public.workspaces
-- ---------------------------------------------------------------------------

CREATE TABLE IF NOT EXISTS public.workspaces (
    id            UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    name          TEXT NOT NULL CHECK (char_length(trim(name)) BETWEEN 1 AND 120),
    type          TEXT NOT NULL CHECK (type IN ('recurring', 'one_time')),
    budget_amount NUMERIC(12, 2) NOT NULL DEFAULT 0 CHECK (budget_amount >= 0),
    renewal_day   INT,
    active_month  TEXT,
    invite_code   TEXT NOT NULL UNIQUE,
    created_by    UUID NOT NULL REFERENCES public.profiles (id),
    created_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT workspaces_type_fields CHECK (
        (type = 'recurring' AND renewal_day BETWEEN 1 AND 31 AND active_month IS NULL)
        OR
        (type = 'one_time' AND active_month ~ '^[0-9]{4}-(0[1-9]|1[0-2])$' AND renewal_day IS NULL)
    ),
    CONSTRAINT workspaces_invite_code_len CHECK (char_length(invite_code) BETWEEN 6 AND 32)
);

CREATE INDEX IF NOT EXISTS workspaces_type_idx ON public.workspaces (type);
CREATE INDEX IF NOT EXISTS workspaces_active_month_idx
    ON public.workspaces (active_month) WHERE type = 'one_time';
CREATE INDEX IF NOT EXISTS workspaces_renewal_day_idx
    ON public.workspaces (renewal_day) WHERE type = 'recurring';
CREATE INDEX IF NOT EXISTS workspaces_created_by_idx
    ON public.workspaces (created_by);

DROP TRIGGER IF EXISTS trg_workspaces_updated_at ON public.workspaces;
CREATE TRIGGER trg_workspaces_updated_at
BEFORE UPDATE ON public.workspaces
FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

-- ---------------------------------------------------------------------------
-- public.workspace_members
-- ---------------------------------------------------------------------------

CREATE TABLE IF NOT EXISTS public.workspace_members (
    workspace_id UUID NOT NULL REFERENCES public.workspaces (id) ON DELETE CASCADE,
    user_id      UUID NOT NULL REFERENCES public.profiles (id) ON DELETE CASCADE,
    joined_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (workspace_id, user_id)
);

CREATE INDEX IF NOT EXISTS workspace_members_user_id_idx
    ON public.workspace_members (user_id);

-- ---------------------------------------------------------------------------
-- public.staples (recurring workspaces only)
-- ---------------------------------------------------------------------------

CREATE TABLE IF NOT EXISTS public.staples (
    id           UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    workspace_id UUID NOT NULL REFERENCES public.workspaces (id) ON DELETE CASCADE,
    name         TEXT NOT NULL CHECK (char_length(trim(name)) BETWEEN 1 AND 160),
    default_qty  NUMERIC(12, 3) NOT NULL DEFAULT 1 CHECK (default_qty > 0),
    notes        TEXT,
    created_by   UUID NOT NULL REFERENCES public.profiles (id),
    created_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at   TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS staples_workspace_id_idx
    ON public.staples (workspace_id);
CREATE UNIQUE INDEX IF NOT EXISTS staples_workspace_name_uidx
    ON public.staples (workspace_id, lower(name));

DROP TRIGGER IF EXISTS trg_staples_updated_at ON public.staples;
CREATE TRIGGER trg_staples_updated_at
BEFORE UPDATE ON public.staples
FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

CREATE OR REPLACE FUNCTION public.enforce_staple_on_recurring()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_ws_type TEXT;
BEGIN
    SELECT type INTO v_ws_type
    FROM public.workspaces
    WHERE id = NEW.workspace_id;

    IF v_ws_type IS DISTINCT FROM 'recurring' THEN
        RAISE EXCEPTION 'staples are allowed only on recurring workspaces';
    END IF;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_staples_recurring_only ON public.staples;
CREATE TRIGGER trg_staples_recurring_only
BEFORE INSERT OR UPDATE OF workspace_id ON public.staples
FOR EACH ROW EXECUTE FUNCTION public.enforce_staple_on_recurring();

-- ---------------------------------------------------------------------------
-- public.orders
-- ---------------------------------------------------------------------------

CREATE TABLE IF NOT EXISTS public.orders (
    id            UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    workspace_id  UUID NOT NULL REFERENCES public.workspaces (id) ON DELETE CASCADE,
    billing_cycle TEXT NOT NULL CHECK (billing_cycle ~ '^[0-9]{4}-(0[1-9]|1[0-2])$'),
    name          TEXT NOT NULL CHECK (char_length(trim(name)) BETWEEN 1 AND 160),
    status        TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'purchased')),
    quantity      NUMERIC(12, 3),
    unit_price    NUMERIC(12, 2),
    total_price   NUMERIC(12, 2) GENERATED ALWAYS AS (
        CASE
            WHEN quantity IS NOT NULL AND unit_price IS NOT NULL
            THEN round(quantity * unit_price, 2)
            ELSE NULL
        END
    ) STORED,
    staple_id     UUID REFERENCES public.staples (id) ON DELETE SET NULL,
    purchased_by  UUID REFERENCES public.profiles (id),
    purchased_at  TIMESTAMPTZ,
    created_by    UUID NOT NULL REFERENCES public.profiles (id),
    created_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT orders_pending_amounts CHECK (
        status <> 'pending'
        OR (quantity IS NULL AND unit_price IS NULL AND purchased_by IS NULL AND purchased_at IS NULL)
    ),
    CONSTRAINT orders_purchased_amounts CHECK (
        status <> 'purchased'
        OR (
            quantity IS NOT NULL AND quantity > 0
            AND unit_price IS NOT NULL AND unit_price >= 0
            AND purchased_by IS NOT NULL
            AND purchased_at IS NOT NULL
        )
    )
);

CREATE INDEX IF NOT EXISTS orders_workspace_cycle_idx
    ON public.orders (workspace_id, billing_cycle);
CREATE INDEX IF NOT EXISTS orders_pending_idx
    ON public.orders (status, billing_cycle) WHERE status = 'pending';
CREATE INDEX IF NOT EXISTS orders_workspace_pending_idx
    ON public.orders (workspace_id) WHERE status = 'pending';
CREATE INDEX IF NOT EXISTS orders_purchased_cycle_idx
    ON public.orders (workspace_id, billing_cycle) WHERE status = 'purchased';
CREATE INDEX IF NOT EXISTS orders_created_by_idx
    ON public.orders (created_by);

-- Idempotent staple renewal: at most one order per staple per billing cycle.
CREATE UNIQUE INDEX IF NOT EXISTS orders_staple_cycle_uidx
    ON public.orders (workspace_id, staple_id, billing_cycle)
    WHERE staple_id IS NOT NULL;

DROP TRIGGER IF EXISTS trg_orders_updated_at ON public.orders;
CREATE TRIGGER trg_orders_updated_at
BEFORE UPDATE ON public.orders
FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

-- ---------------------------------------------------------------------------
-- Row Level Security (RLS)
-- ---------------------------------------------------------------------------

ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.workspaces ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.workspace_members ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.orders ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.staples ENABLE ROW LEVEL SECURITY;

-- SECURITY DEFINER helper to avoid RLS recursion on workspace_members.
CREATE OR REPLACE FUNCTION public.is_workspace_member(p_workspace_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
    SELECT EXISTS (
        SELECT 1
        FROM public.workspace_members wm
        WHERE wm.workspace_id = p_workspace_id
          AND wm.user_id = auth.uid()
    );
$$;

-- profiles: users can SELECT and UPDATE only their own row.
DROP POLICY IF EXISTS profiles_select_own ON public.profiles;
CREATE POLICY profiles_select_own ON public.profiles
    FOR SELECT
    USING (id = auth.uid());

DROP POLICY IF EXISTS profiles_update_own ON public.profiles;
CREATE POLICY profiles_update_own ON public.profiles
    FOR UPDATE
    USING (id = auth.uid())
    WITH CHECK (id = auth.uid());

-- workspaces: members can SELECT, UPDATE, DELETE; creator can INSERT (RPCs in #18 will handle atomic creation).
DROP POLICY IF EXISTS workspaces_select_member ON public.workspaces;
CREATE POLICY workspaces_select_member ON public.workspaces
    FOR SELECT
    USING (public.is_workspace_member(id));

DROP POLICY IF EXISTS workspaces_insert_creator ON public.workspaces;
CREATE POLICY workspaces_insert_creator ON public.workspaces
    FOR INSERT
    WITH CHECK (created_by = auth.uid());

DROP POLICY IF EXISTS workspaces_update_member ON public.workspaces;
CREATE POLICY workspaces_update_member ON public.workspaces
    FOR UPDATE
    USING (public.is_workspace_member(id))
    WITH CHECK (public.is_workspace_member(id));

DROP POLICY IF EXISTS workspaces_delete_member ON public.workspaces;
CREATE POLICY workspaces_delete_member ON public.workspaces
    FOR DELETE
    USING (public.is_workspace_member(id));

-- workspace_members: members can SELECT memberships in their workspaces; users can DELETE their own membership.
-- Direct INSERT is intentionally omitted (managed via SECURITY DEFINER RPCs in #18).
DROP POLICY IF EXISTS workspace_members_select_member ON public.workspace_members;
CREATE POLICY workspace_members_select_member ON public.workspace_members
    FOR SELECT
    USING (public.is_workspace_member(workspace_id));

DROP POLICY IF EXISTS workspace_members_delete_self ON public.workspace_members;
CREATE POLICY workspace_members_delete_self ON public.workspace_members
    FOR DELETE
    USING (user_id = auth.uid());

-- orders: members can SELECT, INSERT, UPDATE, DELETE within their workspaces.
DROP POLICY IF EXISTS orders_select_member ON public.orders;
CREATE POLICY orders_select_member ON public.orders
    FOR SELECT
    USING (public.is_workspace_member(workspace_id));

DROP POLICY IF EXISTS orders_insert_member ON public.orders;
CREATE POLICY orders_insert_member ON public.orders
    FOR INSERT
    WITH CHECK (
        public.is_workspace_member(workspace_id)
        AND created_by = auth.uid()
    );

DROP POLICY IF EXISTS orders_update_member ON public.orders;
CREATE POLICY orders_update_member ON public.orders
    FOR UPDATE
    USING (public.is_workspace_member(workspace_id))
    WITH CHECK (public.is_workspace_member(workspace_id));

DROP POLICY IF EXISTS orders_delete_member ON public.orders;
CREATE POLICY orders_delete_member ON public.orders
    FOR DELETE
    USING (public.is_workspace_member(workspace_id));

-- staples: members can SELECT, INSERT, UPDATE, DELETE only on recurring workspaces.
DROP POLICY IF EXISTS staples_select_member_recurring ON public.staples;
CREATE POLICY staples_select_member_recurring ON public.staples
    FOR SELECT
    USING (
        public.is_workspace_member(workspace_id)
        AND EXISTS (
            SELECT 1 FROM public.workspaces w
            WHERE w.id = workspace_id AND w.type = 'recurring'
        )
    );

DROP POLICY IF EXISTS staples_insert_member_recurring ON public.staples;
CREATE POLICY staples_insert_member_recurring ON public.staples
    FOR INSERT
    WITH CHECK (
        public.is_workspace_member(workspace_id)
        AND created_by = auth.uid()
        AND EXISTS (
            SELECT 1 FROM public.workspaces w
            WHERE w.id = workspace_id AND w.type = 'recurring'
        )
    );

DROP POLICY IF EXISTS staples_update_member_recurring ON public.staples;
CREATE POLICY staples_update_member_recurring ON public.staples
    FOR UPDATE
    USING (
        public.is_workspace_member(workspace_id)
        AND EXISTS (
            SELECT 1 FROM public.workspaces w
            WHERE w.id = workspace_id AND w.type = 'recurring'
        )
    )
    WITH CHECK (
        public.is_workspace_member(workspace_id)
        AND EXISTS (
            SELECT 1 FROM public.workspaces w
            WHERE w.id = workspace_id AND w.type = 'recurring'
        )
    );

DROP POLICY IF EXISTS staples_delete_member_recurring ON public.staples;
CREATE POLICY staples_delete_member_recurring ON public.staples
    FOR DELETE
    USING (
        public.is_workspace_member(workspace_id)
        AND EXISTS (
            SELECT 1 FROM public.workspaces w
            WHERE w.id = workspace_id AND w.type = 'recurring'
        )
    );

-- ---------------------------------------------------------------------------
-- Realtime Publication (safe guard for vanilla Postgres)
-- ---------------------------------------------------------------------------

DO $$
DECLARE
    tbl TEXT;
BEGIN
    IF EXISTS (SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime') THEN
        FOREACH tbl IN ARRAY ARRAY['workspaces', 'orders', 'staples'] LOOP
            IF NOT EXISTS (
                SELECT 1
                FROM pg_publication_tables
                WHERE pubname = 'supabase_realtime'
                  AND schemaname = 'public'
                  AND tablename = tbl
            ) THEN
                EXECUTE format('ALTER PUBLICATION supabase_realtime ADD TABLE public.%I', tbl);
            END IF;
        END LOOP;
    END IF;
END;
$$;

COMMIT;
