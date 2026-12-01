-- Priki Storage hardening: tie object writes to live, editable metadata.
-- Metadata is inserted before Storage upload. This migration prevents clients
-- from uploading orphan objects or overwriting attachments after their parent
-- record becomes immutable.

CREATE OR REPLACE FUNCTION private.can_upload_priki_media_object(p_name text)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
  SELECT private.is_current_user_active_couple_member(
    private.priki_media_path_couple_id(p_name)
  )
  AND (
    EXISTS (
      SELECT 1
      FROM public.memory_media AS media
      JOIN public.memories AS memory
        ON memory.id = media.memory_id
      WHERE media.object_path = p_name
        AND media.created_by = auth.uid()
        AND memory.created_by = auth.uid()
        AND memory.deleted_at IS NULL
    )
    OR EXISTS (
      SELECT 1
      FROM public.love_note_media AS media
      JOIN public.love_notes AS note
        ON note.id = media.note_id
      WHERE media.object_path = p_name
        AND media.created_by = auth.uid()
        AND note.sender_id = auth.uid()
        AND note.status IN ('draft', 'scheduled')
    )
  );
$function$;

CREATE OR REPLACE FUNCTION private.can_delete_priki_media_object(p_name text)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
  SELECT private.is_current_user_active_couple_member(
    private.priki_media_path_couple_id(p_name)
  )
  AND (
    EXISTS (
      SELECT 1
      FROM public.memory_media AS media
      WHERE media.object_path = p_name
        AND media.created_by = auth.uid()
    )
    OR EXISTS (
      SELECT 1
      FROM public.love_note_media AS media
      JOIN public.love_notes AS note
        ON note.id = media.note_id
      WHERE media.object_path = p_name
        AND media.created_by = auth.uid()
        AND note.sender_id = auth.uid()
        AND note.status IN ('draft', 'scheduled')
    )
  );
$function$;

-- Preserve the existing helper's name, but give it the stricter upload meaning.
CREATE OR REPLACE FUNCTION private.can_write_priki_media_object(p_name text)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
  SELECT private.can_upload_priki_media_object(p_name);
$function$;

DROP POLICY IF EXISTS priki_private_media_insert ON storage.objects;
DROP POLICY IF EXISTS priki_private_media_update ON storage.objects;
DROP POLICY IF EXISTS priki_private_media_delete ON storage.objects;

CREATE POLICY priki_private_media_insert
ON storage.objects FOR INSERT TO authenticated
WITH CHECK (
  bucket_id = 'priki-private-media'
  AND private.can_upload_priki_media_object(name)
);

CREATE POLICY priki_private_media_update
ON storage.objects FOR UPDATE TO authenticated
USING (
  bucket_id = 'priki-private-media'
  AND private.can_upload_priki_media_object(name)
)
WITH CHECK (
  bucket_id = 'priki-private-media'
  AND private.can_upload_priki_media_object(name)
);

CREATE POLICY priki_private_media_delete
ON storage.objects FOR DELETE TO authenticated
USING (
  bucket_id = 'priki-private-media'
  AND private.can_delete_priki_media_object(name)
);

REVOKE ALL ON FUNCTION private.can_upload_priki_media_object(text) FROM PUBLIC;
REVOKE ALL ON FUNCTION private.can_delete_priki_media_object(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION private.can_upload_priki_media_object(text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION private.can_delete_priki_media_object(text) TO authenticated, service_role;
