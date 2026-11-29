-- My Workspace — PostgreSQL schema
-- Ticket: maelghamrawy/my-workspace#1
-- Engine: PostgreSQL 16+
-- Note: blueprint only. Apply via migrations in a later ticket.

BEGIN;

CREATE EXTENSION IF NOT EXISTS pgcrypto;

-- ---------------------------------------------------------------------------
-- Enums
-- ---------------------------------------------------------------------------

CREATE TYPE workspace_type AS ENUM ('recurring', 'one_time');
CREATE TYPE order_status AS ENUM ('pending', 'purchased');
CREATE TYPE theme_preference AS ENUM ('system', 'light', 'dark');
CREATE TYPE locale_code AS ENUM ('ar-EG', 'en-US');

-- ---------------------------------------------------------------------------
-- users
-- ---------------------------------------------------------------------------

CREATE TABLE users (
    id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    email           TEXT NOT NULL,
    password_hash   TEXT NOT NULL,
    display_name    TEXT NOT NULL CHECK (char_length(trim(display_name)) BETWEEN 1 AND 80),
    locale          locale_code NOT NULL DEFAULT 'en-US',
    theme           theme_preference NOT NULL DEFAULT 'system',
    fcm_token       TEXT,
    created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT users_email_format CHECK (email ~* '^[^@]+@[^@]+\.[^@]+$')
);

CREATE UNIQUE INDEX users_email_lower_uidx ON users (lower(email));
CREATE INDEX users_created_at_idx ON users (created_at);

-- ---------------------------------------------------------------------------
-- workspaces
-- ---------------------------------------------------------------------------

CREATE TABLE workspaces (
    id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    name            TEXT NOT NULL CHECK (char_length(trim(name)) BETWEEN 1 AND 120),
    type            workspace_type NOT NULL,
    renewal_day     SMALLINT,
    active_month    CHAR(7),
    budget_amount   NUMERIC(12, 2) NOT NULL DEFAULT 0 CHECK (budget_amount >= 0),
    invite_code     TEXT NOT NULL,
    created_by      UUID NOT NULL REFERENCES users (id),
    created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT workspaces_type_fields CHECK (
        (type = 'recurring' AND renewal_day BETWEEN 1 AND 31 AND active_month IS NULL)
        OR
        (type = 'one_time' AND active_month ~ '^[0-9]{4}-(0[1-9]|1[0-2])$' AND renewal_day IS NULL)
    ),
    CONSTRAINT workspaces_invite_code_len CHECK (char_length(invite_code) BETWEEN 6 AND 32)
);

CREATE UNIQUE INDEX workspaces_invite_code_uidx ON workspaces (invite_code);
CREATE INDEX workspaces_type_idx ON workspaces (type);
CREATE INDEX workspaces_active_month_idx ON workspaces (active_month) WHERE type = 'one_time';
CREATE INDEX workspaces_renewal_day_idx ON workspaces (renewal_day) WHERE type = 'recurring';
CREATE INDEX workspaces_created_by_idx ON workspaces (created_by);

-- ---------------------------------------------------------------------------
-- workspace_members
-- Full access for every member. No partial roles in v1.
-- ---------------------------------------------------------------------------

CREATE TABLE workspace_members (
    workspace_id    UUID NOT NULL REFERENCES workspaces (id) ON DELETE CASCADE,
    user_id         UUID NOT NULL REFERENCES users (id) ON DELETE CASCADE,
    joined_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (workspace_id, user_id)
);

CREATE INDEX workspace_members_user_id_idx ON workspace_members (user_id);

-- ---------------------------------------------------------------------------
-- staples (recurring workspaces only)
-- ---------------------------------------------------------------------------

CREATE TABLE staples (
    id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    workspace_id    UUID NOT NULL REFERENCES workspaces (id) ON DELETE CASCADE,
    name            TEXT NOT NULL CHECK (char_length(trim(name)) BETWEEN 1 AND 160),
    default_qty     NUMERIC(12, 3) NOT NULL DEFAULT 1 CHECK (default_qty > 0),
    notes           TEXT,
    created_by      UUID NOT NULL REFERENCES users (id),
    created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at      TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX staples_workspace_id_idx ON staples (workspace_id);
CREATE UNIQUE INDEX staples_workspace_name_uidx ON staples (workspace_id, lower(name));

-- Enforce staples only on recurring workspaces.
CREATE OR REPLACE FUNCTION enforce_staple_on_recurring()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    ws_type workspace_type;
BEGIN
    SELECT type INTO ws_type FROM workspaces WHERE id = NEW.workspace_id;
    IF ws_type IS DISTINCT FROM 'recurring' THEN
        RAISE EXCEPTION 'staples are allowed only on recurring workspaces';
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_staples_recurring_only
BEFORE INSERT OR UPDATE OF workspace_id ON staples
FOR EACH ROW
EXECUTE FUNCTION enforce_staple_on_recurring();

-- ---------------------------------------------------------------------------
-- orders
-- pending: visible in Workspace Details + Unified Pending Orders
-- purchased: collapsible "Purchased This Month", excluded from unified pending
-- ---------------------------------------------------------------------------

CREATE TABLE orders (
    id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    workspace_id    UUID NOT NULL REFERENCES workspaces (id) ON DELETE CASCADE,
    staple_id       UUID REFERENCES staples (id) ON DELETE SET NULL,
    name            TEXT NOT NULL CHECK (char_length(trim(name)) BETWEEN 1 AND 160),
    status          order_status NOT NULL DEFAULT 'pending',
    billing_cycle   CHAR(7) NOT NULL CHECK (billing_cycle ~ '^[0-9]{4}-(0[1-9]|1[0-2])$'),
    quantity        NUMERIC(12, 3),
    price           NUMERIC(12, 2),
    created_by      UUID NOT NULL REFERENCES users (id),
    purchased_by    UUID REFERENCES users (id),
    purchased_at    TIMESTAMPTZ,
    created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT orders_pending_amounts CHECK (
        status <> 'pending'
        OR (quantity IS NULL AND price IS NULL AND purchased_by IS NULL AND purchased_at IS NULL)
    ),
    CONSTRAINT orders_purchased_amounts CHECK (
        status <> 'purchased'
        OR (
            quantity IS NOT NULL AND quantity > 0
            AND price IS NOT NULL AND price >= 0
            AND purchased_by IS NOT NULL
            AND purchased_at IS NOT NULL
        )
    )
);

CREATE INDEX orders_workspace_cycle_idx ON orders (workspace_id, billing_cycle);
CREATE INDEX orders_pending_idx ON orders (status, billing_cycle) WHERE status = 'pending';
CREATE INDEX orders_workspace_pending_idx ON orders (workspace_id) WHERE status = 'pending';
CREATE INDEX orders_purchased_cycle_idx ON orders (workspace_id, billing_cycle)
    WHERE status = 'purchased';
CREATE INDEX orders_created_by_idx ON orders (created_by);

-- Idempotent staple renewal: one pending order per staple per cycle.
CREATE UNIQUE INDEX orders_staple_cycle_uidx
    ON orders (workspace_id, staple_id, billing_cycle)
    WHERE staple_id IS NOT NULL;

-- ---------------------------------------------------------------------------
-- workspace_cycle_spend
-- Tracks spent amount per workspace and billing cycle for remaining budget.
-- remaining = workspaces.budget_amount - spent_amount
-- ---------------------------------------------------------------------------

CREATE TABLE workspace_cycle_spend (
    workspace_id    UUID NOT NULL REFERENCES workspaces (id) ON DELETE CASCADE,
    billing_cycle   CHAR(7) NOT NULL CHECK (billing_cycle ~ '^[0-9]{4}-(0[1-9]|1[0-2])$'),
    spent_amount    NUMERIC(12, 2) NOT NULL DEFAULT 0 CHECK (spent_amount >= 0),
    updated_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (workspace_id, billing_cycle)
);

-- ---------------------------------------------------------------------------
-- updated_at helper
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION set_updated_at()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    NEW.updated_at = now();
    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_users_updated_at
BEFORE UPDATE ON users
FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE TRIGGER trg_workspaces_updated_at
BEFORE UPDATE ON workspaces
FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE TRIGGER trg_staples_updated_at
BEFORE UPDATE ON staples
FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE TRIGGER trg_orders_updated_at
BEFORE UPDATE ON orders
FOR EACH ROW EXECUTE FUNCTION set_updated_at();

COMMIT;

-- ---------------------------------------------------------------------------
-- Notes for implementers
-- ---------------------------------------------------------------------------
-- 1. Home list for one_time workspaces filters active_month = current YYYY-MM.
-- 2. Reports include all member workspaces with no Home visibility filter.
-- 3. Unified Pending Orders = orders.status = 'pending' across member workspaces.
-- 4. Renewal job inserts from staples with ON CONFLICT DO NOTHING on
--    orders_staple_cycle_uidx.
-- 5. No avatar columns and no product image columns by design (Stitch parity).
