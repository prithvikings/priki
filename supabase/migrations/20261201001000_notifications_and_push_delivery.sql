-- Recipient-scoped notification inbox, device tokens, preferences, and worker queue.
CREATE TABLE public.notification_preferences (
  couple_id uuid NOT NULL REFERENCES public.couples(id) ON DELETE CASCADE,
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT,
  enabled boolean NOT NULL DEFAULT true,
  gentle_mode boolean NOT NULL DEFAULT true,
  love_notes_enabled boolean NOT NULL DEFAULT true,
  daily_us_enabled boolean NOT NULL DEFAULT true,
  affection_enabled boolean NOT NULL DEFAULT true,
  dates_enabled boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  updated_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  PRIMARY KEY (couple_id, user_id),
  FOREIGN KEY (couple_id, user_id)
    REFERENCES public.couple_members(couple_id, user_id) ON DELETE RESTRICT
);

CREATE TABLE public.notifications (
  id uuid PRIMARY KEY DEFAULT extensions.gen_random_uuid(),
  couple_id uuid NOT NULL REFERENCES public.couples(id) ON DELETE CASCADE,
  recipient_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT,
  actor_id uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  notification_type text NOT NULL,
  title text NOT NULL,
  body text NOT NULL DEFAULT '',
  entity_type text,
  entity_id uuid,
  dedupe_key text NOT NULL,
  read_at timestamptz,
  dismissed_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  CONSTRAINT notifications_type_check CHECK (notification_type IN (
    'love_note', 'daily_us', 'affection', 'meeting', 'milestone', 'system'
  )),
  CONSTRAINT notifications_title_check CHECK (pg_catalog.char_length(pg_catalog.btrim(title)) BETWEEN 1 AND 120),
  CONSTRAINT notifications_body_check CHECK (pg_catalog.char_length(body) <= 500),
  CONSTRAINT notifications_dedupe_check CHECK (pg_catalog.char_length(dedupe_key) BETWEEN 1 AND 180),
  UNIQUE (recipient_id, dedupe_key)
);
CREATE INDEX notifications_recipient_inbox_idx
  ON public.notifications(recipient_id, created_at DESC);

CREATE TABLE public.push_tokens (
  id uuid PRIMARY KEY DEFAULT extensions.gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  token text NOT NULL UNIQUE,
  platform text NOT NULL,
  device_id text,
  is_active boolean NOT NULL DEFAULT true,
  last_seen_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  created_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  updated_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  CONSTRAINT push_tokens_platform_check CHECK (platform IN ('ios', 'android', 'web')),
  CONSTRAINT push_tokens_token_length_check CHECK (pg_catalog.char_length(token) BETWEEN 16 AND 4096),
  CONSTRAINT push_tokens_device_id_length_check CHECK (device_id IS NULL OR pg_catalog.char_length(device_id) <= 200)
);
CREATE INDEX push_tokens_user_active_idx ON public.push_tokens(user_id) WHERE is_active;

CREATE TABLE public.notification_deliveries (
  id uuid PRIMARY KEY DEFAULT extensions.gen_random_uuid(),
  notification_id uuid NOT NULL REFERENCES public.notifications(id) ON DELETE CASCADE,
  push_token_id uuid REFERENCES public.push_tokens(id) ON DELETE SET NULL,
  recipient_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT,
  status text NOT NULL DEFAULT 'pending',
  attempt_count integer NOT NULL DEFAULT 0,
  max_attempts integer NOT NULL DEFAULT 5,
  available_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  locked_at timestamptz,
  provider_accepted_at timestamptz,
  last_error text,
  idempotency_key text NOT NULL UNIQUE,
  created_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  updated_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  CONSTRAINT notification_deliveries_status_check CHECK (
    status IN ('pending', 'processing', 'accepted_by_provider', 'failed')
  ),
  CONSTRAINT notification_deliveries_attempts_check CHECK (
    attempt_count >= 0 AND max_attempts BETWEEN 1 AND 20
  ),
  CONSTRAINT notification_deliveries_state_check CHECK (
    (status = 'processing' AND locked_at IS NOT NULL)
    OR (status <> 'processing' AND locked_at IS NULL)
  )
);
CREATE INDEX notification_deliveries_claim_idx
  ON public.notification_deliveries(status, available_at, created_at)
  WHERE status IN ('pending', 'processing');

CREATE TRIGGER notification_preferences_updated
BEFORE UPDATE ON public.notification_preferences
FOR EACH ROW EXECUTE FUNCTION private.set_updated_at();
CREATE TRIGGER push_tokens_updated
BEFORE UPDATE ON public.push_tokens
FOR EACH ROW EXECUTE FUNCTION private.set_updated_at();
CREATE TRIGGER notification_deliveries_updated
BEFORE UPDATE ON public.notification_deliveries
FOR EACH ROW EXECUTE FUNCTION private.set_updated_at();

CREATE OR REPLACE FUNCTION private.assert_notification_recipient()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM public.couples couple
    JOIN public.couple_members member ON member.couple_id = couple.id
    WHERE couple.id = NEW.couple_id
      AND couple.status = 'active'
      AND member.user_id = NEW.recipient_id
      AND member.status = 'active'
  ) THEN
    RAISE EXCEPTION 'Notification recipient must be an active member of the active couple'
      USING ERRCODE = '42501';
  END IF;
  IF NEW.actor_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM public.couple_members member
    WHERE member.couple_id = NEW.couple_id
      AND member.user_id = NEW.actor_id
      AND member.status = 'active'
  ) THEN
    RAISE EXCEPTION 'Notification actor must be an active member of the couple'
      USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END;
$function$;
CREATE TRIGGER notifications_assert_recipient
BEFORE INSERT ON public.notifications
FOR EACH ROW EXECUTE FUNCTION private.assert_notification_recipient();

CREATE OR REPLACE FUNCTION private.assert_notification_delivery_owner()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE v_recipient uuid;
BEGIN
  SELECT recipient_id INTO v_recipient FROM public.notifications WHERE id = NEW.notification_id;
  IF v_recipient IS NULL OR NEW.recipient_id IS DISTINCT FROM v_recipient THEN
    RAISE EXCEPTION 'Delivery recipient must match its notification' USING ERRCODE = '42501';
  END IF;
  IF NEW.push_token_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM public.push_tokens token
    WHERE token.id = NEW.push_token_id
      AND token.user_id = NEW.recipient_id
      AND token.is_active
  ) THEN
    RAISE EXCEPTION 'Delivery token must be an active token owned by its recipient'
      USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END;
$function$;
CREATE TRIGGER notification_deliveries_assert_owner
BEFORE INSERT OR UPDATE ON public.notification_deliveries
FOR EACH ROW EXECUTE FUNCTION private.assert_notification_delivery_owner();

CREATE OR REPLACE FUNCTION public.create_notification(
  p_couple_id uuid,
  p_recipient_id uuid,
  p_actor_id uuid,
  p_type text,
  p_title text,
  p_body text,
  p_entity_type text,
  p_entity_id uuid,
  p_dedupe_key text
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE v_notification_id uuid;
BEGIN
  INSERT INTO public.notifications(
    couple_id, recipient_id, actor_id, notification_type, title, body,
    entity_type, entity_id, dedupe_key
  ) VALUES (
    p_couple_id, p_recipient_id, p_actor_id, p_type, p_title, COALESCE(p_body, ''),
    p_entity_type, p_entity_id, p_dedupe_key
  )
  ON CONFLICT (recipient_id, dedupe_key) DO UPDATE
    SET dedupe_key = EXCLUDED.dedupe_key
  RETURNING id INTO v_notification_id;
  RETURN v_notification_id;
END;
$function$;

-- Workers claim a bounded batch atomically. Expired processing leases are retried.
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
  RETURN QUERY
  WITH candidates AS (
    SELECT delivery.id
    FROM public.notification_deliveries delivery
    WHERE (
      (delivery.status = 'pending' AND delivery.available_at <= pg_catalog.clock_timestamp())
      OR (delivery.status = 'processing' AND delivery.locked_at < pg_catalog.clock_timestamp() - interval '5 minutes')
    )
      AND delivery.attempt_count < delivery.max_attempts
    ORDER BY delivery.available_at, delivery.created_at
    FOR UPDATE SKIP LOCKED
    LIMIT p_limit
  )
  UPDATE public.notification_deliveries delivery
  SET status = 'processing',
      locked_at = pg_catalog.clock_timestamp(),
      attempt_count = delivery.attempt_count + 1
  FROM candidates
  WHERE delivery.id = candidates.id
  RETURNING delivery.*;
END;
$function$;

CREATE OR REPLACE FUNCTION public.complete_notification_delivery(p_delivery_id uuid)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
BEGIN
  UPDATE public.notification_deliveries
  SET status = 'accepted_by_provider',
      locked_at = NULL,
      provider_accepted_at = pg_catalog.clock_timestamp(),
      last_error = NULL
  WHERE id = p_delivery_id AND status = 'processing';
  RETURN FOUND;
END;
$function$;

CREATE OR REPLACE FUNCTION public.fail_notification_delivery(
  p_delivery_id uuid,
  p_error text,
  p_retry_after interval DEFAULT interval '5 minutes'
)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE v_attempts integer; v_max integer;
BEGIN
  SELECT attempt_count, max_attempts INTO v_attempts, v_max
  FROM public.notification_deliveries
  WHERE id = p_delivery_id AND status = 'processing'
  FOR UPDATE;
  IF NOT FOUND THEN RETURN false; END IF;
  UPDATE public.notification_deliveries
  SET status = CASE WHEN v_attempts >= v_max THEN 'failed' ELSE 'pending' END,
      locked_at = NULL,
      available_at = CASE WHEN v_attempts >= v_max THEN available_at
        ELSE pg_catalog.clock_timestamp() + GREATEST(COALESCE(p_retry_after, interval '5 minutes'), interval '0 seconds') END,
      last_error = pg_catalog.left(COALESCE(p_error, 'Provider delivery failed'), 1000)
  WHERE id = p_delivery_id;
  RETURN true;
END;
$function$;

ALTER TABLE public.notification_preferences ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.notifications ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.push_tokens ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.notification_deliveries ENABLE ROW LEVEL SECURITY;

CREATE POLICY notification_preferences_owner ON public.notification_preferences
FOR ALL TO authenticated USING (
  user_id = (SELECT auth.uid())
  AND (
    private.is_current_user_active_couple_member(couple_id)
    OR private.is_current_or_former_couple_member(couple_id)
  )
) WITH CHECK (
  user_id = (SELECT auth.uid())
  AND private.is_current_user_active_couple_member(couple_id)
);
CREATE POLICY notifications_recipient_read ON public.notifications
FOR SELECT TO authenticated USING (
  recipient_id = (SELECT auth.uid())
  AND (
    private.is_current_user_active_couple_member(couple_id)
    OR private.is_current_or_former_couple_member(couple_id)
  )
);
CREATE POLICY notifications_recipient_update ON public.notifications
FOR UPDATE TO authenticated USING (
  recipient_id = (SELECT auth.uid())
  AND (
    private.is_current_user_active_couple_member(couple_id)
    OR private.is_current_or_former_couple_member(couple_id)
  )
) WITH CHECK (recipient_id = (SELECT auth.uid()));
CREATE POLICY push_tokens_owner ON public.push_tokens
FOR ALL TO authenticated USING (user_id = (SELECT auth.uid()))
WITH CHECK (user_id = (SELECT auth.uid()));

REVOKE ALL ON TABLE public.notification_preferences, public.notifications,
  public.push_tokens, public.notification_deliveries FROM anon, authenticated;
GRANT SELECT, INSERT, UPDATE ON public.notification_preferences TO authenticated;
GRANT SELECT ON public.notifications TO authenticated;
GRANT UPDATE (read_at, dismissed_at) ON public.notifications TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.push_tokens TO authenticated;
GRANT ALL ON public.notification_preferences, public.notifications,
  public.push_tokens, public.notification_deliveries TO service_role;

REVOKE ALL ON FUNCTION private.assert_notification_recipient() FROM PUBLIC;
REVOKE ALL ON FUNCTION private.assert_notification_delivery_owner() FROM PUBLIC;
REVOKE ALL ON FUNCTION public.create_notification(uuid, uuid, uuid, text, text, text, text, uuid, text)
  FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.claim_notification_deliveries(integer) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.complete_notification_delivery(uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.fail_notification_delivery(uuid, text, interval) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.create_notification(uuid, uuid, uuid, text, text, text, text, uuid, text) TO service_role;
GRANT EXECUTE ON FUNCTION public.claim_notification_deliveries(integer) TO service_role;
GRANT EXECUTE ON FUNCTION public.complete_notification_delivery(uuid) TO service_role;
GRANT EXECUTE ON FUNCTION public.fail_notification_delivery(uuid, text, interval) TO service_role;
