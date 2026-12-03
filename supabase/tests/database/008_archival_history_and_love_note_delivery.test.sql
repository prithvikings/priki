BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT extensions.plan(14);

SELECT extensions.has_function('private','is_current_or_former_couple_member',ARRAY['uuid'],
  'historical membership authorization helper exists');
SELECT extensions.has_function('public','archive_couple',ARRAY['uuid'],
  'couple archive RPC exists');
SELECT extensions.has_function('public','deliver_love_note',ARRAY['uuid'],
  'service-role Love Note delivery RPC exists');

INSERT INTO auth.users (id,email,raw_user_meta_data) VALUES
('80000000-0000-4000-8000-000000000001','archive-owner@example.test','{"display_name":"Archive Owner"}'),
('80000000-0000-4000-8000-000000000002','archive-partner@example.test','{"display_name":"Archive Partner"}'),
('80000000-0000-4000-8000-000000000003','archive-outsider@example.test','{"display_name":"Archive Outsider"}');

SELECT pg_catalog.set_config('request.jwt.claim.sub','80000000-0000-4000-8000-000000000001',true);
SELECT pg_catalog.set_config('test.archive_couple',public.create_couple()::text,true);
SELECT pg_catalog.set_config('test.archive_invite',(SELECT token FROM public.create_pairing_invitation()),true);
SELECT pg_catalog.set_config('request.jwt.claim.sub','80000000-0000-4000-8000-000000000002',true);
SELECT public.accept_pairing_invitation(current_setting('test.archive_invite'));

SET LOCAL ROLE authenticated;
SELECT pg_catalog.set_config('request.jwt.claim.sub','80000000-0000-4000-8000-000000000001',true);
INSERT INTO public.memories(couple_id,title,memory_date)
VALUES(current_setting('test.archive_couple')::uuid,'Historical memory',DATE '2026-12-01');

INSERT INTO public.love_notes(couple_id,recipient_id,body,status,scheduled_for)
VALUES(current_setting('test.archive_couple')::uuid,'80000000-0000-4000-8000-000000000002',
  'A scheduled note', 'scheduled',pg_catalog.clock_timestamp()+interval '1 day');
INSERT INTO public.love_notes(couple_id,recipient_id,body,status)
VALUES(current_setting('test.archive_couple')::uuid,'80000000-0000-4000-8000-000000000002',
  'A pending sent note', 'sent');
RESET ROLE;

SELECT pg_catalog.set_config('request.jwt.claim.sub','80000000-0000-4000-8000-000000000001',true);
SELECT extensions.ok(public.archive_couple(current_setting('test.archive_couple')::uuid),
  'active member can archive their couple');

SELECT pg_catalog.set_config('request.jwt.claim.sub','80000000-0000-4000-8000-000000000002',true);
SELECT extensions.ok(
  NOT public.archive_couple(current_setting('test.archive_couple')::uuid),
  'repeat archive request by the former partner is idempotent'
);
SELECT pg_catalog.set_config('request.jwt.claim.sub','80000000-0000-4000-8000-000000000001',true);

SELECT extensions.is(
  (SELECT pg_catalog.count(*)::integer FROM public.love_notes
   WHERE couple_id=current_setting('test.archive_couple')::uuid AND status='cancelled'),
  2,'archival cancels scheduled and sent-but-undelivered notes');

SELECT extensions.ok(
  NOT public.deliver_love_note((
    SELECT id FROM public.love_notes
    WHERE couple_id=current_setting('test.archive_couple')::uuid
      AND body='A pending sent note'
  )),
  'a stale delivery job cannot deliver a note cancelled by archival'
);

SET LOCAL ROLE authenticated;
SELECT pg_catalog.set_config('request.jwt.claim.sub','80000000-0000-4000-8000-000000000001',true);
SELECT extensions.throws_ok(
  $$INSERT INTO public.memories(couple_id,title,memory_date)
    VALUES(current_setting('test.archive_couple')::uuid,'Must be denied',DATE '2026-12-02')$$,
  '42501', NULL,
  'former member cannot create a new Memory after archival'
);
RESET ROLE;

SET LOCAL ROLE authenticated;
SELECT pg_catalog.set_config('request.jwt.claim.sub','80000000-0000-4000-8000-000000000001',true);
SELECT extensions.is(
  (SELECT pg_catalog.count(*)::integer FROM public.memories
   WHERE couple_id=current_setting('test.archive_couple')::uuid),
  1,'first former partner can read historical Memories');
SELECT extensions.is(
  (SELECT pg_catalog.count(*)::integer FROM public.love_notes
   WHERE couple_id=current_setting('test.archive_couple')::uuid),
  2,'sender can read their cancelled historical Love Notes');

SELECT pg_catalog.set_config('request.jwt.claim.sub','80000000-0000-4000-8000-000000000002',true);
SELECT extensions.is(
  (SELECT pg_catalog.count(*)::integer FROM public.memories
   WHERE couple_id=current_setting('test.archive_couple')::uuid),
  1,'second former partner can read historical Memories');
SELECT extensions.is(
  (SELECT pg_catalog.count(*)::integer FROM public.love_notes
   WHERE couple_id=current_setting('test.archive_couple')::uuid),
  0,'recipient cannot read undelivered cancelled Love Notes');

SELECT pg_catalog.set_config('request.jwt.claim.sub','80000000-0000-4000-8000-000000000003',true);
SELECT extensions.is(
  (SELECT pg_catalog.count(*)::integer FROM public.memories
   WHERE couple_id=current_setting('test.archive_couple')::uuid),
  0,'unrelated user cannot read archived Memories');

RESET ROLE;
SELECT pg_catalog.set_config('request.jwt.claim.sub','80000000-0000-4000-8000-000000000001',true);
SELECT extensions.ok(
  NOT private.is_current_user_active_couple_member(current_setting('test.archive_couple')::uuid)
  AND private.is_current_or_former_couple_member(current_setting('test.archive_couple')::uuid),
  'archived member has historical but not active authorization');

SELECT * FROM extensions.finish();
ROLLBACK;
