BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT extensions.plan(14);

SELECT extensions.has_table('public','daily_questions','Daily Us question bank exists');
SELECT extensions.has_table('public','daily_prompts','couple-day prompts exist');
SELECT extensions.has_table('public','daily_answers','per-member answers exist');
SELECT extensions.has_table('public','daily_prompt_skips','individual skips exist');
SELECT extensions.has_table('public','daily_reactions','post-reveal reactions exist');
SELECT extensions.has_function('public','get_or_create_daily_prompt',ARRAY[]::text[],
  'daily prompt assignment RPC exists');

INSERT INTO auth.users(id,email,raw_user_meta_data) VALUES
('90000000-0000-4000-8000-000000000001','daily-owner@example.test','{"display_name":"Daily Owner"}'),
('90000000-0000-4000-8000-000000000002','daily-partner@example.test','{"display_name":"Daily Partner"}'),
('90000000-0000-4000-8000-000000000003','daily-outsider@example.test','{"display_name":"Daily Outsider"}');

SELECT pg_catalog.set_config('request.jwt.claim.sub','90000000-0000-4000-8000-000000000001',true);
SELECT pg_catalog.set_config('test.daily_couple',public.create_couple()::text,true);
SELECT pg_catalog.set_config('test.daily_invite',(SELECT token FROM public.create_pairing_invitation()),true);
SELECT pg_catalog.set_config('request.jwt.claim.sub','90000000-0000-4000-8000-000000000002',true);
SELECT public.accept_pairing_invitation(current_setting('test.daily_invite'));

SET LOCAL ROLE authenticated;
SELECT pg_catalog.set_config('request.jwt.claim.sub','90000000-0000-4000-8000-000000000001',true);
UPDATE public.couple_settings SET timezone='Asia/Kolkata'
WHERE couple_id=current_setting('test.daily_couple')::uuid;
SELECT pg_catalog.set_config('test.daily_prompt_owner',
  (SELECT id::text FROM public.get_or_create_daily_prompt()),true);
SELECT extensions.is(
  (SELECT pg_catalog.count(*)::integer FROM public.daily_prompts
   WHERE couple_id=current_setting('test.daily_couple')::uuid),1,
  'first member creates exactly one prompt for the couple-day');

SELECT pg_catalog.set_config('request.jwt.claim.sub','90000000-0000-4000-8000-000000000002',true);
SELECT pg_catalog.set_config('test.daily_prompt_partner',
  (SELECT id::text FROM public.get_or_create_daily_prompt()),true);
SELECT extensions.is(current_setting('test.daily_prompt_partner'),
  current_setting('test.daily_prompt_owner'),
  'second member receives the exact same couple-day prompt');
SELECT extensions.is(
  (SELECT pg_catalog.count(*)::integer FROM public.daily_prompts
   WHERE couple_id=current_setting('test.daily_couple')::uuid),1,
  'repeated assignment does not create a duplicate prompt');

SELECT pg_catalog.set_config('request.jwt.claim.sub','90000000-0000-4000-8000-000000000001',true);
INSERT INTO public.daily_answers(prompt_id,couple_id,user_id,answer_text)
VALUES(current_setting('test.daily_prompt_owner')::uuid,
  current_setting('test.daily_couple')::uuid,
  '90000000-0000-4000-8000-000000000001','My private answer');
SELECT pg_catalog.set_config('request.jwt.claim.sub','90000000-0000-4000-8000-000000000002',true);
SELECT extensions.is(
  (SELECT pg_catalog.count(*)::integer FROM public.daily_answers
   WHERE prompt_id=current_setting('test.daily_prompt_partner')::uuid),0,
  'partner cannot read an answer before submitting their own');

INSERT INTO public.daily_answers(prompt_id,couple_id,user_id,answer_text)
VALUES(current_setting('test.daily_prompt_partner')::uuid,
  current_setting('test.daily_couple')::uuid,
  '90000000-0000-4000-8000-000000000002','My answer too');
SELECT extensions.is(
  (SELECT pg_catalog.count(*)::integer FROM public.daily_answers
   WHERE prompt_id=current_setting('test.daily_prompt_partner')::uuid),2,
  'both answers are visible after both partners submit');

UPDATE public.daily_answers SET answer_text='Attempt to change partner answer'
WHERE prompt_id=current_setting('test.daily_prompt_partner')::uuid
  AND user_id='90000000-0000-4000-8000-000000000001';
SELECT extensions.is(
  (SELECT answer_text FROM public.daily_answers
   WHERE prompt_id=current_setting('test.daily_prompt_partner')::uuid
     AND user_id='90000000-0000-4000-8000-000000000001'),
  'My private answer','partner cannot modify another member answer');

SELECT pg_catalog.set_config('request.jwt.claim.sub','90000000-0000-4000-8000-000000000001',true);
SELECT extensions.ok(public.archive_couple(current_setting('test.daily_couple')::uuid),
  'Daily Us couple can be archived');
SELECT extensions.is(
  (SELECT pg_catalog.count(*)::integer FROM public.daily_answers
   WHERE prompt_id=current_setting('test.daily_prompt_owner')::uuid),2,
  'former partners retain revealed Daily Us history');

SELECT * FROM extensions.finish();
ROLLBACK;
