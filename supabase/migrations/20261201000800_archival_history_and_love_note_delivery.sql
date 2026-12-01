-- Historical couple access and archive-safe Love Note lifecycle.
-- Existing migrations are immutable; this migration adds the archive boundary.

CREATE OR REPLACE FUNCTION private.is_current_or_former_couple_member(p_couple_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
  SELECT EXISTS (
    SELECT 1
    FROM public.couple_members AS member
    JOIN public.couples AS couple ON couple.id = member.couple_id
    WHERE member.couple_id = p_couple_id
      AND member.user_id = auth.uid()
      AND couple.status = 'archived'
      AND member.status = 'ended'
  );
$function$;

REVOKE ALL ON FUNCTION private.is_current_or_former_couple_member(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.is_current_or_former_couple_member(uuid) TO authenticated, service_role;

-- The status constraint is extended without rewriting any existing records.
ALTER TABLE public.love_notes DROP CONSTRAINT love_notes_status_check;
ALTER TABLE public.love_notes
  ADD CONSTRAINT love_notes_status_check
  CHECK (status IN ('draft', 'scheduled', 'sent', 'delivered', 'opened', 'cancelled'));

ALTER TABLE public.love_notes DROP CONSTRAINT love_notes_schedule_state_check;
ALTER TABLE public.love_notes
  ADD CONSTRAINT love_notes_schedule_state_check
  CHECK (
    (status = 'scheduled' AND scheduled_for IS NOT NULL)
    OR (status <> 'scheduled' AND scheduled_for IS NULL)
  );

ALTER TABLE public.love_notes DROP CONSTRAINT love_notes_timestamps_check;
ALTER TABLE public.love_notes
  ADD CONSTRAINT love_notes_timestamps_check CHECK (
    (status IN ('draft', 'scheduled') AND sent_at IS NULL AND delivered_at IS NULL AND opened_at IS NULL)
    OR (status = 'cancelled' AND delivered_at IS NULL AND opened_at IS NULL)
    OR (status = 'sent' AND sent_at IS NOT NULL AND delivered_at IS NULL AND opened_at IS NULL)
    OR (status = 'delivered' AND sent_at IS NOT NULL AND delivered_at IS NOT NULL AND opened_at IS NULL)
    OR (status = 'opened' AND sent_at IS NOT NULL AND delivered_at IS NOT NULL AND opened_at IS NOT NULL)
  );

CREATE OR REPLACE FUNCTION private.assert_love_note_state()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_member_count integer;
  v_internal_archive boolean := COALESCE(
    pg_catalog.current_setting('priki.internal_archive', true) = 'on', false
  );
BEGIN
  IF TG_OP = 'INSERT' THEN
    IF auth.uid() IS NOT NULL AND NEW.sender_id IS DISTINCT FROM auth.uid() THEN
      RAISE EXCEPTION 'A love note can only be created by its sender' USING ERRCODE = '42501';
    END IF;
    IF NEW.status NOT IN ('draft', 'scheduled', 'sent') THEN
      RAISE EXCEPTION 'A new love note must be a draft, scheduled, or sent' USING ERRCODE = '23514';
    END IF;

    SELECT pg_catalog.count(*)::integer INTO v_member_count
    FROM public.couple_members AS member
    JOIN public.couples AS couple ON couple.id = member.couple_id
    WHERE member.couple_id = NEW.couple_id
      AND member.status = 'active'
      AND couple.status = 'active'
      AND member.user_id IN (NEW.sender_id, NEW.recipient_id);

    IF v_member_count <> 2 THEN
      RAISE EXCEPTION 'Love note sender and recipient must be the two active couple members'
        USING ERRCODE = '42501';
    END IF;
    IF NEW.status = 'scheduled' AND NEW.scheduled_for <= pg_catalog.clock_timestamp() THEN
      RAISE EXCEPTION 'A scheduled love note must be scheduled in the future' USING ERRCODE = '22023';
    END IF;
    IF NEW.status = 'sent' THEN
      NEW.sent_at := COALESCE(NEW.sent_at, pg_catalog.clock_timestamp());
    END IF;
    RETURN NEW;
  END IF;

  IF NEW.id IS DISTINCT FROM OLD.id
     OR NEW.couple_id IS DISTINCT FROM OLD.couple_id
     OR NEW.sender_id IS DISTINCT FROM OLD.sender_id
     OR NEW.recipient_id IS DISTINCT FROM OLD.recipient_id
     OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
    RAISE EXCEPTION 'Love note identity and participants are immutable' USING ERRCODE = '23514';
  END IF;

  IF v_internal_archive THEN
    IF NOT (OLD.status IN ('scheduled', 'sent') AND NEW.status = 'cancelled') THEN
      RAISE EXCEPTION 'Archive may only cancel scheduled or pending notes' USING ERRCODE = '42501';
    END IF;
    NEW.scheduled_for := NULL;
    RETURN NEW;
  END IF;

  IF NOT (
    (OLD.status IN ('draft', 'scheduled') AND NEW.status IN ('draft', 'scheduled', 'sent', 'cancelled'))
    OR (OLD.status = 'sent' AND NEW.status IN ('delivered', 'cancelled'))
    OR (OLD.status = 'delivered' AND NEW.status = 'opened')
    OR (OLD.status = NEW.status AND OLD.status IN ('draft', 'scheduled'))
  ) THEN
    RAISE EXCEPTION 'Invalid love note lifecycle transition: % to %', OLD.status, NEW.status
      USING ERRCODE = '23514';
  END IF;

  IF auth.uid() IS NOT NULL THEN
    IF auth.uid() = OLD.sender_id THEN
      IF OLD.status NOT IN ('draft', 'scheduled')
         OR NEW.status NOT IN ('draft', 'scheduled', 'sent', 'cancelled') THEN
        RAISE EXCEPTION 'Only draft or scheduled notes can be edited, sent, or cancelled by their sender'
          USING ERRCODE = '42501';
      END IF;
    ELSIF auth.uid() = OLD.recipient_id THEN
      IF OLD.status <> 'delivered'
         OR NEW.status <> 'opened'
         OR NEW.title IS DISTINCT FROM OLD.title
         OR NEW.body IS DISTINCT FROM OLD.body
         OR NEW.scheduled_for IS DISTINCT FROM OLD.scheduled_for
         OR NEW.sent_at IS DISTINCT FROM OLD.sent_at
         OR NEW.delivered_at IS DISTINCT FROM OLD.delivered_at
         OR NEW.updated_at IS DISTINCT FROM OLD.updated_at
         OR NEW.version IS DISTINCT FROM OLD.version THEN
        RAISE EXCEPTION 'Only the recipient can open a delivered love note' USING ERRCODE = '42501';
      END IF;
    ELSE
      RAISE EXCEPTION 'Only the sender or recipient can update a love note' USING ERRCODE = '42501';
    END IF;
  END IF;

  IF NEW.status = 'scheduled' AND NEW.scheduled_for <= pg_catalog.clock_timestamp() THEN
    RAISE EXCEPTION 'A scheduled love note must be scheduled in the future' USING ERRCODE = '22023';
  END IF;
  IF NEW.status = 'sent' AND OLD.status <> 'sent' THEN
    NEW.sent_at := pg_catalog.clock_timestamp();
    NEW.scheduled_for := NULL;
  ELSIF NEW.status = 'delivered' AND OLD.status <> 'delivered' THEN
    IF NOT EXISTS (
      SELECT 1 FROM public.couples AS couple
      WHERE couple.id = OLD.couple_id AND couple.status = 'active'
    ) THEN
      RAISE EXCEPTION 'Archived relationships cannot deliver Love Notes' USING ERRCODE = '42501';
    END IF;
    NEW.delivered_at := pg_catalog.clock_timestamp();
  ELSIF NEW.status = 'opened' AND OLD.status <> 'opened' THEN
    NEW.opened_at := pg_catalog.clock_timestamp();
  ELSIF NEW.status = 'cancelled' THEN
    NEW.scheduled_for := NULL;
  END IF;
  RETURN NEW;
END;
$function$;

-- Archive and delivery serialize on the couple row first, then the note rows.
-- This common lock order prevents a delivery worker from racing archival.
CREATE OR REPLACE FUNCTION public.archive_couple(p_couple_id uuid)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_user_id uuid := auth.uid();
  v_status text;
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Authentication is required' USING ERRCODE = '28000';
  END IF;

  SELECT couple.status INTO v_status
  FROM public.couples AS couple
  WHERE couple.id = p_couple_id
    AND EXISTS (
      SELECT 1 FROM public.couple_members AS member
      WHERE member.couple_id = couple.id
        AND member.user_id = v_user_id
        AND member.status = 'active'
    )
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'An active couple membership is required' USING ERRCODE = '42501';
  END IF;
  IF v_status = 'archived' THEN
    RETURN false;
  END IF;

  PERFORM pg_catalog.set_config('priki.internal_archive', 'on', true);
  UPDATE public.love_notes
  SET status = 'cancelled'
  WHERE couple_id = p_couple_id
    AND status IN ('scheduled', 'sent');
  PERFORM pg_catalog.set_config('priki.internal_archive', 'off', true);

  UPDATE public.couples
  SET status = 'archived',
      archived_at = pg_catalog.clock_timestamp()
  WHERE id = p_couple_id AND status = 'active';

  RETURN FOUND;
END;
$function$;

CREATE OR REPLACE FUNCTION public.deliver_love_note(p_note_id uuid)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_couple_id uuid;
  v_status text;
BEGIN
  -- The caller is a trusted delivery worker. Only service_role may execute.
  SELECT note.couple_id INTO v_couple_id
  FROM public.love_notes AS note
  WHERE note.id = p_note_id;
  IF v_couple_id IS NULL THEN
    RETURN false;
  END IF;

  PERFORM 1 FROM public.couples AS couple
  WHERE couple.id = v_couple_id AND couple.status = 'active'
  FOR UPDATE;
  IF NOT FOUND THEN
    RETURN false;
  END IF;

  SELECT note.status INTO v_status
  FROM public.love_notes AS note
  WHERE note.id = p_note_id AND note.couple_id = v_couple_id
  FOR UPDATE;
  IF NOT FOUND OR v_status <> 'sent' THEN
    RETURN false;
  END IF;

  UPDATE public.love_notes
  SET status = 'delivered'
  WHERE id = p_note_id AND status = 'sent';
  RETURN FOUND;
END;
$function$;

REVOKE ALL ON FUNCTION public.archive_couple(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.archive_couple(uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.deliver_love_note(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.deliver_love_note(uuid) TO service_role;

-- Historical shared reads: the archived membership row is retained and is the
-- authorization proof. Writes remain governed by the original active-only policies.
DROP POLICY memories_select_active_couple ON public.memories;
CREATE POLICY memories_select_current_or_historical_members
ON public.memories FOR SELECT TO authenticated
USING (
  deleted_at IS NULL
  AND (
    private.is_current_user_active_couple_member(couple_id)
    OR private.is_current_or_former_couple_member(couple_id)
  )
);

DROP POLICY memory_media_select_active_couple ON public.memory_media;
CREATE POLICY memory_media_select_current_or_historical_members
ON public.memory_media FOR SELECT TO authenticated
USING (
  (
    private.is_current_user_active_couple_member(couple_id)
    OR private.is_current_or_former_couple_member(couple_id)
  )
  AND EXISTS (
    SELECT 1 FROM public.memories AS memory
    WHERE memory.id = memory_media.memory_id AND memory.deleted_at IS NULL
  )
);

DROP POLICY affection_events_select_active_couple ON public.affection_events;
CREATE POLICY affection_events_select_current_or_historical_members
ON public.affection_events FOR SELECT TO authenticated
USING (
  private.is_current_user_active_couple_member(couple_id)
  OR private.is_current_or_former_couple_member(couple_id)
);

DROP POLICY affection_event_reads_select_active_couple ON public.affection_event_reads;
CREATE POLICY affection_event_reads_select_current_or_historical_members
ON public.affection_event_reads FOR SELECT TO authenticated
USING (
  private.is_current_user_active_couple_member(couple_id)
  OR private.is_current_or_former_couple_member(couple_id)
);

DROP POLICY love_reasons_select_curated_or_active_couple ON public.love_reasons;
CREATE POLICY love_reasons_select_curated_or_historical_couple
ON public.love_reasons FOR SELECT TO authenticated
USING (
  is_curated
  OR private.is_current_user_active_couple_member(couple_id)
  OR private.is_current_or_former_couple_member(couple_id)
);

DROP POLICY love_notes_update_sender_or_open_recipient ON public.love_notes;
CREATE POLICY love_notes_update_sender_or_open_recipient
ON public.love_notes FOR UPDATE
USING (
  private.is_current_user_active_couple_member(couple_id)
  AND ((sender_id = (SELECT auth.uid()) AND status IN ('draft', 'scheduled'))
    OR (recipient_id = (SELECT auth.uid()) AND status = 'delivered'))
)
WITH CHECK (
  private.is_current_user_active_couple_member(couple_id)
  AND ((sender_id = (SELECT auth.uid()) AND status IN ('draft', 'scheduled', 'sent', 'cancelled'))
    OR (recipient_id = (SELECT auth.uid()) AND status = 'opened'))
);

DROP POLICY love_notes_select_sender_or_delivered_recipient ON public.love_notes;
CREATE POLICY love_notes_select_current_or_historical_participants
ON public.love_notes FOR SELECT TO authenticated
USING (
  (
    private.is_current_user_active_couple_member(couple_id)
    OR private.is_current_or_former_couple_member(couple_id)
  )
  AND (
    sender_id = (SELECT auth.uid())
    OR (recipient_id = (SELECT auth.uid()) AND status IN ('delivered', 'opened'))
  )
);

DROP POLICY love_note_media_select_available_note ON public.love_note_media;
CREATE POLICY love_note_media_select_current_or_historical_note
ON public.love_note_media FOR SELECT TO authenticated
USING (
  (
    private.is_current_user_active_couple_member(couple_id)
    OR private.is_current_or_former_couple_member(couple_id)
  )
  AND EXISTS (
    SELECT 1 FROM public.love_notes AS note
    WHERE note.id = love_note_media.note_id
      AND (
        note.sender_id = (SELECT auth.uid())
        OR note.status IN ('delivered', 'opened')
      )
  )
);

DROP POLICY love_note_reactions_select_couple ON public.love_note_reactions;
CREATE POLICY love_note_reactions_select_current_or_historical_couple
ON public.love_note_reactions FOR SELECT TO authenticated
USING (
  EXISTS (
    SELECT 1 FROM public.love_notes AS note
    WHERE note.id = love_note_reactions.note_id
      AND (
        private.is_current_user_active_couple_member(note.couple_id)
        OR private.is_current_or_former_couple_member(note.couple_id)
      )
      AND (note.sender_id = (SELECT auth.uid()) OR note.recipient_id = (SELECT auth.uid()))
  )
);

-- Personal favorites and read receipts remain owner/recipient-only. Inserts
-- and deletes retain their original active-membership requirements.
CREATE OR REPLACE FUNCTION private.can_access_priki_media_object(p_name text)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
  SELECT (
    private.is_current_user_active_couple_member(private.priki_media_path_couple_id(p_name))
    OR private.is_current_or_former_couple_member(private.priki_media_path_couple_id(p_name))
  )
  AND (
    EXISTS (
      SELECT 1 FROM public.memory_media AS media
      JOIN public.memories AS memory ON memory.id = media.memory_id
      WHERE media.object_path = p_name AND memory.deleted_at IS NULL
    )
    OR EXISTS (
      SELECT 1 FROM public.love_note_media AS media
      JOIN public.love_notes AS note ON note.id = media.note_id
      WHERE media.object_path = p_name
        AND (
          note.sender_id = auth.uid()
          OR note.status IN ('delivered', 'opened')
        )
    )
  );
$function$;

REVOKE ALL ON FUNCTION private.assert_love_note_state() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION private.assert_love_note_state() TO authenticated, service_role;
