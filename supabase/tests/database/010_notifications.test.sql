BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT extensions.plan(11);

SELECT extensions.has_column('public','notification_deliveries','lease_token',
  'notification deliveries have fencing tokens');
SELECT extensions.has_function('public','enqueue_notification_deliveries',ARRAY['uuid'],
  'idempotent per-device enqueue function exists');
SELECT extensions.has_function('public','claim_notification_deliveries',ARRAY['integer'],
  'atomic delivery claim function exists');

INSERT INTO auth.users(id,email,raw_user_meta_data) VALUES
('a1000000-0000-4000-8000-000000000001','notify-owner@example.test','{"display_name":"Notify Owner"}'),
('a1000000-0000-4000-8000-000000000002','notify-partner@example.test','{"display_name":"Notify Partner"}'),
('a1000000-0000-4000-8000-000000000003','notify-outsider@example.test','{"display_name":"Notify Outsider"}');

SELECT pg_catalog.set_config('request.jwt.claim.sub','a1000000-0000-4000-8000-000000000001',true);
SELECT pg_catalog.set_config('test.notify_couple',public.create_couple()::text,true);
SELECT pg_catalog.set_config('test.notify_invite',(SELECT token FROM public.create_pairing_invitation()),true);
SELECT pg_catalog.set_config('request.jwt.claim.sub','a1000000-0000-4000-8000-000000000002',true);
SELECT public.accept_pairing_invitation(current_setting('test.notify_invite'));

SELECT extensions.is(
  (SELECT count(*)::integer FROM public.notification_preferences
   WHERE couple_id=current_setting('test.notify_couple')::uuid),2,
  'each couple member receives independent default preferences');

SET LOCAL ROLE authenticated;
SELECT pg_catalog.set_config('request.jwt.claim.sub','a1000000-0000-4000-8000-000000000001',true);
INSERT INTO public.push_tokens(user_id,token,platform)
VALUES ('a1000000-0000-4000-8000-000000000001','ExponentPushToken[notify-owner-device-0000000000000001]','ios');
RESET ROLE;

SELECT pg_catalog.set_config('request.jwt.claim.sub','',true);
INSERT INTO public.notifications(couple_id,recipient_id,actor_id,notification_type,title,body,dedupe_key)
VALUES(current_setting('test.notify_couple')::uuid,
  'a1000000-0000-4000-8000-000000000001',
  'a1000000-0000-4000-8000-000000000002',
  'affection','A little affection','You received a hug','test-affection-1')
ON CONFLICT (recipient_id,dedupe_key) DO NOTHING;
SELECT pg_catalog.set_config('test.notify_id',
  (SELECT id::text FROM public.notifications WHERE dedupe_key='test-affection-1'),true);

SELECT extensions.is(public.enqueue_notification_deliveries(current_setting('test.notify_id')::uuid),1,
  'one delivery is queued for the active device');
SELECT extensions.is(public.enqueue_notification_deliveries(current_setting('test.notify_id')::uuid),0,
  're-enqueue does not create a duplicate device delivery');

SELECT pg_catalog.set_config('test.delivery_id',
  (SELECT id::text FROM public.notification_deliveries
   WHERE notification_id=current_setting('test.notify_id')::uuid),true);
SELECT pg_catalog.set_config('test.lease',
  (SELECT lease_token::text FROM public.claim_notification_deliveries(10)
   WHERE id=current_setting('test.delivery_id')::uuid),true);
SELECT extensions.ok(current_setting('test.lease') IS NOT NULL,
  'worker atomically claims a delivery with a fencing token');

SELECT extensions.ok(
  NOT public.complete_notification_delivery(
    current_setting('test.delivery_id')::uuid,
    extensions.gen_random_uuid()
  ),
  'stale or incorrect worker lease cannot complete a delivery');
SELECT extensions.ok(
  public.complete_notification_delivery(
    current_setting('test.delivery_id')::uuid,
    current_setting('test.lease')::uuid
  ),
  'current lease can record provider acceptance');

SELECT extensions.is(
  (SELECT status FROM public.notification_deliveries
   WHERE id=current_setting('test.delivery_id')::uuid),
  'accepted_by_provider','provider acceptance is recorded as acceptance, not device receipt');

SELECT pg_catalog.set_config('request.jwt.claim.sub','a1000000-0000-4000-8000-000000000003',true);
SET LOCAL ROLE authenticated;
SELECT extensions.is(
  (SELECT count(*)::integer FROM public.notifications
   WHERE id=current_setting('test.notify_id')::uuid),0,
  'unrelated user cannot read another recipient inbox');
RESET ROLE;

SELECT * FROM extensions.finish();
ROLLBACK;
