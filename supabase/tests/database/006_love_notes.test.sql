BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT extensions.plan(26);

SELECT extensions.has_table('public', 'love_notes', 'love_notes table exists');
SELECT extensions.has_table('public', 'love_note_media', 'love_note_media table exists');
SELECT extensions.has_table('public', 'love_note_reactions', 'love_note_reactions table exists');
SELECT extensions.has_table('public', 'love_note_favorites', 'love_note_favorites table exists');
SELECT extensions.ok(
  (SELECT pg_catalog.bool_and(relrowsecurity) FROM pg_catalog.pg_class
   WHERE oid IN ('public.love_notes'::regclass, 'public.love_note_media'::regclass,
     'public.love_note_reactions'::regclass, 'public.love_note_favorites'::regclass)),
  'RLS is enabled on all Love Notes tables'
);

INSERT INTO auth.users (id, email, raw_user_meta_data)
VALUES
  ('50000000-0000-4000-8000-000000000001', 'note-sender@example.test', '{"display_name":"Note Sender"}'::jsonb),
  ('50000000-0000-4000-8000-000000000002', 'note-recipient@example.test', '{"display_name":"Note Recipient"}'::jsonb),
  ('50000000-0000-4000-8000-000000000003', 'note-outsider@example.test', '{"display_name":"Note Outsider"}'::jsonb);

SELECT pg_catalog.set_config('request.jwt.claim.sub', '50000000-0000-4000-8000-000000000001', true);
SELECT pg_catalog.set_config('test.note_couple', public.create_couple()::text, true);
SELECT pg_catalog.set_config('test.note_invite', (SELECT token FROM public.create_pairing_invitation()), true);
SELECT pg_catalog.set_config('request.jwt.claim.sub', '50000000-0000-4000-8000-000000000002', true);
SELECT public.accept_pairing_invitation(current_setting('test.note_invite'));

SET LOCAL ROLE authenticated;
SELECT pg_catalog.set_config('request.jwt.claim.sub', '50000000-0000-4000-8000-000000000001', true);
WITH inserted_note AS (
  INSERT INTO public.love_notes (couple_id, recipient_id, title, body)
  VALUES (current_setting('test.note_couple')::uuid,
    '50000000-0000-4000-8000-000000000002', 'A little reminder', 'I am thinking of you today.')
  RETURNING id
)
SELECT pg_catalog.set_config('test.note_id', id::text, true) FROM inserted_note;

INSERT INTO public.love_note_media (couple_id, note_id, object_path, mime_type, byte_size, width, height)
VALUES (
  current_setting('test.note_couple')::uuid,
  current_setting('test.note_id')::uuid,
  current_setting('test.note_couple') || '/50000000-0000-4000-8000-000000000001/50000000-0000-4000-8000-000000000099.jpg',
  'image/jpeg', 204800, 1200, 800
);
RESET ROLE;

SELECT extensions.is((SELECT pg_catalog.count(*)::integer FROM public.love_notes
  WHERE id = current_setting('test.note_id')::uuid), 1, 'sender can create a draft love note');
SELECT extensions.ok(private.can_write_priki_media_object(
  current_setting('test.note_couple') || '/50000000-0000-4000-8000-000000000001/50000000-0000-4000-8000-000000000099.jpg'),
  'sender can upload into their private couple media path');
SELECT extensions.ok(private.can_access_priki_media_object(
  current_setting('test.note_couple') || '/50000000-0000-4000-8000-000000000001/50000000-0000-4000-8000-000000000099.jpg'),
  'sender can preview their draft attachment');

SET LOCAL ROLE authenticated;
SELECT pg_catalog.set_config('request.jwt.claim.sub', '50000000-0000-4000-8000-000000000002', true);
SELECT pg_catalog.set_config('test.recipient_draft_count',
  (SELECT pg_catalog.count(*)::text FROM public.love_notes), true);
SELECT pg_catalog.set_config('test.recipient_draft_media_count',
  (SELECT pg_catalog.count(*)::text FROM public.love_note_media), true);
UPDATE public.love_notes SET title = 'Partner edit attempt'
WHERE id = current_setting('test.note_id')::uuid;
RESET ROLE;

SELECT extensions.is(current_setting('test.recipient_draft_count')::integer, 0,
  'recipient cannot see a draft before delivery');
SELECT extensions.is(current_setting('test.recipient_draft_media_count')::integer, 0,
  'recipient cannot see a draft attachment before delivery');
SELECT extensions.is((SELECT title FROM public.love_notes
  WHERE id = current_setting('test.note_id')::uuid), 'A little reminder',
  'recipient cannot edit the sender draft');

SET LOCAL ROLE authenticated;
SELECT pg_catalog.set_config('request.jwt.claim.sub', '50000000-0000-4000-8000-000000000001', true);
UPDATE public.love_notes SET title = 'A small reminder'
WHERE id = current_setting('test.note_id')::uuid;
UPDATE public.love_notes SET status = 'scheduled',
  scheduled_for = pg_catalog.clock_timestamp() + interval '1 day'
WHERE id = current_setting('test.note_id')::uuid;
SELECT pg_catalog.set_config('test.scheduled_status',
  (SELECT status FROM public.love_notes WHERE id = current_setting('test.note_id')::uuid), true);
UPDATE public.love_notes SET status = 'draft', scheduled_for = NULL
WHERE id = current_setting('test.note_id')::uuid;
UPDATE public.love_notes SET status = 'sent'
WHERE id = current_setting('test.note_id')::uuid;
SELECT pg_catalog.set_config('test.sent_at_present',
  ((SELECT sent_at IS NOT NULL FROM public.love_notes WHERE id = current_setting('test.note_id')::uuid))::text, true);
RESET ROLE;

SELECT extensions.is(current_setting('test.scheduled_status'), 'scheduled', 'sender can schedule a draft note');
SELECT extensions.is(current_setting('test.sent_at_present'), 'true', 'sending a note records sent_at');

SET LOCAL ROLE authenticated;
SELECT pg_catalog.set_config('request.jwt.claim.sub', '50000000-0000-4000-8000-000000000002', true);
SELECT pg_catalog.set_config('test.recipient_sent_count',
  (SELECT pg_catalog.count(*)::text FROM public.love_notes), true);
RESET ROLE;
SELECT extensions.is(current_setting('test.recipient_sent_count')::integer, 0,
  'recipient cannot see a note while delivery is pending');

-- Simulate the trusted delivery worker (service-role context).
SELECT pg_catalog.set_config('request.jwt.claim.sub', '', true);
UPDATE public.love_notes SET status = 'delivered'
WHERE id = current_setting('test.note_id')::uuid;
SELECT pg_catalog.set_config('test.delivered_at_present',
  ((SELECT delivered_at IS NOT NULL FROM public.love_notes WHERE id = current_setting('test.note_id')::uuid))::text, true);

SET LOCAL ROLE authenticated;
SELECT pg_catalog.set_config('request.jwt.claim.sub', '50000000-0000-4000-8000-000000000002', true);
SELECT pg_catalog.set_config('test.recipient_delivered_count',
  (SELECT pg_catalog.count(*)::text FROM public.love_notes), true);
SELECT pg_catalog.set_config('test.recipient_delivered_media_count',
  (SELECT pg_catalog.count(*)::text FROM public.love_note_media), true);
SELECT pg_catalog.set_config('test.recipient_can_read_media', private.can_access_priki_media_object(
  current_setting('test.note_couple') || '/50000000-0000-4000-8000-000000000001/50000000-0000-4000-8000-000000000099.jpg')::text, true);
UPDATE public.love_notes SET status = 'opened'
WHERE id = current_setting('test.note_id')::uuid;
SELECT pg_catalog.set_config('test.opened_at_present',
  ((SELECT opened_at IS NOT NULL FROM public.love_notes WHERE id = current_setting('test.note_id')::uuid))::text, true);
INSERT INTO public.love_note_reactions (note_id, user_id)
VALUES (current_setting('test.note_id')::uuid, '50000000-0000-4000-8000-000000000002');
INSERT INTO public.love_note_favorites (note_id, user_id)
VALUES (current_setting('test.note_id')::uuid, '50000000-0000-4000-8000-000000000002');
RESET ROLE;

SELECT extensions.is(current_setting('test.delivered_at_present'), 'true', 'trusted delivery records delivered_at');
SELECT extensions.is(current_setting('test.recipient_delivered_count')::integer, 1, 'recipient can view a delivered note');
SELECT extensions.is(current_setting('test.recipient_delivered_media_count')::integer, 1, 'recipient can view delivered note media');
SELECT extensions.is(current_setting('test.recipient_can_read_media'), 'true', 'recipient can read a delivered note attachment');
SELECT extensions.is(current_setting('test.opened_at_present'), 'true', 'recipient opening a note records opened_at');

SET LOCAL ROLE authenticated;
SELECT pg_catalog.set_config('request.jwt.claim.sub', '50000000-0000-4000-8000-000000000001', true);
SELECT pg_catalog.set_config('test.sender_opened_status',
  (SELECT status FROM public.love_notes WHERE id = current_setting('test.note_id')::uuid), true);
SELECT pg_catalog.set_config('test.sender_reaction_count',
  (SELECT pg_catalog.count(*)::text FROM public.love_note_reactions WHERE note_id = current_setting('test.note_id')::uuid), true);
SELECT pg_catalog.set_config('test.sender_favorite_count',
  (SELECT pg_catalog.count(*)::text FROM public.love_note_favorites), true);
UPDATE public.love_notes SET title = 'Late edit attempt'
WHERE id = current_setting('test.note_id')::uuid;
RESET ROLE;

SELECT extensions.is(current_setting('test.sender_opened_status'), 'opened', 'sender sees the opened state');
SELECT extensions.is(current_setting('test.sender_reaction_count')::integer, 1, 'sender can see the recipient heart reaction');
SELECT extensions.is(current_setting('test.sender_favorite_count')::integer, 0, 'sender cannot see the recipient personal favorite');
SELECT extensions.is((SELECT title FROM public.love_notes
  WHERE id = current_setting('test.note_id')::uuid), 'A small reminder',
  'sender cannot edit a delivered or opened note');

SET LOCAL ROLE authenticated;
SELECT pg_catalog.set_config('request.jwt.claim.sub', '50000000-0000-4000-8000-000000000003', true);
SELECT pg_catalog.set_config('test.outsider_note_count',
  (SELECT pg_catalog.count(*)::text FROM public.love_notes), true);
SELECT pg_catalog.set_config('test.outsider_media_count',
  (SELECT pg_catalog.count(*)::text FROM public.love_note_media), true);
RESET ROLE;

SELECT extensions.is(current_setting('test.outsider_note_count')::integer, 0, 'outsider cannot view couple love notes');
SELECT extensions.is(current_setting('test.outsider_media_count')::integer, 0, 'outsider cannot view note media');
SELECT extensions.ok(NOT pg_catalog.has_table_privilege('anon', 'public.love_notes', 'SELECT'),
  'anonymous users cannot read love notes');

SELECT * FROM extensions.finish();
ROLLBACK;
