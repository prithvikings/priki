-- Priki database foundation: extensions, private schema, and shared utilities.
-- This migration intentionally creates no application tables and changes no app data.

-- Keep extension-owned objects outside the exposed public API schema.
CREATE SCHEMA IF NOT EXISTS extensions;

CREATE EXTENSION IF NOT EXISTS pgcrypto WITH SCHEMA extensions;

-- Internal helpers live outside the schemas exposed by Supabase's Data API.
CREATE SCHEMA IF NOT EXISTS private;

REVOKE ALL ON SCHEMA private FROM PUBLIC;
GRANT USAGE ON SCHEMA private TO authenticated, service_role;

-- Shared trigger for mutable rows that have an updated_at column.
CREATE OR REPLACE FUNCTION private.set_updated_at()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $function$
BEGIN
  NEW.updated_at := pg_catalog.clock_timestamp();
  RETURN NEW;
END;
$function$;

-- Shared trigger for mutable rows that use optimistic concurrency via version.
-- Inserts always begin at version 1; updates increment the persisted version,
-- ignoring any version value supplied by the client.
CREATE OR REPLACE FUNCTION private.set_updated_at_and_version()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $function$
BEGIN
  NEW.updated_at := pg_catalog.clock_timestamp();

  IF TG_OP = 'INSERT' THEN
    NEW.version := 1;
  ELSE
    NEW.version := COALESCE(OLD.version, 0) + 1;
  END IF;

  RETURN NEW;
END;
$function$;

-- Used by later couple_settings constraints. This checks PostgreSQL's known
-- timezone names rather than accepting arbitrary strings or fixed UTC offsets.
CREATE OR REPLACE FUNCTION private.is_valid_timezone(p_timezone text)
RETURNS boolean
LANGUAGE sql
STABLE
PARALLEL SAFE
SET search_path = ''
AS $function$
  SELECT COALESCE(
    p_timezone <> ''
    AND EXISTS (
      SELECT 1
      FROM pg_catalog.pg_timezone_names AS timezone_name
      WHERE timezone_name.name = p_timezone
    ),
    false
  );
$function$;

-- Functions are executable by PUBLIC by default. Remove that default exposure
-- and grant only the roles that need the helpers in later database migrations.
REVOKE ALL ON FUNCTION private.set_updated_at() FROM PUBLIC;
REVOKE ALL ON FUNCTION private.set_updated_at_and_version() FROM PUBLIC;
REVOKE ALL ON FUNCTION private.is_valid_timezone(text) FROM PUBLIC;

GRANT EXECUTE ON FUNCTION private.set_updated_at() TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION private.set_updated_at_and_version() TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION private.is_valid_timezone(text) TO authenticated, service_role;

-- Future functions created by the migration owner in this schema must not
-- inherit PostgreSQL's default EXECUTE privilege for PUBLIC.
ALTER DEFAULT PRIVILEGES IN SCHEMA private
  REVOKE EXECUTE ON FUNCTIONS FROM PUBLIC;
