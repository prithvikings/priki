-- Priki Love Notes: lifecycle, private attachment metadata, reactions, and personal favorites.
-- "sent" is the accepted outbound state; a trusted delivery worker advances it to
-- "delivered". Opening is recipient-controlled. No delivery worker is created here.

CREATE TABLE public.love_notes (
  id uuid PRIMARY KEY DEFAULT extensions.gen_random_uuid(),
  couple_id uuid NOT NULL REFERENCES public.couples (id) ON DELETE CASCADE,
  sender_id uuid NOT NULL DEFAULT auth.uid() REFERENCES auth.users (id) ON DELETE RESTRICT,
  recipient_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE RESTRICT,
  title text NOT NULL DEFAULT '',
  body text NOT NULL,
  status text NOT NULL DEFAULT 'draft',
  scheduled_for timestamptz,
  sent_at timestamptz,
  delivered_at timestamptz,
  opened_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  updated_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  version integer NOT NULL DEFAULT 1,
  CONSTRAINT love_notes_title_check CHECK (pg_catalog.char_length(title) <= 80),
  CONSTRAINT love_notes_body_check CHECK (pg_catalog.char_length(pg_catalog.btrim(body)) BETWEEN 1 AND 1200),
  CONSTRAINT love_notes_status_check CHECK (status IN ('draft', 'scheduled', 'sent', 'delivered', 'opened')),
  CONSTRAINT love_notes_people_check CHECK (sender_id <> recipient_id),
  CONSTRAINT love_notes_schedule_state_check CHECK (
    (status = 'scheduled' AND scheduled_for IS NOT NULL)
    OR (status <> 'scheduled' AND scheduled_for IS NULL)
  ),
  CONSTRAINT love_notes_timestamps_check CHECK (
    (status IN ('draft', 'scheduled') AND sent_at IS NULL AND delivered_at IS NULL AND opened_at IS NULL)
    OR (status = 'sent' AND sent_at IS NOT NULL AND delivered_at IS NULL AND opened_at IS NULL)
    OR (status = 'delivered' AND sent_at IS NOT NULL AND delivered_at IS NOT NULL AND opened_at IS NULL)
    OR (status = 'opened' AND sent_at IS NOT NULL AND delivered_at IS NOT NULL AND opened_at IS NOT NULL)
  ),
  CONSTRAINT love_notes_version_check CHECK (version >= 1)
);

CREATE INDEX love_notes_couple_created_idx ON public.love_notes (couple_id, created_at DESC);
CREATE INDEX love_notes_sender_status_idx ON public.love_notes (sender_id, status, updated_at DESC);
CREATE INDEX love_notes_recipient_status_idx ON public.love_notes (recipient_id, status, delivered_at DESC);
CREATE INDEX love_notes_due_schedule_idx ON public.love_notes (scheduled_for) WHERE status = 'scheduled';

CREATE OR REPLACE FUNCTION private.assert_love_note_state()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_member_count integer;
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

  IF NOT (
    (OLD.status IN ('draft', 'scheduled') AND NEW.status IN ('draft', 'scheduled', 'sent'))
    OR (OLD.status = 'sent' AND NEW.status = 'delivered')
    OR (OLD.status = 'delivered' AND NEW.status = 'opened')
    OR (OLD.status = NEW.status AND OLD.status IN ('draft', 'scheduled'))
  ) THEN
    RAISE EXCEPTION 'Invalid love note lifecycle transition: % to %', OLD.status, NEW.status
      USING ERRCODE = '23514';
  END IF;

  IF auth.uid() IS NOT NULL THEN
    IF auth.uid() = OLD.sender_id THEN
      IF OLD.status NOT IN ('draft', 'scheduled')
         OR NEW.status NOT IN ('draft', 'scheduled', 'sent') THEN
        RAISE EXCEPTION 'Only draft or scheduled love notes can be edited or sent by their creator'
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
    NEW.delivered_at := pg_catalog.clock_timestamp();
  ELSIF NEW.status = 'opened' AND OLD.status <> 'opened' THEN
    NEW.opened_at := pg_catalog.clock_timestamp();
  END IF;
  RETURN NEW;
END;
$function$;

CREATE TRIGGER love_notes_assert_state
BEFORE INSERT OR UPDATE ON public.love_notes
FOR EACH ROW EXECUTE FUNCTION private.assert_love_note_state();
CREATE TRIGGER love_notes_set_updated_at_and_version
BEFORE UPDATE ON public.love_notes
FOR EACH ROW EXECUTE FUNCTION private.set_updated_at_and_version();

-- The current composer supports one optional photo per Love Note.
CREATE TABLE public.love_note_media (
  id uuid PRIMARY KEY DEFAULT extensions.gen_random_uuid(),
  couple_id uuid NOT NULL REFERENCES public.couples (id) ON DELETE CASCADE,
  note_id uuid NOT NULL UNIQUE REFERENCES public.love_notes (id) ON DELETE CASCADE,
  created_by uuid NOT NULL DEFAULT auth.uid() REFERENCES auth.users (id) ON DELETE RESTRICT,
  bucket_id text NOT NULL DEFAULT 'priki-private-media',
  object_path text NOT NULL UNIQUE,
  mime_type text NOT NULL,
  byte_size bigint NOT NULL,
  width integer,
  height integer,
  created_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  CONSTRAINT love_note_media_bucket_check CHECK (bucket_id = 'priki-private-media'),
  CONSTRAINT love_note_media_mime_check CHECK (mime_type IN ('image/jpeg', 'image/png', 'image/webp', 'image/heic')),
  CONSTRAINT love_note_media_size_check CHECK (byte_size BETWEEN 1 AND 10485760),
  CONSTRAINT love_note_media_width_check CHECK (width IS NULL OR width > 0),
  CONSTRAINT love_note_media_height_check CHECK (height IS NULL OR height > 0),
  CONSTRAINT love_note_media_object_path_check CHECK (
    object_path ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\.(jpg|jpeg|png|webp|heic)$'
  )
);
CREATE INDEX love_note_media_couple_idx ON public.love_note_media (couple_id, created_at DESC);

CREATE OR REPLACE FUNCTION private.assert_love_note_media_owner()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_note_couple uuid;
  v_note_sender uuid;
  v_note_status text;
BEGIN
  SELECT note.couple_id, note.sender_id, note.status
  INTO v_note_couple, v_note_sender, v_note_status
  FROM public.love_notes AS note WHERE note.id = NEW.note_id;

  IF v_note_couple IS NULL
     OR NEW.couple_id IS DISTINCT FROM v_note_couple
     OR NEW.created_by IS DISTINCT FROM v_note_sender
     OR v_note_status NOT IN ('draft', 'scheduled')
     OR (auth.uid() IS NOT NULL AND NEW.created_by IS DISTINCT FROM auth.uid())
     OR NEW.object_path NOT LIKE NEW.couple_id::text || '/' || NEW.created_by::text || '/%' THEN
    RAISE EXCEPTION 'Love note media must belong to its creator while the note is editable'
      USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END;
$function$;
CREATE TRIGGER love_note_media_assert_owner
BEFORE INSERT ON public.love_note_media
FOR EACH ROW EXECUTE FUNCTION private.assert_love_note_media_owner();

CREATE TABLE public.love_note_reactions (
  note_id uuid NOT NULL REFERENCES public.love_notes (id) ON DELETE CASCADE,
  user_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  reaction text NOT NULL DEFAULT 'heart',
  created_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  PRIMARY KEY (note_id, user_id),
  CONSTRAINT love_note_reactions_type_check CHECK (reaction = 'heart')
);
CREATE INDEX love_note_reactions_user_idx ON public.love_note_reactions (user_id, created_at DESC);

CREATE OR REPLACE FUNCTION private.assert_love_note_reaction_recipient()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_recipient uuid;
  v_status text;
BEGIN
  SELECT note.recipient_id, note.status INTO v_recipient, v_status
  FROM public.love_notes AS note WHERE note.id = NEW.note_id;
  IF v_recipient IS NULL
     OR NEW.user_id IS DISTINCT FROM v_recipient
     OR v_status NOT IN ('delivered', 'opened')
     OR (auth.uid() IS NOT NULL AND NEW.user_id IS DISTINCT FROM auth.uid()) THEN
    RAISE EXCEPTION 'Only the recipient can heart a delivered love note' USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END;
$function$;
CREATE TRIGGER love_note_reactions_assert_recipient
BEFORE INSERT ON public.love_note_reactions
FOR EACH ROW EXECUTE FUNCTION private.assert_love_note_reaction_recipient();

CREATE TABLE public.love_note_favorites (
  note_id uuid NOT NULL REFERENCES public.love_notes (id) ON DELETE CASCADE,
  user_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  created_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  PRIMARY KEY (note_id, user_id)
);
CREATE INDEX love_note_favorites_user_idx ON public.love_note_favorites (user_id, created_at DESC);

CREATE OR REPLACE FUNCTION private.assert_love_note_favorite_access()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_note_couple uuid;
  v_note_status text;
BEGIN
  SELECT note.couple_id, note.status INTO v_note_couple, v_note_status
  FROM public.love_notes AS note WHERE note.id = NEW.note_id;
  IF v_note_couple IS NULL
     OR (auth.uid() IS NOT NULL AND NEW.user_id IS DISTINCT FROM auth.uid())
     OR NOT private.is_current_user_active_couple_member(v_note_couple)
     OR v_note_status NOT IN ('delivered', 'opened') THEN
    RAISE EXCEPTION 'You can only favorite a delivered love note available to you' USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END;
$function$;
CREATE TRIGGER love_note_favorites_assert_access
BEFORE INSERT ON public.love_note_favorites
FOR EACH ROW EXECUTE FUNCTION private.assert_love_note_favorite_access();

-- Extend shared private-media reads to include Love Note attachments.
CREATE OR REPLACE FUNCTION private.can_access_priki_media_object(p_name text)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
  SELECT private.is_current_user_active_couple_member(private.priki_media_path_couple_id(p_name))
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
        AND (note.sender_id = auth.uid() OR note.status IN ('delivered', 'opened'))
    )
  );
$function$;

ALTER TABLE public.love_notes ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.love_note_media ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.love_note_reactions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.love_note_favorites ENABLE ROW LEVEL SECURITY;

CREATE POLICY love_notes_select_sender_or_delivered_recipient
ON public.love_notes FOR SELECT TO authenticated
USING (
  private.is_current_user_active_couple_member(couple_id)
  AND (sender_id = (SELECT auth.uid())
    OR (recipient_id = (SELECT auth.uid()) AND status IN ('delivered', 'opened')))
);
CREATE POLICY love_notes_insert_sender
ON public.love_notes FOR INSERT TO authenticated
WITH CHECK (sender_id = (SELECT auth.uid())
  AND private.is_current_user_active_couple_member(couple_id));
CREATE POLICY love_notes_update_sender_or_open_recipient
ON public.love_notes FOR UPDATE TO authenticated
USING (
  private.is_current_user_active_couple_member(couple_id)
  AND ((sender_id = (SELECT auth.uid()) AND status IN ('draft', 'scheduled'))
    OR (recipient_id = (SELECT auth.uid()) AND status = 'delivered'))
)
WITH CHECK (
  private.is_current_user_active_couple_member(couple_id)
  AND ((sender_id = (SELECT auth.uid()) AND status IN ('draft', 'scheduled', 'sent'))
    OR (recipient_id = (SELECT auth.uid()) AND status = 'opened'))
);

CREATE POLICY love_note_media_select_available_note
ON public.love_note_media FOR SELECT TO authenticated
USING (
  private.is_current_user_active_couple_member(couple_id)
  AND EXISTS (
    SELECT 1 FROM public.love_notes AS note
    WHERE note.id = love_note_media.note_id
      AND (note.sender_id = (SELECT auth.uid()) OR note.status IN ('delivered', 'opened'))
  )
);
CREATE POLICY love_note_media_insert_sender
ON public.love_note_media FOR INSERT TO authenticated
WITH CHECK (
  created_by = (SELECT auth.uid())
  AND private.is_current_user_active_couple_member(couple_id)
  AND EXISTS (
    SELECT 1 FROM public.love_notes AS note
    WHERE note.id = love_note_media.note_id AND note.couple_id = love_note_media.couple_id
      AND note.sender_id = (SELECT auth.uid()) AND note.status IN ('draft', 'scheduled')
  )
);
CREATE POLICY love_note_media_delete_sender
ON public.love_note_media FOR DELETE TO authenticated
USING (
  created_by = (SELECT auth.uid())
  AND private.is_current_user_active_couple_member(couple_id)
  AND EXISTS (
    SELECT 1 FROM public.love_notes AS note
    WHERE note.id = love_note_media.note_id AND note.status IN ('draft', 'scheduled')
  )
);

CREATE POLICY love_note_reactions_select_couple
ON public.love_note_reactions FOR SELECT TO authenticated
USING (
  EXISTS (
    SELECT 1 FROM public.love_notes AS note
    WHERE note.id = love_note_reactions.note_id
      AND private.is_current_user_active_couple_member(note.couple_id)
  )
);
CREATE POLICY love_note_reactions_insert_recipient
ON public.love_note_reactions FOR INSERT TO authenticated
WITH CHECK (
  user_id = (SELECT auth.uid())
  AND EXISTS (
    SELECT 1 FROM public.love_notes AS note
    WHERE note.id = love_note_reactions.note_id AND note.recipient_id = (SELECT auth.uid())
      AND note.status IN ('delivered', 'opened')
      AND private.is_current_user_active_couple_member(note.couple_id)
  )
);
CREATE POLICY love_note_reactions_delete_recipient
ON public.love_note_reactions FOR DELETE TO authenticated
USING (user_id = (SELECT auth.uid()));

CREATE POLICY love_note_favorites_select_owner
ON public.love_note_favorites FOR SELECT TO authenticated
USING (user_id = (SELECT auth.uid()));
CREATE POLICY love_note_favorites_insert_owner
ON public.love_note_favorites FOR INSERT TO authenticated
WITH CHECK (
  user_id = (SELECT auth.uid())
  AND EXISTS (
    SELECT 1 FROM public.love_notes AS note
    WHERE note.id = love_note_favorites.note_id AND note.status IN ('delivered', 'opened')
      AND private.is_current_user_active_couple_member(note.couple_id)
  )
);
CREATE POLICY love_note_favorites_delete_owner
ON public.love_note_favorites FOR DELETE TO authenticated
USING (user_id = (SELECT auth.uid()));

REVOKE ALL ON TABLE public.love_notes, public.love_note_media, public.love_note_reactions, public.love_note_favorites
FROM anon, authenticated;
GRANT SELECT, INSERT, UPDATE ON TABLE public.love_notes TO authenticated;
GRANT SELECT, INSERT, DELETE ON TABLE public.love_note_media TO authenticated;
GRANT SELECT, INSERT, DELETE ON TABLE public.love_note_reactions TO authenticated;
GRANT SELECT, INSERT, DELETE ON TABLE public.love_note_favorites TO authenticated;
GRANT ALL ON TABLE public.love_notes, public.love_note_media, public.love_note_reactions, public.love_note_favorites
TO service_role;

REVOKE ALL ON FUNCTION private.assert_love_note_state() FROM PUBLIC;
REVOKE ALL ON FUNCTION private.assert_love_note_media_owner() FROM PUBLIC;
REVOKE ALL ON FUNCTION private.assert_love_note_reaction_recipient() FROM PUBLIC;
REVOKE ALL ON FUNCTION private.assert_love_note_favorite_access() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION private.assert_love_note_state() TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION private.assert_love_note_media_owner() TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION private.assert_love_note_reaction_recipient() TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION private.assert_love_note_favorite_access() TO authenticated, service_role;
