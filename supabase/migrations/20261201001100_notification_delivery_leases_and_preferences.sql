-- Stage 02 corrective hardening: notification worker leases and recipient-scoped history.
-- This migration is additive; previously merged migrations remain immutable.

-- A delivery lease token fences off workers whose processing lease has expired.
ALTER TABLE public.notification_deliveries
  ADD COLUMN lease_token uuid;

UPDATE public.notification_deliveries
SET lease_token = extensions.gen_random_uuid()
WHERE status = 'processing' AND lease_token IS NULL;

ALTER TABLE public.notification_deliveries
  DROP CONSTRAINT notification_deliveries_state_check;
ALTER TABLE public.notification_deliveries
  ADD CONSTRAINT notification_deliveries_state_check CHECK (
    (status = 'processing' AND locked_at IS NOT NULL AND lease_token IS NOT NULL)
    OR (status <> 'processing' AND locked_at IS NULL AND lease_token IS NULL)
  );

-- Create personal defaults whenever a member joins a couple. This does not
-- copy preferences between partners and is safe to retry.
CREATE OR REPLACE FUNCTION private.create_default_notification_preferences()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
BEGIN
  INSERT INTO public.notification_preferences (couple_id, user_id)
  VALUES (NEW.couple_id, NEW.user_id)
  ON CONFLICT (couple_id, user_id) DO NOTHING;
  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS couple_members_notification_preferences ON public.couple_members;
CREATE TRIGGER couple_members_notification_preferences
AFTER INSERT ON public.couple_members
FOR EACH ROW EXECUTE FUNCTION private.create_default_notification_preferences();

-- Only the event's sender and recipient may inspect its read receipt. The
-- original product rule permits the sender to see whether their affection
-- event was read, but never permits access to unrelated users' receipts.
DROP POLICY affection_event_reads_select_current_or_historical_members
  ON public.affection_event_reads;
CREATE POLICY affection_event_reads_select_participants
ON public.affection_event_reads FOR SELECT TO authenticated
USING (
  (
    private.is_current_user_active_couple_member(couple_id)
    OR private.is_current_or_former_couple_member(couple_id)
  )
  AND EXISTS (
    SELECT 1
    FROM public.affection_events AS event
    WHERE event.id = affection_event_reads.event_id
      AND (event.sender_id = (SELECT auth.uid())
        OR event.recipient_id = (SELECT auth.uid()))
  )
);

-- Claim a bounded batch atomically. Each claim receives a fresh fencing token.
-- Expired leases at their attempt limit are terminally failed, not stranded.
CREATE OR REPLACE FUNCTION public.claim_notification_deliveries(p_limit integer DEFAULT 25)
RETURNS SETOF public.notification_deliveries
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
BEGIN
  IF p_limit IS NULL OR p_limit < 1 OR p_limit > 100 THEN
    RAISE EXCEPTION 'Claim limit must be between 1 and 100' USING ERRCODE = '22023';
  END IF;

  UPDATE public.notification_deliveries AS delivery
  SET status = 'failed',
      locked_at = NULL,
      lease_token = NULL,
      last_error = COALESCE(delivery.last_error, 'Processing lease expired after maximum attempts')
  WHERE delivery.status = 'processing'
    AND delivery.locked_at < pg_catalog.clock_timestamp() - interval '5 minutes'
    AND delivery.attempt_count >= delivery.max_attempts;

  RETURN QUERY
  WITH candidates AS (
    SELECT delivery.id
    FROM public.notification_deliveries AS delivery
    WHERE (
      (delivery.status = 'pending' AND delivery.available_at <= pg_catalog.clock_timestamp())
      OR (delivery.status = 'processing'
        AND delivery.locked_at < pg_catalog.clock_timestamp() - interval '5 minutes'
        AND delivery.attempt_count < delivery.max_attempts)
    )
      AND delivery.attempt_count < delivery.max_attempts
    ORDER BY delivery.available_at, delivery.created_at
    FOR UPDATE SKIP LOCKED
    LIMIT p_limit
  )
  UPDATE public.notification_deliveries AS delivery
  SET status = 'processing',
      locked_at = pg_catalog.clock_timestamp(),
      lease_token = extensions.gen_random_uuid(),
      attempt_count = delivery.attempt_count + 1
  FROM candidates
  WHERE delivery.id = candidates.id
  RETURNING delivery.*;
END;
$function$;

CREATE OR REPLACE FUNCTION public.complete_notification_delivery(
  p_delivery_id uuid,
  p_lease_token uuid
)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
BEGIN
  UPDATE public.notification_deliveries
  SET status = 'accepted_by_provider',
      locked_at = NULL,
      lease_token = NULL,
      provider_accepted_at = pg_catalog.clock_timestamp(),
      last_error = NULL
  WHERE id = p_delivery_id
    AND status = 'processing'
    AND lease_token = p_lease_token;
  RETURN FOUND;
END;
$function$;

CREATE OR REPLACE FUNCTION public.fail_notification_delivery(
  p_delivery_id uuid,
  p_lease_token uuid,
  p_error text,
  p_retry_after interval DEFAULT interval '5 minutes'
)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_attempts integer;
  v_max integer;
BEGIN
  SELECT attempt_count, max_attempts
  INTO v_attempts, v_max
  FROM public.notification_deliveries
  WHERE id = p_delivery_id
    AND status = 'processing'
    AND lease_token = p_lease_token
  FOR UPDATE;

  IF NOT FOUND THEN
    RETURN false;
  END IF;

  UPDATE public.notification_deliveries
  SET status = CASE WHEN v_attempts >= v_max THEN 'failed' ELSE 'pending' END,
      locked_at = NULL,
      lease_token = NULL,
      available_at = CASE
        WHEN v_attempts >= v_max THEN available_at
        ELSE pg_catalog.clock_timestamp()
          + GREATEST(COALESCE(p_retry_after, interval '5 minutes'), interval '0 seconds')
      END,
      last_error = pg_catalog.left(COALESCE(p_error, 'Provider delivery failed'), 1000)
  WHERE id = p_delivery_id;
  RETURN true;
END;
$function$;

-- Queue one delivery per currently active recipient device. The deterministic
-- idempotency key makes enqueue safe to retry without duplicate device jobs.
CREATE OR REPLACE FUNCTION public.enqueue_notification_deliveries(p_notification_id uuid)
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_recipient uuid;
  v_inserted integer;
BEGIN
  SELECT notification.recipient_id
  INTO v_recipient
  FROM public.notifications AS notification
  WHERE notification.id = p_notification_id;

  IF v_recipient IS NULL THEN
    RETURN 0;
  END IF;

  INSERT INTO public.notification_deliveries (
    notification_id, push_token_id, recipient_id, idempotency_key
  )
  SELECT p_notification_id, token.id, v_recipient,
    p_notification_id::text || ':' || token.id::text
  FROM public.push_tokens AS token
  WHERE token.user_id = v_recipient AND token.is_active
  ON CONFLICT (idempotency_key) DO NOTHING;

  GET DIAGNOSTICS v_inserted = ROW_COUNT;
  RETURN v_inserted;
END;
$function$;

REVOKE ALL ON FUNCTION private.create_default_notification_preferences() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION private.create_default_notification_preferences() TO service_role;
REVOKE ALL ON FUNCTION public.claim_notification_deliveries(integer) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.complete_notification_delivery(uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.fail_notification_delivery(uuid, text, interval) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.complete_notification_delivery(uuid, uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.fail_notification_delivery(uuid, uuid, text, interval) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.enqueue_notification_deliveries(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.claim_notification_deliveries(integer) TO service_role;
GRANT EXECUTE ON FUNCTION public.complete_notification_delivery(uuid, uuid) TO service_role;
GRANT EXECUTE ON FUNCTION public.fail_notification_delivery(uuid, uuid, text, interval) TO service_role;
GRANT EXECUTE ON FUNCTION public.enqueue_notification_deliveries(uuid) TO service_role;
