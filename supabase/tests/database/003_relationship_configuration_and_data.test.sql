BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT extensions.plan(22);

SELECT extensions.has_table('public', 'couple_settings', 'couple_settings exists');
SELECT extensions.has_table('public', 'member_preferences', 'member_preferences exists');
SELECT extensions.has_table('public', 'important_dates', 'important_dates exists');
SELECT extensions.has_table('public', 'meetings', 'meetings exists');
SELECT extensions.has_table('public', 'member_moods', 'member_moods exists');
SELECT extensions.has_table('public', 'manual_milestones', 'manual_milestones exists');

SELECT extensions.ok(
  (SELECT pg_catalog.bool_and(relrowsecurity)
   FROM pg_catalog.pg_class
   WHERE oid IN (
     'public.couple_settings'::regclass,
     'public.member_preferences'::regclass,
     'public.important_dates'::regclass,
     'public.meetings'::regclass,
     'public.member_moods'::regclass,
     'public.manual_milestones'::regclass
   )),
  'RLS is enabled on every relationship table'
);

INSERT INTO auth.users (id, email, raw_user_meta_data)
VALUES
  ('20000000-0000-4000-8000-000000000001', 'relationship-owner@example.test', '{"display_name":"Owner"}'::jsonb),
  ('20000000-0000-4000-8000-000000000002', 'relationship-partner@example.test', '{"display_name":"Partner"}'::jsonb),
  ('20000000-0000-4000-8000-000000000003', 'relationship-outsider@example.test', '{"display_name":"Outsider"}'::jsonb);

SELECT pg_catalog.set_config('request.jwt.claim.sub', '20000000-0000-4000-8000-000000000001', true);
SELECT pg_catalog.set_config('test.relationship_couple', public.create_couple()::text, true);
SELECT pg_catalog.set_config('test.relationship_invite',
  (SELECT token FROM public.create_pairing_invitation()), true);

SELECT extensions.is(
  (SELECT timezone FROM public.couple_settings WHERE couple_id = current_setting('test.relationship_couple')::uuid),
  'UTC',
  'new couples receive a default shared timezone'
);

SELECT pg_catalog.set_config('request.jwt.claim.sub', '20000000-0000-4000-8000-000000000002', true);
SELECT public.accept_pairing_invitation(current_setting('test.relationship_invite'));

SELECT pg_catalog.set_config('request.jwt.claim.sub', '20000000-0000-4000-8000-000000000001', true);
SELECT pg_catalog.set_config('test.couple_id', current_setting('test.relationship_couple'), true);
INSERT INTO public.member_preferences (couple_id, user_id, date_format, clock_format)
VALUES (current_setting('test.couple_id')::uuid, '20000000-0000-4000-8000-000000000001', 'DD/MM/YYYY', '24h');
INSERT INTO public.member_moods (couple_id, user_id, mood, note)
VALUES (current_setting('test.couple_id')::uuid, '20000000-0000-4000-8000-000000000001', 'happy', 'Good day');

INSERT INTO public.important_dates (couple_id, title, date_value, date_type)
VALUES (current_setting('test.couple_id')::uuid, 'First date', DATE '2025-05-10', 'anniversary');
INSERT INTO public.meetings (couple_id, starts_at, status, title)
VALUES (current_setting('test.couple_id')::uuid, TIMESTAMPTZ '2027-01-10 10:00:00+00', 'upcoming', 'Winter visit');
INSERT INTO public.manual_milestones (couple_id, title, milestone_date)
VALUES (current_setting('test.couple_id')::uuid, 'One year together', DATE '2027-01-10');

SELECT extensions.is(
  (SELECT pg_catalog.count(*)::integer FROM public.important_dates WHERE couple_id = current_setting('test.couple_id')::uuid),
  1,
  'a partner can create a shared important date'
);
SELECT extensions.is(
  (SELECT pg_catalog.count(*)::integer FROM public.meetings WHERE couple_id = current_setting('test.couple_id')::uuid),
  1,
  'a partner can create a planned meeting'
);
SELECT extensions.is(
  (SELECT pg_catalog.count(*)::integer FROM public.manual_milestones WHERE couple_id = current_setting('test.couple_id')::uuid),
  1,
  'a partner can create a manual milestone'
);

SELECT pg_catalog.set_config('request.jwt.claim.sub', '20000000-0000-4000-8000-000000000002', true);
SELECT extensions.is(
  (SELECT pg_catalog.count(*)::integer FROM public.member_moods WHERE couple_id = current_setting('test.couple_id')::uuid),
  1,
  'the partner can view the other member mood'
);
SELECT extensions.is(
  (SELECT pg_catalog.count(*)::integer FROM public.important_dates WHERE couple_id = current_setting('test.couple_id')::uuid),
  1,
  'the partner can view shared important dates'
);

SET LOCAL ROLE authenticated;
SELECT pg_catalog.set_config('request.jwt.claim.sub', '20000000-0000-4000-8000-000000000002', true);
SELECT pg_catalog.set_config('test.partner_preferences', (SELECT pg_catalog.count(*)::text FROM public.member_preferences), true);
SELECT pg_catalog.set_config('test.partner_moods', (SELECT pg_catalog.count(*)::text FROM public.member_moods), true);
RESET ROLE;
SELECT extensions.is(current_setting('test.partner_preferences')::integer, 0, 'member preferences remain private to their owner');
SELECT extensions.is(current_setting('test.partner_moods')::integer, 1, 'partner can read mood while paired');

SELECT pg_catalog.set_config('request.jwt.claim.sub', '20000000-0000-4000-8000-000000000001', true);
SELECT extensions.throws_ok(
  $$INSERT INTO public.couple_settings (couple_id, timezone)
    VALUES (current_setting('test.couple_id')::uuid, 'Not/A_Timezone')$$,
  '23514',
  NULL,
  'invalid IANA timezones are rejected'
);

SET LOCAL ROLE authenticated;
SELECT pg_catalog.set_config('request.jwt.claim.sub', '20000000-0000-4000-8000-000000000003', true);
SELECT extensions.throws_ok(
  pg_catalog.format(
    'INSERT INTO public.important_dates (couple_id, title, date_value) VALUES (%L, %L, %L)',
    current_setting('test.couple_id'), 'Intrusion', '2027-01-01'
  ),
  '42501',
  'An active couple membership is required',
  'an unrelated user cannot add data to another couple'
);

SELECT extensions.throws_ok(
  $$INSERT INTO public.member_moods (couple_id, user_id, mood)
    VALUES (current_setting('test.couple_id')::uuid, '20000000-0000-4000-8000-000000000001', 'sad')$$,
  '42501',
  'You can only update your own data in an active couple',
  'a user cannot write another member mood'
);

RESET ROLE;

SELECT extensions.ok(
  NOT pg_catalog.has_table_privilege('anon', 'public.meetings', 'SELECT'),
  'anonymous clients cannot read relationship records'
);
SELECT extensions.ok(
  pg_catalog.has_table_privilege('authenticated', 'public.meetings', 'SELECT'),
  'authenticated clients can query meetings subject to RLS'
);

-- Archive the couple as the database owner. Memberships end automatically;
-- active-member RLS must stop exposing all relationship data.
RESET ROLE;
UPDATE public.couples
SET status = 'archived', archived_at = pg_catalog.clock_timestamp()
WHERE id = current_setting('test.couple_id')::uuid;

SET LOCAL ROLE authenticated;
SELECT pg_catalog.set_config('request.jwt.claim.sub', '20000000-0000-4000-8000-000000000001', true);
SELECT pg_catalog.set_config('test.archived_meeting_rows', (SELECT pg_catalog.count(*)::text FROM public.meetings), true);
SELECT pg_catalog.set_config('test.archived_settings_rows', (SELECT pg_catalog.count(*)::text FROM public.couple_settings), true);
RESET ROLE;

SELECT extensions.is(current_setting('test.archived_meeting_rows')::integer, 0, 'archived couple members lose normal access to meeting history');
SELECT extensions.is(current_setting('test.archived_settings_rows')::integer, 0, 'archived couple members lose normal access to shared settings');

SELECT * FROM extensions.finish();
ROLLBACK;
