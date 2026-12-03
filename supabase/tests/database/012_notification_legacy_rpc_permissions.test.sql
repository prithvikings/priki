BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT extensions.plan(4);

SELECT extensions.ok(
  NOT pg_catalog.has_function_privilege(
    'service_role',
    'public.complete_notification_delivery(uuid)',
    'EXECUTE'
  ),
  'service role cannot execute the legacy unfenced completion RPC'
);

SELECT extensions.ok(
  NOT pg_catalog.has_function_privilege(
    'service_role',
    'public.fail_notification_delivery(uuid,text,interval)',
    'EXECUTE'
  ),
  'service role cannot execute the legacy unfenced failure RPC'
);

SELECT extensions.ok(
  pg_catalog.has_function_privilege(
    'service_role',
    'public.complete_notification_delivery(uuid,uuid)',
    'EXECUTE'
  ),
  'service role can execute completion with a lease token'
);

SELECT extensions.ok(
  pg_catalog.has_function_privilege(
    'service_role',
    'public.fail_notification_delivery(uuid,uuid,text,interval)',
    'EXECUTE'
  ),
  'service role can execute failure with a lease token'
);

SELECT * FROM extensions.finish();
ROLLBACK;
