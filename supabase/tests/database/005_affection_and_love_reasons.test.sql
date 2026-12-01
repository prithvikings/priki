BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT extensions.plan(22);

SELECT extensions.has_table('public', 'affection_events', 'affection_events exists');
SELECT extensions.has_table('public', 'affection_event_reads', 'affection_event_reads exists');
SELECT extensions.has_table('public', 'love_reasons', 'love_reasons exists');
SELECT extensions.has_table('public', 'love_reason_favorites', 'love_reason_favorites exists');

SELECT extensions.ok(
  (SELECT pg_catalog.bool_and(relrowsecurity)
   FROM pg_catalog.pg_class
   WHERE oid IN (
     'public.affection_events'::regclass,
     'public.affection_event_reads'::regclass,
     'public.love_reasons'::regclass,
     'public.love_reason_favorites'::regclass
   )),
  'RLS is enabled on all affection tables'
);

SELECT extensions.is(
  (SELECT pg_catalog.count(*)::integer FROM public.love_reasons WHERE is_curated),
  8,
  'curated starter reasons are seeded'
);

INSERT INTO auth.users (id, email, raw_user_meta_data)
VALUES
  ('40000000-0000-4000-8000-000000000001', 'affection-sender@example.test', '{"display_name":"Sender"}'::jsonb),
  ('40000000-0000-4000-8000-000000000002', 'affection-recipient@example.test', '{"display_name":"Recipient"}'::jsonb),
  ('40000000-0000-4000-8000-000000000003', 'affection-outsider@example.test', '{"display_name":"Outsider"}'::jsonb);

SELECT pg_catalog.set_config('request.jwt.claim.sub', '40000000-0000-4000-8000-000000000001', true);
SELECT pg_catalog.set_config('test.affection_couple', public.create_couple()::text, true);
SELECT pg_catalog.set_config('test.affection_invite',
  (SELECT token FROM public.create_pairing_invitation()), true);

SELECT pg_catalog.set_config('request.jwt.claim.sub', '40000000-0000-4000-8000-000000000002', true);
SELECT public.accept_pairing_invitation(current_setting('test.affection_invite'));

SELECT pg_catalog.set_config('request.jwt.claim.sub', '40000000-0000-4000-8000-000000000001', true);
WITH inserted_event AS (
  INSERT INTO public.affection_events (couple_id, sender_id, recipient_id, event_type)
  VALUES (
    current_setting('test.affection_couple')::uuid,
    '40000000-0000-4000-8000-000000000001',
    '40000000-0000-4000-8000-000000000002',
    'hug'
  )
  RETURNING id
)
SELECT pg_catalog.set_config('test.affection_event', id::text, true)
FROM inserted_event;

SELECT extensions.is(
  (SELECT pg_catalog.count(*)::integer FROM public.affection_events
   WHERE id = current_setting('test.affection_event')::uuid),
  1,
  'sender can create an affection event'
);

SET LOCAL ROLE authenticated;
SELECT pg_catalog.set_config('request.jwt.claim.sub', '40000000-0000-4000-8000-000000000001', true);
SELECT extensions.throws_ok(
  $q$INSERT INTO public.affection_event_reads (event_id, couple_id, recipient_id)
    VALUES (current_setting('test.affection_event')::uuid,
      current_setting('test.affection_couple')::uuid,
      '40000000-0000-4000-8000-000000000002')$q$,
  '42501',
  'Only the affection recipient can mark the event as read',
  'sender cannot mark the recipient read'
);
RESET ROLE;

SELECT extensions.throws_ok(
  $$q$INSERT INTO public.affection_events (couple_id, sender_id, recipient_id, event_type)
    VALUES (current_setting('test.affection_couple')::uuid,
      '40000000-0000-4000-8000-000000000002',
      '40000000-0000-4000-8000-000000000001', 'kiss')$$q$,
  '42501',
  'Affection events can only be sent by the current user',
  'sender cannot impersonate the partner'
);

SET LOCAL ROLE authenticated;
SELECT pg_catalog.set_config('request.jwt.claim.sub', '40000000-0000-4000-8000-000000000001', true);
SELECT pg_catalog.set_config('test.sender_reads',
  (SELECT pg_catalog.count(*)::text FROM public.affection_event_reads), true);
RESET ROLE;
SELECT extensions.is(current_setting('test.sender_reads')::integer, 0,
  'sender sees no read receipt before recipient opens');

SET LOCAL ROLE authenticated;
SELECT pg_catalog.set_config('request.jwt.claim.sub', '40000000-0000-4000-8000-000000000002', true);
INSERT INTO public.affection_event_reads (event_id, couple_id, recipient_id)
VALUES (
  current_setting('test.affection_event')::uuid,
  current_setting('test.affection_couple')::uuid,
  '40000000-0000-4000-8000-000000000002'
);
RESET ROLE;

SELECT extensions.is(
  (SELECT pg_catalog.count(*)::integer FROM public.affection_event_reads
   WHERE event_id = current_setting('test.affection_event')::uuid),
  1,
  'recipient can mark their affection event as read'
);

SET LOCAL ROLE authenticated;
SELECT pg_catalog.set_config('request.jwt.claim.sub', '40000000-0000-4000-8000-000000000001', true);
SELECT pg_catalog.set_config('test.sender_reads_after',
  (SELECT pg_catalog.count(*)::text FROM public.affection_event_reads), true);
RESET ROLE;
SELECT extensions.is(current_setting('test.sender_reads_after')::integer, 1,
  'sender can see recipient read status');

SET LOCAL ROLE authenticated;
SELECT pg_catalog.set_config('request.jwt.claim.sub', '40000000-0000-4000-8000-000000000001', true);
SELECT extensions.throws_ok(
  $q$UPDATE public.affection_events SET event_type = 'kiss'
    WHERE id = current_setting('test.affection_event')::uuid$q$,
  '42501',
  'permission denied for table affection_events',
  'affection event log is append-only'
);
RESET ROLE;

SET LOCAL ROLE authenticated;
SELECT pg_catalog.set_config('request.jwt.claim.sub', '40000000-0000-4000-8000-000000000002', true);
SELECT extensions.throws_ok(
  $q$UPDATE public.affection_event_reads SET read_at = pg_catalog.clock_timestamp()
    WHERE event_id = current_setting('test.affection_event')::uuid$q$,
  '42501',
  'permission denied for table affection_event_reads',
  'read receipts cannot be altered'
);
RESET ROLE;

SELECT pg_catalog.set_config('request.jwt.claim.sub', '40000000-0000-4000-8000-000000000001', true);
WITH inserted_reason AS (
  INSERT INTO public.love_reasons (couple_id, text, created_by)
  VALUES (current_setting('test.affection_couple')::uuid, 'You make me feel at home',
    '40000000-0000-4000-8000-000000000001')
  RETURNING id
)
SELECT pg_catalog.set_config('test.love_reason', id::text, true)
FROM inserted_reason;

SELECT extensions.is(
  (SELECT pg_catalog.count(*)::integer FROM public.love_reasons
   WHERE id = current_setting('test.love_reason')::uuid),
  1,
  'member can create a custom love reason'
);

INSERT INTO public.love_reason_favorites (reason_id, user_id)
VALUES (current_setting('test.love_reason')::uuid, '40000000-0000-4000-8000-000000000001');

SELECT extensions.is(
  (SELECT pg_catalog.count(*)::integer FROM public.love_reason_favorites
   WHERE reason_id = current_setting('test.love_reason')::uuid
     AND user_id = '40000000-0000-4000-8000-000000000001'),
  1,
  'member can favorite a custom love reason'
);

SET LOCAL ROLE authenticated;
SELECT pg_catalog.set_config('request.jwt.claim.sub', '40000000-0000-4000-8000-000000000001', true);
SELECT extensions.throws_ok(
  $q$INSERT INTO public.love_reason_favorites (reason_id, user_id)
    VALUES (current_setting('test.love_reason')::uuid,
      '40000000-0000-4000-8000-000000000002')$q$,
  '42501',
  'new row violates row-level security policy for table "love_reason_favorites"',
  'member cannot create a favorite for the partner'
);
RESET ROLE;

SET LOCAL ROLE authenticated;
SELECT pg_catalog.set_config('request.jwt.claim.sub', '40000000-0000-4000-8000-000000000002', true);
SELECT pg_catalog.set_config('test.partner_reason_count',
  (SELECT pg_catalog.count(*)::text FROM public.love_reasons
   WHERE id = current_setting('test.love_reason')::uuid), true);
SELECT pg_catalog.set_config('test.partner_favorite_count',
  (SELECT pg_catalog.count(*)::text FROM public.love_reason_favorites), true);
RESET ROLE;

SELECT extensions.is(current_setting('test.partner_reason_count')::integer, 1,
  'partner can view a shared custom love reason');
SELECT extensions.is(current_setting('test.partner_favorite_count')::integer, 0,
  'partner cannot see another member personal favorites');

SELECT pg_catalog.set_config('request.jwt.claim.sub', '40000000-0000-4000-8000-000000000003', true);
SET LOCAL ROLE authenticated;
SELECT pg_catalog.set_config('request.jwt.claim.sub', '40000000-0000-4000-8000-000000000003', true);
SELECT pg_catalog.set_config('test.outsider_events',
  (SELECT pg_catalog.count(*)::text FROM public.affection_events), true);
SELECT pg_catalog.set_config('test.outsider_reasons',
  (SELECT pg_catalog.count(*)::text FROM public.love_reasons
   WHERE id = current_setting('test.love_reason')::uuid), true);
RESET ROLE;

SELECT extensions.is(current_setting('test.outsider_events')::integer, 0,
  'outsider cannot view affection events');
SELECT extensions.is(current_setting('test.outsider_reasons')::integer, 0,
  'outsider cannot view couple custom reasons');

SELECT extensions.ok(
  NOT pg_catalog.has_table_privilege('anon', 'public.affection_events', 'SELECT'),
  'anonymous users cannot read affection events'
);

SELECT * FROM extensions.finish();
ROLLBACK;
