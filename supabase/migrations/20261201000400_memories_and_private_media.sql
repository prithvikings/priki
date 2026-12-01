-- Priki Memories and private media foundation.
-- The private bucket is shared by Memories now and Love Notes in a later migration.
-- Object paths are: <couple UUID>/<uploader UUID>/<asset UUID>.<extension>

CREATE TABLE public.memories (
  id uuid PRIMARY KEY DEFAULT extensions.gen_random_uuid(),
  couple_id uuid NOT NULL REFERENCES public.couples (id) ON DELETE CASCADE,
  title text NOT NULL,
  description text NOT NULL DEFAULT '',
  memory_date date NOT NULL,
  created_by uuid NOT NULL DEFAULT auth.uid() REFERENCES auth.users (id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  updated_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  deleted_at timestamptz,
  version integer NOT NULL DEFAULT 1,
  CONSTRAINT memories_title_check
    CHECK (pg_catalog.char_length(pg_catalog.btrim(title)) BETWEEN 1 AND 100),
  CONSTRAINT memories_description_check
    CHECK (pg_catalog.char_length(description) <= 3000),
  CONSTRAINT memories_version_check CHECK (version >= 1)
);

CREATE INDEX memories_couple_date_idx
  ON public.memories (couple_id, memory_date DESC, created_at DESC)
  WHERE deleted_at IS NULL;

CREATE INDEX memories_creator_idx
  ON public.memories (created_by, created_at DESC);

CREATE TABLE public.memory_media (
  id uuid PRIMARY KEY DEFAULT extensions.gen_random_uuid(),
  couple_id uuid NOT NULL REFERENCES public.couples (id) ON DELETE CASCADE,
  memory_id uuid NOT NULL REFERENCES public.memories (id) ON DELETE CASCADE,
  created_by uuid NOT NULL DEFAULT auth.uid() REFERENCES auth.users (id) ON DELETE RESTRICT,
  bucket_id text NOT NULL DEFAULT 'priki-private-media',
  object_path text NOT NULL UNIQUE,
  mime_type text NOT NULL,
  byte_size bigint NOT NULL,
  width integer,
  height integer,
  created_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  CONSTRAINT memory_media_bucket_check CHECK (bucket_id = 'priki-private-media'),
  CONSTRAINT memory_media_mime_check
    CHECK (mime_type IN ('image/jpeg', 'image/png', 'image/webp', 'image/heic')),
  CONSTRAINT memory_media_size_check CHECK (byte_size BETWEEN 1 AND 10485760),
  CONSTRAINT memory_media_width_check CHECK (width IS NULL OR width > 0),
  CONSTRAINT memory_media_height_check CHECK (height IS NULL OR height > 0),
  CONSTRAINT memory_media_object_path_check CHECK (
    object_path ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\.(jpg|jpeg|png|webp|heic)$'
  ),
  CONSTRAINT memory_media_memory_unique UNIQUE (memory_id)
);

CREATE INDEX memory_media_couple_idx
  ON public.memory_media (couple_id, created_at DESC);

CREATE OR REPLACE FUNCTION private.assert_memory_creator_update()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
BEGIN
  IF NEW.id IS DISTINCT FROM OLD.id
     OR NEW.couple_id IS DISTINCT FROM OLD.couple_id
     OR NEW.created_by IS DISTINCT FROM OLD.created_by
     OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
    RAISE EXCEPTION 'Memory identity and creator are immutable'
      USING ERRCODE = '23514';
  END IF;

  IF OLD.deleted_at IS NOT NULL AND NEW.deleted_at IS DISTINCT FROM OLD.deleted_at THEN
    RAISE EXCEPTION 'A deleted memory cannot be restored or changed'
      USING ERRCODE = '23514';
  END IF;

  RETURN NEW;
END;
$function$;

CREATE TRIGGER memories_assert_creator_update
BEFORE UPDATE ON public.memories
FOR EACH ROW EXECUTE FUNCTION private.assert_memory_creator_update();

CREATE TRIGGER memories_set_updated_at_and_version
BEFORE UPDATE ON public.memories
FOR EACH ROW EXECUTE FUNCTION private.set_updated_at_and_version();

-- Metadata can only point at the creator's own upload path and a memory
-- created by that same user in the same couple.
CREATE OR REPLACE FUNCTION private.assert_memory_media_owner()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_memory_creator uuid;
  v_memory_couple uuid;
BEGIN
  SELECT memory.created_by, memory.couple_id
  INTO v_memory_creator, v_memory_couple
  FROM public.memories AS memory
  WHERE memory.id = NEW.memory_id
    AND memory.deleted_at IS NULL;

  IF v_memory_creator IS NULL
     OR v_memory_creator IS DISTINCT FROM NEW.created_by
     OR v_memory_couple IS DISTINCT FROM NEW.couple_id
     OR NEW.created_by IS DISTINCT FROM auth.uid()
     OR NEW.object_path NOT LIKE NEW.couple_id::text || '/' || NEW.created_by::text || '/%' THEN
    RAISE EXCEPTION 'Media must belong to the active memory creator'
      USING ERRCODE = '42501';
  END IF;

  RETURN NEW;
END;
$function$;

CREATE TRIGGER memory_media_assert_owner
BEFORE INSERT ON public.memory_media
FOR EACH ROW EXECUTE FUNCTION private.assert_memory_media_owner();

-- Parse and validate storage object paths in a controlled helper. Invalid
-- paths return NULL instead of raising during Storage RLS evaluation.
CREATE OR REPLACE FUNCTION private.priki_media_path_couple_id(p_name text)
RETURNS uuid
LANGUAGE plpgsql
IMMUTABLE
SET search_path = ''
AS $function$
DECLARE
  v_folders text[];
BEGIN
  v_folders := storage.foldername(p_name);
  IF pg_catalog.coalesce(pg_catalog.array_length(v_folders, 1), 0) <> 2
     OR v_folders[1] !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
     OR v_folders[2] !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
     OR storage.filename(p_name) !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\.(jpg|jpeg|png|webp|heic)$' THEN
    RETURN NULL;
  END IF;

  RETURN v_folders[1]::uuid;
EXCEPTION
  WHEN invalid_text_representation THEN
    RETURN NULL;
END;
$function$;

CREATE OR REPLACE FUNCTION private.priki_media_path_user_id(p_name text)
RETURNS uuid
LANGUAGE plpgsql
IMMUTABLE
SET search_path = ''
AS $function$
DECLARE
  v_folders text[];
BEGIN
  v_folders := storage.foldername(p_name);
  IF pg_catalog.coalesce(pg_catalog.array_length(v_folders, 1), 0) <> 2
     OR v_folders[1] !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
     OR v_folders[2] !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
     OR storage.filename(p_name) !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\.(jpg|jpeg|png|webp|heic)$' THEN
    RETURN NULL;
  END IF;

  RETURN v_folders[2]::uuid;
EXCEPTION
  WHEN invalid_text_representation THEN
    RETURN NULL;
END;
$function$;

CREATE OR REPLACE FUNCTION private.can_access_priki_media_object(p_name text)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
  SELECT private.is_current_user_active_couple_member(
    private.priki_media_path_couple_id(p_name)
  )
  AND EXISTS (
    SELECT 1
    FROM public.memory_media AS media
    JOIN public.memories AS memory
      ON memory.id = media.memory_id
    WHERE media.object_path = p_name
      AND memory.deleted_at IS NULL
  );
$function$;

CREATE OR REPLACE FUNCTION private.can_write_priki_media_object(p_name text)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
  SELECT private.priki_media_path_user_id(p_name) = auth.uid()
    AND private.is_current_user_active_couple_member(
      private.priki_media_path_couple_id(p_name)
    );
$function$;

-- Private bucket: 10 MiB per image, with explicit image MIME allowlist.
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES (
  'priki-private-media',
  'priki-private-media',
  false,
  10485760,
  ARRAY['image/jpeg', 'image/png', 'image/webp', 'image/heic']::text[]
)
ON CONFLICT (id) DO NOTHING;

ALTER TABLE public.memories ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.memory_media ENABLE ROW LEVEL SECURITY;

CREATE POLICY memories_select_active_couple
ON public.memories FOR SELECT TO authenticated
USING (
  deleted_at IS NULL
  AND private.is_current_user_active_couple_member(couple_id)
);

CREATE POLICY memories_insert_creator
ON public.memories FOR INSERT TO authenticated
WITH CHECK (
  created_by = (SELECT auth.uid())
  AND private.is_current_user_active_couple_member(couple_id)
);

CREATE POLICY memories_update_creator
ON public.memories FOR UPDATE TO authenticated
USING (
  created_by = (SELECT auth.uid())
  AND deleted_at IS NULL
  AND private.is_current_user_active_couple_member(couple_id)
)
WITH CHECK (
  created_by = (SELECT auth.uid())
  AND private.is_current_user_active_couple_member(couple_id)
);

CREATE POLICY memories_delete_creator
ON public.memories FOR DELETE TO authenticated
USING (
  created_by = (SELECT auth.uid())
  AND private.is_current_user_active_couple_member(couple_id)
);

CREATE POLICY memory_media_select_active_couple
ON public.memory_media FOR SELECT TO authenticated
USING (
  private.is_current_user_active_couple_member(couple_id)
  AND EXISTS (
    SELECT 1 FROM public.memories AS memory
    WHERE memory.id = memory_media.memory_id
      AND memory.deleted_at IS NULL
  )
);

CREATE POLICY memory_media_insert_creator
ON public.memory_media FOR INSERT TO authenticated
WITH CHECK (
  created_by = (SELECT auth.uid())
  AND private.is_current_user_active_couple_member(couple_id)
  AND EXISTS (
    SELECT 1 FROM public.memories AS memory
    WHERE memory.id = memory_media.memory_id
      AND memory.couple_id = memory_media.couple_id
      AND memory.created_by = (SELECT auth.uid())
      AND memory.deleted_at IS NULL
  )
);

CREATE POLICY memory_media_delete_creator
ON public.memory_media FOR DELETE TO authenticated
USING (
  created_by = (SELECT auth.uid())
  AND private.is_current_user_active_couple_member(couple_id)
);

-- Storage object access is coupled to metadata: uploads are allowed only under
-- the uploader's own couple path; reads require a live memory_media reference.
CREATE POLICY priki_private_media_select
ON storage.objects FOR SELECT TO authenticated
USING (
  bucket_id = 'priki-private-media'
  AND private.can_access_priki_media_object(name)
);

CREATE POLICY priki_private_media_insert
ON storage.objects FOR INSERT TO authenticated
WITH CHECK (
  bucket_id = 'priki-private-media'
  AND private.can_write_priki_media_object(name)
);

CREATE POLICY priki_private_media_update
ON storage.objects FOR UPDATE TO authenticated
USING (
  bucket_id = 'priki-private-media'
  AND private.can_write_priki_media_object(name)
)
WITH CHECK (
  bucket_id = 'priki-private-media'
  AND private.can_write_priki_media_object(name)
);

CREATE POLICY priki_private_media_delete
ON storage.objects FOR DELETE TO authenticated
USING (
  bucket_id = 'priki-private-media'
  AND private.can_write_priki_media_object(name)
);

REVOKE ALL ON TABLE public.memories, public.memory_media FROM anon, authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.memories TO authenticated;
GRANT SELECT, INSERT, DELETE ON TABLE public.memory_media TO authenticated;
GRANT ALL ON TABLE public.memories, public.memory_media TO service_role;

REVOKE ALL ON FUNCTION private.assert_memory_creator_update() FROM PUBLIC;
REVOKE ALL ON FUNCTION private.assert_memory_media_owner() FROM PUBLIC;
REVOKE ALL ON FUNCTION private.priki_media_path_couple_id(text) FROM PUBLIC;
REVOKE ALL ON FUNCTION private.priki_media_path_user_id(text) FROM PUBLIC;
REVOKE ALL ON FUNCTION private.can_access_priki_media_object(text) FROM PUBLIC;
REVOKE ALL ON FUNCTION private.can_write_priki_media_object(text) FROM PUBLIC;

GRANT EXECUTE ON FUNCTION private.priki_media_path_couple_id(text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION private.priki_media_path_user_id(text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION private.can_access_priki_media_object(text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION private.can_write_priki_media_object(text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION private.assert_memory_creator_update() TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION private.assert_memory_media_owner() TO authenticated, service_role;
