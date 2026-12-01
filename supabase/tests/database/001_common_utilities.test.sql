BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT extensions.plan(16);

SELECT extensions.has_schema('private', 'private schema exists');
SELECT extensions.has_schema('extensions', 'extensions schema exists');

SELECT extensions.ok(
  private.is_valid_timezone('Asia/Kolkata'),
  'accepts the couple timezone used by the current prototype'
);
SELECT extensions.ok(
  private.is_valid_timezone('UTC'),
  'accepts UTC'
);
SELECT extensions.ok(
  NOT private.is_valid_timezone('Not/A_Real_Timezone'),
  'rejects an unknown timezone'
);
SELECT extensions.ok(
  NOT private.is_valid_timezone(NULL),
  'rejects NULL timezone values'
);

SELECT extensions.ok(
  pg_catalog.has_schema_privilege('authenticated', 'private', 'USAGE'),
  'authenticated can reference private helpers used by database policies and constraints'
);
SELECT extensions.ok(
  NOT pg_catalog.has_schema_privilege('anon', 'private', 'USAGE'),
  'anonymous clients cannot access the private schema'
);
SELECT extensions.ok(
  pg_catalog.has_function_privilege(
    'authenticated',
    'private.is_valid_timezone(text)',
    'EXECUTE'
  ),
  'authenticated can evaluate the timezone check used by later constraints'
);
SELECT extensions.ok(
  NOT pg_catalog.has_function_privilege(
    'anon',
    'private.is_valid_timezone(text)',
    'EXECUTE'
  ),
  'anonymous clients cannot execute the timezone helper'
);
SELECT extensions.ok(
  EXISTS (
    SELECT 1
    FROM pg_catalog.pg_extension
    WHERE extname = 'pgcrypto'
  ),
  'pgcrypto extension is installed'
);

CREATE TEMP TABLE migration_001_updated_at_probe (
  id integer PRIMARY KEY,
  updated_at timestamptz NOT NULL
);

CREATE TRIGGER migration_001_updated_at_probe_touch
BEFORE INSERT OR UPDATE ON migration_001_updated_at_probe
FOR EACH ROW
EXECUTE FUNCTION private.set_updated_at();

INSERT INTO migration_001_updated_at_probe (id, updated_at)
VALUES (1, '2000-01-01 00:00:00+00');

SELECT extensions.ok(
  (
    SELECT updated_at > '2000-01-01 00:00:00+00'::timestamptz
    FROM pg_temp.migration_001_updated_at_probe
    WHERE id = 1
  ),
  'updated_at trigger overwrites client-supplied timestamps on insert'
);

UPDATE migration_001_updated_at_probe
SET updated_at = '2000-01-01 00:00:00+00'
WHERE id = 1;

SELECT extensions.ok(
  (
    SELECT updated_at > '2000-01-01 00:00:00+00'::timestamptz
    FROM pg_temp.migration_001_updated_at_probe
    WHERE id = 1
  ),
  'updated_at trigger refreshes timestamps on update'
);

CREATE TEMP TABLE migration_001_version_probe (
  id integer PRIMARY KEY,
  updated_at timestamptz NOT NULL,
  version integer NOT NULL DEFAULT 1
);

CREATE TRIGGER migration_001_version_probe_touch
BEFORE INSERT OR UPDATE ON migration_001_version_probe
FOR EACH ROW
EXECUTE FUNCTION private.set_updated_at_and_version();

INSERT INTO migration_001_version_probe (id, updated_at, version)
VALUES (1, '2000-01-01 00:00:00+00', 900);

SELECT extensions.is(
  (
    SELECT version
    FROM pg_temp.migration_001_version_probe
    WHERE id = 1
  ),
  1,
  'version trigger forces new records to start at version 1'
);

UPDATE migration_001_version_probe
SET version = 900,
    updated_at = '2000-01-01 00:00:00+00'
WHERE id = 1;

SELECT extensions.is(
  (
    SELECT version
    FROM pg_temp.migration_001_version_probe
    WHERE id = 1
  ),
  2,
  'version trigger increments the persisted version and ignores client input'
);

SELECT extensions.ok(
  (
    SELECT updated_at > '2000-01-01 00:00:00+00'::timestamptz
    FROM pg_temp.migration_001_version_probe
    WHERE id = 1
  ),
  'version trigger also refreshes updated_at'
);

SELECT * FROM extensions.finish();

ROLLBACK;
