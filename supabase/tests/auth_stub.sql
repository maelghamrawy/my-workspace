-- Minimal auth schema stub for vanilla Postgres SQL tests.
-- Apply once before migrations when not running against a real Supabase DB.
-- Mirrors the request.jwt.claim.sub → auth.uid() contract used by RLS/RPCs.

CREATE SCHEMA IF NOT EXISTS auth;

CREATE TABLE IF NOT EXISTS auth.users (
    id UUID PRIMARY KEY,
    email TEXT,
    raw_user_meta_data JSONB NOT NULL DEFAULT '{}'::JSONB
);

CREATE OR REPLACE FUNCTION auth.uid()
RETURNS UUID
LANGUAGE sql
STABLE
AS $$
    SELECT NULLIF(current_setting('request.jwt.claim.sub', true), '')::UUID;
$$;
