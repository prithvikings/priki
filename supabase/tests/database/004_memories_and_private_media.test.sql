BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT extensions.plan(23);

SELECT extensions.has_table('public', 'memories', 'memories table exists');
SELECT extensions.has_table('public', 'memory_media', 'memory_media table exists');
SELECT extensions.ok(
  (SELECT pg_catalog.bool_and(relrowsecurity)
   FROM pg_catalog.pg_class
   WHERE oid IN ('public.memories'::regclass, 'public.memory_media'::regclass)),
  'RLS is enabled on memory tables'
);

SELECT extensions.ok(
  EXISTS (
    SELECT 1 FROM storage.buckets
    WHERE id = 'priki-private-media'
      AND name = 'priki-private-media'
      AND public = false
      AND file_size_limit = 10485760
  ),
  'private media bucket exists with a 10 MiB limit'
);

SELECT extensions.is(
  (SELECT pg_catalog.count(*)::integer FROM pg_catalog.pg_policies
   WHERE schemaname = 'storage' AND tablename = 'objects'
     AND policyname LIKE 'priki_private_media_%'),
  4,
  'all four private media storage policies exist'
);

INSERT INTO auth.users (id, email, raw_user_meta_data)
VALUES
  ('30000000-0000-4000-8000-000000000001', 'memory-owner@example.test', '{"display_name":"Memory Owner"}'::jsonb),
  ('30000000-0000-4000-8000-000000000002', 'memory-partner@example.test', '{"display_name":"Memory Partner"}'::jsonb),
  ('30000000-0000-4000-8000-000000000003', 'memory-outsider@example.test', '{"display_name":"Memory Outsider"}'::jsonb);

SELECT pg_catalog.set_config('request.jwt.claim.sub', '30000000-0000-4000-8000-000000000001', true);
SELECT pg_catalog.set_config('test.memory_couple', public.create_couple()::text, true);
SELECT pg_catalog.set_config('test.memory_invite',
  (SELECT token FROM public.create_pairing_invitation()), true);

SELECT pg_catalog.set_config('request.jwt.claim.sub', '30000000-0000-4000-8000-000000000002', true);
SELECT public.accept_pairing_invitation(current_setting('test.memory_invite'));

SELECT pg_catalog.set_config('request.jwt.claim.sub', '30000000-0000-4000-8000-000000000001', true);
WITH inserted_memory AS (
  INSERT INTO public.memories (couple_id, title, description, memory_date)
  VALUES (current_setting('test.memory_couple')::uuid, 'First trip', 'A lovely weekend', DATE '2026-06-12')
  RETURNING id
)
SELECT pg_catalog.set_config('test.memory_id', id::text, true)
FROM inserted_memory;

INSERT INTO public.memory_media (
  couple_id, memory_id, object_path, mime_type, byte_size, width, height
)
VALUES (
  current_setting('test.memory_couple')::uuid,
  current_setting('test.memory_id')::uuid,
  current_setting('test.memory_couple') || '/30000000-0000-4000-8000-000000000001/30000000-0000-4000-8000-000000000099.jpg',
  'image/jpeg', 204800, 1200, 800
);

SELECT extensions.is(
  (SELECT pg_catalog.count(*)::integer FROM public.memory_media
   WHERE memory_id = current_setting('test.memory_id')::uuid),
  1,
  'memory creator can attach an image'
);

SELECT extensions.ok(
  private.can_write_priki_media_object(
    current_setting('test.memory_couple') || '/30000000-0000-4000-8000-000000000001/30000000-0000-4000-8000-000000000099.jpg'
  ),
  'uploader can write within their own active couple path'
);
SELECT extensions.ok(
  private.can_access_priki_media_object(
    current_setting('test.memory_couple') || '/30000000-0000-4000-8000-000000000001/30000000-0000-4000-8000-000000000099.jpg'
  ),
  'active couple media reference is readable'
);

SELECT pg_catalog.set_config('request.jwt.claim.sub', '30000000-0000-4000-8000-000000000002', true);
SELECT extensions.ok(
  private.can_access_priki_media_object(
    current_setting('test.memory_couple') || '/30000000-0000-4000-8000-000000000002/30000000-0000-4000-8000-000000000099.jpg'
  ) IS FALSE,
  'partner cannot read an unlinked storage object'
);
SELECT extensions.ok(
  private.can_write_priki_media_object(
    current_setting('test.memory_couple') || '/30000000-0000-4000-8000-000000000001/30000000-0000-4000-8000-000000000099.jpg'
  ) IS FALSE,
  'partner cannot write into the other member upload path'
);

SET LOCAL ROLE authenticated;
SELECT pg_catalog.set_config('request.jwt.claim.sub', '30000000-0000-4000-8000-000000000002', true);
SELECT pg_catalog.set_config('test.partner_memory_count',
  (SELECT pg_catalog.count(*)::text FROM public.memories), true);
SELECT pg_catalog.set_config('test.partner_media_count',
  (SELECT pg_catalog.count(*)::text FROM public.memory_media), true);
UPDATE public.memories SET title = 'Partner changed title'
WHERE id = current_setting('test.memory_id')::uuid;
RESET ROLE;

SELECT extensions.is(current_setting('test.partner_memory_count')::integer, 1,
  'active partner can view shared memory');
SELECT extensions.is(current_setting('test.partner_media_count')::integer, 1,
  'active partner can view shared memory media');
SELECT extensions.is(
  (SELECT title FROM public.memories WHERE id = current_setting('test.memory_id')::uuid),
  'First trip',
  'partner cannot edit another member memory'
);

SELECT pg_catalog.set_config('request.jwt.claim.sub', '30000000-0000-4000-8000-000000000003', true);
SELECT extensions.ok(
  private.can_access_priki_media_object(
    current_setting('test.memory_couple') || '/30000000-0000-4000-8000-000000000001/30000000-0000-4000-8000-000000000099.jpg'
  ) IS FALSE,
  'unrelated user cannot access private media'
);
SET LOCAL ROLE authenticated;
SELECT pg_catalog.set_config('request.jwt.claim.sub', '30000000-0000-4000-8000-000000000003', true);
SELECT pg_catalog.set_config('test.outsider_memories',
  (SELECT pg_catalog.count(*)::text FROM public.memories), true);
SELECT pg_catalog.set_config('test.outsider_media',
  (SELECT pg_catalog.count(*)::text FROM public.memory_media), true);
RESET ROLE;

SELECT extensions.is(current_setting('test.outsider_memories')::integer, 0,
  'unrelated user cannot view memories');
SELECT extensions.is(current_setting('test.outsider_media')::integer, 0,
  'unrelated user cannot view memory media');

SELECT pg_catalog.set_config('request.jwt.claim.sub', '30000000-0000-4000-8000-000000000001', true);
UPDATE public.memories SET title = 'Updated trip'
WHERE id = current_setting('test.memory_id')::uuid;
SELECT extensions.is(
  (SELECT title FROM public.memories WHERE id = current_setting('test.memory_id')::uuid),
  'Updated trip',
  'memory creator can edit their memory'
);

UPDATE public.memories SET deleted_at = pg_catalog.clock_timestamp()
WHERE id = current_setting('test.memory_id')::uuid;

SET LOCAL ROLE authenticated;
SELECT pg_catalog.set_config('request.jwt.claim.sub', '30000000-0000-4000-8000-000000000002', true);
SELECT pg_catalog.set_config('test.deleted_memory_visible',
  (SELECT pg_catalog.count(*)::text FROM public.memories), true);
SELECT pg_catalog.set_config('test.deleted_media_visible',
  (SELECT pg_catalog.count(*)::text FROM public.memory_media), true);
RESET ROLE;

SELECT extensions.is(current_setting('test.deleted_memory_visible')::integer, 0,
  'soft-deleted memory is hidden from partner');
SELECT extensions.is(current_setting('test.deleted_media_visible')::integer, 0,
  'media for soft-deleted memory is hidden from partner');

SELECT extensions.is(
  private.priki_media_path_couple_id(
    current_setting('test.memory_couple') || '/30000000-0000-4000-8000-000000000001/30000000-0000-4000-8000-000000000099.jpg'
  ),
  current_setting('test.memory_couple')::uuid,
  'valid media object path resolves its couple id'
);
SELECT extensions.is(
  private.priki_media_path_couple_id('not-a-couple/user/file.jpg'),
  NULL::uuid,
  'invalid media object path is rejected safely'
);

SELECT extensions.ok(
  NOT pg_catalog.has_table_privilege('anon', 'public.memories', 'SELECT'),
  'anonymous users cannot read memories'
);
SELECT extensions.ok(
  pg_catalog.has_table_privilege('authenticated', 'public.memories', 'SELECT'),
  'authenticated users can query memories subject to RLS'
);

SELECT * FROM extensions.finish();
ROLLBACK;
