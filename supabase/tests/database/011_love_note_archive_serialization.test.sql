BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT extensions.plan(4);

SELECT extensions.has_function('private','lock_active_couple_for_love_note',ARRAY[]::text[],
  'Love Note mutations serialize on the parent couple row');
SELECT extensions.has_trigger('public','love_notes','love_notes_00_lock_active_couple',
  'Love Note parent lock trigger is installed');

INSERT INTO auth.users(id,email,raw_user_meta_data) VALUES
('a2000000-0000-4000-8000-000000000001','note-lock-owner@example.test','{"display_name":"Lock Owner"}'),
('a2000000-0000-4000-8000-000000000002','note-lock-partner@example.test','{"display_name":"Lock Partner"}');

SELECT pg_catalog.set_config('request.jwt.claim.sub','a2000000-0000-4000-8000-000000000001',true);
SELECT pg_catalog.set_config('test.lock_couple',public.create_couple()::text,true);
SELECT pg_catalog.set_config('test.lock_invite',(SELECT token FROM public.create_pairing_invitation()),true);
SELECT pg_catalog.set_config('request.jwt.claim.sub','a2000000-0000-4000-8000-000000000002',true);
SELECT public.accept_pairing_invitation(current_setting('test.lock_invite'));

SET LOCAL ROLE authenticated;
SELECT pg_catalog.set_config('request.jwt.claim.sub','a2000000-0000-4000-8000-000000000001',true);
INSERT INTO public.love_notes(couple_id,recipient_id,body)
VALUES(current_setting('test.lock_couple')::uuid,
  'a2000000-0000-4000-8000-000000000002','Locking test note');
RESET ROLE;

SELECT extensions.ok(
  (SELECT count(*)=1 FROM public.love_notes
   WHERE couple_id=current_setting('test.lock_couple')::uuid),
  'active couple can create a note through the parent-lock trigger'
);

SELECT pg_catalog.set_config('request.jwt.claim.sub','a2000000-0000-4000-8000-000000000001',true);
SELECT public.archive_couple(current_setting('test.lock_couple')::uuid);
SET LOCAL ROLE authenticated;
SELECT pg_catalog.set_config('request.jwt.claim.sub','a2000000-0000-4000-8000-000000000001',true);
SELECT extensions.throws_ok(
  $$INSERT INTO public.love_notes(couple_id,recipient_id,body)
    VALUES(current_setting('test.lock_couple')::uuid,
      'a2000000-0000-4000-8000-000000000002','Must not be created')$$,
  '42501', NULL,
  'archived couple cannot create a Love Note');
RESET ROLE;

SELECT * FROM extensions.finish();
ROLLBACK;
