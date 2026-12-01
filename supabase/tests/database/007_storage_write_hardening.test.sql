BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT extensions.plan(12);

SELECT extensions.has_function('private', 'can_upload_priki_media_object', ARRAY['text'],
  'metadata-aware media upload helper exists');
SELECT extensions.has_function('private', 'can_delete_priki_media_object', ARRAY['text'],
  'metadata-aware media delete helper exists');

INSERT INTO auth.users (id, email, raw_user_meta_data)
VALUES
  ('70000000-0000-4000-8000-000000000001', 'storage-hardening-owner@example.test', '{"display_name":"Storage Owner"}'::jsonb),
  ('70000000-0000-4000-8000-000000000002', 'storage-hardening-partner@example.test', '{"display_name":"Storage Partner"}'::jsonb);

SELECT pg_catalog.set_config('request.jwt.claim.sub', '70000000-0000-4000-8000-000000000001', true);
SELECT pg_catalog.set_config('test.hardening_couple', public.create_couple()::text, true);
SELECT pg_catalog.set_config('test.hardening_invite',
  (SELECT token FROM public.create_pairing_invitation()), true);
SELECT pg_catalog.set_config('request.jwt.claim.sub', '70000000-0000-4000-8000-000000000002', true);
SELECT public.accept_pairing_invitation(current_setting('test.hardening_invite'));

-- The partner accepted the invitation; switch the simulated JWT back to the
-- memory creator before exercising creator-only Memory policies.
SELECT pg_catalog.set_config('request.jwt.claim.sub', '70000000-0000-4000-8000-000000000001', true);

-- Create the Memory fixture before switching to the authenticated role.
-- The dedicated Memories test already exercises the creator INSERT policy;
-- this test focuses on Storage object authorization and metadata coupling.
WITH inserted_memory AS (
  INSERT INTO public.memories (couple_id, title, memory_date)
  VALUES (current_setting('test.hardening_couple')::uuid, 'Storage guard test', DATE '2026-12-01')
  RETURNING id
)
SELECT pg_catalog.set_config('test.hardening_memory', id::text, true) FROM inserted_memory;

SET LOCAL ROLE authenticated;
SELECT pg_catalog.set_config('request.jwt.claim.sub', '70000000-0000-4000-8000-000000000001', true);

SELECT pg_catalog.set_config('test.hardening_memory_path',
  current_setting('test.hardening_couple') ||
  '/70000000-0000-4000-8000-000000000001/70000000-0000-4000-8000-000000000099.jpg', true);

INSERT INTO public.memory_media (couple_id, memory_id, object_path, mime_type, byte_size)
VALUES (current_setting('test.hardening_couple')::uuid,
  current_setting('test.hardening_memory')::uuid,
  current_setting('test.hardening_memory_path'), 'image/jpeg', 1024);

SELECT extensions.ok(
  private.can_upload_priki_media_object(current_setting('test.hardening_memory_path')),
  'creator can upload media with live memory metadata'
);
SELECT extensions.ok(
  NOT private.can_upload_priki_media_object(
    current_setting('test.hardening_couple') ||
    '/70000000-0000-4000-8000-000000000001/70000000-0000-4000-8000-000000000098.jpg'
  ),
  'unreferenced storage object cannot be uploaded'
);
SELECT extensions.ok(
  private.can_delete_priki_media_object(current_setting('test.hardening_memory_path')),
  'creator can delete their referenced memory media'
);

-- This test checks Storage authorization after soft deletion, not the
-- client-side Memory UPDATE policy. Perform the fixture state change as the
-- database owner, then restore the authenticated role for the remaining checks.
RESET ROLE;
UPDATE public.memories
SET deleted_at = pg_catalog.clock_timestamp()
WHERE id = current_setting('test.hardening_memory')::uuid;
SET LOCAL ROLE authenticated;
SELECT pg_catalog.set_config('request.jwt.claim.sub', '70000000-0000-4000-8000-000000000001', true);

SELECT extensions.ok(
  NOT private.can_upload_priki_media_object(current_setting('test.hardening_memory_path')),
  'soft-deleted memory media cannot be overwritten'
);
SELECT extensions.ok(
  private.can_delete_priki_media_object(current_setting('test.hardening_memory_path')),
  'creator can clean up media for a soft-deleted memory'
);

WITH inserted_note AS (
  INSERT INTO public.love_notes (couple_id, recipient_id, body)
  VALUES (current_setting('test.hardening_couple')::uuid,
    '70000000-0000-4000-8000-000000000002', 'A storage guard test note')
  RETURNING id
)
SELECT pg_catalog.set_config('test.hardening_note', id::text, true) FROM inserted_note;

SELECT pg_catalog.set_config('test.hardening_note_path',
  current_setting('test.hardening_couple') ||
  '/70000000-0000-4000-8000-000000000001/70000000-0000-4000-8000-000000000097.jpg', true);

INSERT INTO public.love_note_media (couple_id, note_id, object_path, mime_type, byte_size)
VALUES (current_setting('test.hardening_couple')::uuid,
  current_setting('test.hardening_note')::uuid,
  current_setting('test.hardening_note_path'), 'image/jpeg', 1024);

SELECT extensions.ok(
  private.can_upload_priki_media_object(current_setting('test.hardening_note_path')),
  'sender can upload an editable Love Note attachment'
);
SELECT extensions.ok(
  private.can_delete_priki_media_object(current_setting('test.hardening_note_path')),
  'sender can delete an editable Love Note attachment'
);

UPDATE public.love_notes SET status = 'sent'
WHERE id = current_setting('test.hardening_note')::uuid;

SELECT extensions.ok(
  NOT private.can_upload_priki_media_object(current_setting('test.hardening_note_path')),
  'sent Love Note attachment cannot be overwritten'
);
SELECT extensions.ok(
  NOT private.can_delete_priki_media_object(current_setting('test.hardening_note_path')),
  'sent Love Note attachment cannot be deleted by its sender'
);

SELECT extensions.ok(
  NOT pg_catalog.has_function_privilege('anon',
    'private.can_upload_priki_media_object(text)', 'EXECUTE'),
  'anonymous users cannot execute the upload authorization helper'
);

RESET ROLE;
SELECT * FROM extensions.finish();
ROLLBACK;
