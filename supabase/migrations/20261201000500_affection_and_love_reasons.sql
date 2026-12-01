-- Priki affection events, recipient read receipts, and love reasons.

CREATE TABLE public.affection_events (
  id uuid PRIMARY KEY DEFAULT extensions.gen_random_uuid(),
  couple_id uuid NOT NULL REFERENCES public.couples (id) ON DELETE CASCADE,
  sender_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE RESTRICT,
  recipient_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE RESTRICT,
  event_type text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  CONSTRAINT affection_events_type_check CHECK (event_type IN ('hug', 'kiss')),
  CONSTRAINT affection_events_distinct_people_check CHECK (sender_id <> recipient_id)
);

CREATE INDEX affection_events_couple_created_idx
  ON public.affection_events (couple_id, created_at DESC);

CREATE INDEX affection_events_recipient_created_idx
  ON public.affection_events (recipient_id, created_at DESC);

-- Append-only event log. The two users must be the active members of the
-- same active couple; a client can only send as itself.
CREATE OR REPLACE FUNCTION private.assert_affection_event_members()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_member_count integer;
BEGIN
  IF auth.uid() IS NOT NULL AND NEW.sender_id IS DISTINCT FROM auth.uid() THEN
    RAISE EXCEPTION 'Affection events can only be sent by the current user'
      USING ERRCODE = '42501';
  END IF;

  SELECT pg_catalog.count(*)::integer
  INTO v_member_count
  FROM public.couple_members AS member
  JOIN public.couples AS couple
    ON couple.id = member.couple_id
  WHERE member.couple_id = NEW.couple_id
    AND member.status = 'active'
    AND couple.status = 'active'
    AND member.user_id IN (NEW.sender_id, NEW.recipient_id);

  IF v_member_count <> 2 OR NEW.sender_id = NEW.recipient_id THEN
    RAISE EXCEPTION 'Sender and recipient must be the two members of an active couple'
      USING ERRCODE = '42501';
  END IF;

  RETURN NEW;
END;
$function$;

CREATE TRIGGER affection_events_validate_members
BEFORE INSERT ON public.affection_events
FOR EACH ROW EXECUTE FUNCTION private.assert_affection_event_members();

CREATE TABLE public.affection_event_reads (
  event_id uuid PRIMARY KEY REFERENCES public.affection_events (id) ON DELETE CASCADE,
  couple_id uuid NOT NULL REFERENCES public.couples (id) ON DELETE CASCADE,
  recipient_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE RESTRICT,
  read_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp()
);

CREATE INDEX affection_event_reads_couple_idx
  ON public.affection_event_reads (couple_id, read_at DESC);

-- A read receipt is a one-way, recipient-owned marker. The sender may read
-- the receipt but cannot create, alter, or remove it.
CREATE OR REPLACE FUNCTION private.assert_affection_read_recipient()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_event_recipient uuid;
  v_event_couple uuid;
BEGIN
  SELECT event.recipient_id, event.couple_id
  INTO v_event_recipient, v_event_couple
  FROM public.affection_events AS event
  WHERE event.id = NEW.event_id;

  IF v_event_recipient IS NULL
     OR NEW.recipient_id IS DISTINCT FROM v_event_recipient
     OR NEW.couple_id IS DISTINCT FROM v_event_couple
     OR (auth.uid() IS NOT NULL AND NEW.recipient_id IS DISTINCT FROM auth.uid()) THEN
    RAISE EXCEPTION 'Only the affection recipient can mark the event as read'
      USING ERRCODE = '42501';
  END IF;

  RETURN NEW;
END;
$function$;

CREATE TRIGGER affection_event_reads_validate_recipient
BEFORE INSERT ON public.affection_event_reads
FOR EACH ROW EXECUTE FUNCTION private.assert_affection_read_recipient();

CREATE TABLE public.love_reasons (
  id uuid PRIMARY KEY DEFAULT extensions.gen_random_uuid(),
  couple_id uuid REFERENCES public.couples (id) ON DELETE CASCADE,
  text text NOT NULL,
  created_by uuid REFERENCES auth.users (id) ON DELETE RESTRICT,
  is_curated boolean NOT NULL DEFAULT false,
  created_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  updated_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  version integer NOT NULL DEFAULT 1,
  CONSTRAINT love_reasons_text_check
    CHECK (pg_catalog.char_length(pg_catalog.btrim(text)) BETWEEN 1 AND 240),
  CONSTRAINT love_reasons_scope_check CHECK (
    (is_curated = true AND couple_id IS NULL AND created_by IS NULL)
    OR (is_curated = false AND couple_id IS NOT NULL AND created_by IS NOT NULL)
  ),
  CONSTRAINT love_reasons_version_check CHECK (version >= 1)
);

CREATE INDEX love_reasons_couple_created_idx
  ON public.love_reasons (couple_id, created_at DESC)
  WHERE is_curated = false;

CREATE TABLE public.love_reason_favorites (
  reason_id uuid NOT NULL REFERENCES public.love_reasons (id) ON DELETE CASCADE,
  user_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  created_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  PRIMARY KEY (reason_id, user_id)
);

CREATE INDEX love_reason_favorites_user_idx
  ON public.love_reason_favorites (user_id, created_at DESC);

CREATE TRIGGER love_reasons_set_updated_at_and_version
BEFORE UPDATE ON public.love_reasons
FOR EACH ROW EXECUTE FUNCTION private.set_updated_at_and_version();

CREATE OR REPLACE FUNCTION private.assert_love_reason_owner()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
BEGIN
  IF OLD.is_curated
     OR NEW.is_curated
     OR NEW.id IS DISTINCT FROM OLD.id
     OR NEW.couple_id IS DISTINCT FROM OLD.couple_id
     OR NEW.created_by IS DISTINCT FROM OLD.created_by
     OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
    RAISE EXCEPTION 'Curated love reasons and reason ownership are immutable'
      USING ERRCODE = '42501';
  END IF;

  IF auth.uid() IS NOT NULL AND NEW.created_by IS DISTINCT FROM auth.uid() THEN
    RAISE EXCEPTION 'Only the creator can edit a love reason'
      USING ERRCODE = '42501';
  END IF;

  RETURN NEW;
END;
$function$;

CREATE TRIGGER love_reasons_assert_owner
BEFORE UPDATE ON public.love_reasons
FOR EACH ROW EXECUTE FUNCTION private.assert_love_reason_owner();

CREATE OR REPLACE FUNCTION private.assert_love_reason_favorite_access()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_couple_id uuid;
  v_is_curated boolean;
BEGIN
  SELECT reason.couple_id, reason.is_curated
  INTO v_couple_id, v_is_curated
  FROM public.love_reasons AS reason
  WHERE reason.id = NEW.reason_id;

  IF (auth.uid() IS NOT NULL AND NEW.user_id IS DISTINCT FROM auth.uid())
     OR (NOT COALESCE(v_is_curated, false)
         AND NOT private.is_current_user_active_couple_member(v_couple_id)) THEN
    RAISE EXCEPTION 'You can only favorite reasons available to you'
      USING ERRCODE = '42501';
  END IF;

  RETURN NEW;
END;
$function$;

CREATE TRIGGER love_reason_favorites_validate_access
BEFORE INSERT ON public.love_reason_favorites
FOR EACH ROW EXECUTE FUNCTION private.assert_love_reason_favorite_access();

-- Small built-in starter set. User-authored reasons remain couple-scoped.
INSERT INTO public.love_reasons (text, is_curated)
VALUES
  ('You make ordinary days feel special.', true),
  ('I love how you make me laugh.', true),
  ('You make distance feel a little smaller.', true),
  ('I feel safe being myself with you.', true),
  ('You remember the little things.', true),
  ('You make me want to be better.', true),
  ('I love the way you see the world.', true),
  ('You are my favorite person to share good news with.', true);

ALTER TABLE public.affection_events ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.affection_event_reads ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.love_reasons ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.love_reason_favorites ENABLE ROW LEVEL SECURITY;

CREATE POLICY affection_events_select_active_couple
ON public.affection_events FOR SELECT TO authenticated
USING (private.is_current_user_active_couple_member(couple_id));

CREATE POLICY affection_events_insert_sender
ON public.affection_events FOR INSERT TO authenticated
WITH CHECK (
  sender_id = (SELECT auth.uid())
  AND private.is_current_user_active_couple_member(couple_id)
);

CREATE POLICY affection_event_reads_select_active_couple
ON public.affection_event_reads FOR SELECT TO authenticated
USING (private.is_current_user_active_couple_member(couple_id));

CREATE POLICY affection_event_reads_insert_recipient
ON public.affection_event_reads FOR INSERT TO authenticated
WITH CHECK (
  recipient_id = (SELECT auth.uid())
  AND private.is_current_user_active_couple_member(couple_id)
);

CREATE POLICY love_reasons_select_curated_or_active_couple
ON public.love_reasons FOR SELECT TO authenticated
USING (
  is_curated
  OR private.is_current_user_active_couple_member(couple_id)
);

CREATE POLICY love_reasons_insert_creator
ON public.love_reasons FOR INSERT TO authenticated
WITH CHECK (
  is_curated = false
  AND created_by = (SELECT auth.uid())
  AND private.is_current_user_active_couple_member(couple_id)
);

CREATE POLICY love_reasons_update_creator
ON public.love_reasons FOR UPDATE TO authenticated
USING (
  is_curated = false
  AND created_by = (SELECT auth.uid())
  AND private.is_current_user_active_couple_member(couple_id)
)
WITH CHECK (
  is_curated = false
  AND created_by = (SELECT auth.uid())
  AND private.is_current_user_active_couple_member(couple_id)
);

CREATE POLICY love_reasons_delete_creator
ON public.love_reasons FOR DELETE TO authenticated
USING (
  is_curated = false
  AND created_by = (SELECT auth.uid())
  AND private.is_current_user_active_couple_member(couple_id)
);

CREATE POLICY love_reason_favorites_select_owner
ON public.love_reason_favorites FOR SELECT TO authenticated
USING (user_id = (SELECT auth.uid()));

CREATE POLICY love_reason_favorites_insert_owner
ON public.love_reason_favorites FOR INSERT TO authenticated
WITH CHECK (
  user_id = (SELECT auth.uid())
  AND (
    EXISTS (
      SELECT 1 FROM public.love_reasons AS reason
      WHERE reason.id = reason_id AND reason.is_curated
    )
    OR EXISTS (
      SELECT 1 FROM public.love_reasons AS reason
      WHERE reason.id = reason_id
        AND private.is_current_user_active_couple_member(reason.couple_id)
    )
  )
);

CREATE POLICY love_reason_favorites_delete_owner
ON public.love_reason_favorites FOR DELETE TO authenticated
USING (user_id = (SELECT auth.uid()));

REVOKE ALL ON TABLE
  public.affection_events,
  public.affection_event_reads,
  public.love_reasons,
  public.love_reason_favorites
FROM anon, authenticated;

GRANT SELECT, INSERT ON TABLE public.affection_events TO authenticated;
GRANT SELECT, INSERT ON TABLE public.affection_event_reads TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.love_reasons TO authenticated;
GRANT SELECT, INSERT, DELETE ON TABLE public.love_reason_favorites TO authenticated;

GRANT ALL ON TABLE
  public.affection_events,
  public.affection_event_reads,
  public.love_reasons,
  public.love_reason_favorites
TO service_role;

REVOKE ALL ON FUNCTION private.assert_affection_event_members() FROM PUBLIC;
REVOKE ALL ON FUNCTION private.assert_affection_read_recipient() FROM PUBLIC;
REVOKE ALL ON FUNCTION private.assert_love_reason_owner() FROM PUBLIC;
REVOKE ALL ON FUNCTION private.assert_love_reason_favorite_access() FROM PUBLIC;

GRANT EXECUTE ON FUNCTION private.assert_affection_event_members() TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION private.assert_affection_read_recipient() TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION private.assert_love_reason_owner() TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION private.assert_love_reason_favorite_access() TO authenticated, service_role;
