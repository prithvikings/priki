-- Remove obsolete notification worker RPCs that bypass lease-token fencing.
-- Keep the old overloads only as inert compatibility signatures; workers must
-- use the lease-token variants introduced in migration 011.

REVOKE ALL ON FUNCTION public.complete_notification_delivery(uuid)
  FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.fail_notification_delivery(uuid, text, interval)
  FROM PUBLIC, anon, authenticated, service_role;

-- Explicitly preserve service-role access to the fenced worker APIs.
GRANT EXECUTE ON FUNCTION public.complete_notification_delivery(uuid, uuid)
  TO service_role;
GRANT EXECUTE ON FUNCTION public.fail_notification_delivery(uuid, uuid, text, interval)
  TO service_role;
