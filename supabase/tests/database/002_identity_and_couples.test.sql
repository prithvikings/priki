BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT extensions.plan(25);

SELECT extensions.has_table('public', 'profiles', 'profiles table exists');
SELECT extensions.has_table('public', 'couples', 'couples table exists');
SELECT extensions.has_table('public', 'couple_members', 'couple_members table exists');
SELECT extensions.has_table('public', 'pairing_invitations', 'pairing_invitations table exists');

SELECT extensions.ok(
  (SELECT relrowsecurity FROM pg_catalog.pg_class WHERE oid = 'public.profiles'::regclass),
  'profiles has row-level security enabled'
);
SELECT extensions.ok(
  (SELECT relrowsecurity FROM pg_catalog.pg_class WHERE oid = 'public.couples'::regclass),
  'couples has row-level security enabled'
);
SELECT extensions.ok(
  (SELECT relrowsecurity FROM pg_catalog.pg_class WHERE oid = 'public.couple_members'::regclass),
  'couple_members has row-level security enabled'
);
SELECT extensions.ok(
  (SELECT relrowsecurity FROM pg_catalog.pg_class WHERE oid = 'public.pairing_invitations'::regclass),
  'pairing_invitations has row-level security enabled'
);

-- Insert Auth users as the local database owner. The auth trigger must create
-- one corresponding Priki profile for each user.
INSERT INTO auth.users (id, email, raw_user_meta_data)
VALUES
  ('10000000-0000-4000-8000-000000000001', 'priki-owner@example.test', '{"display_name":"Owner"}'::jsonb),
  ('10000000-0000-4000-8000-000000000002', 'priki-partner@example.test', '{"display_name":"Partner"}'::jsonb),
  ('10000000-0000-4000-8000-000000000003', 'priki-outsider@example.test', '{"display_name":"Outsider"}'::jsonb);

SELECT extensions.is(
  (SELECT pg_catalog.count(*)::integer FROM public.profiles),
  3,
  'Auth user creation automatically creates profiles'
);

-- User one creates a couple and issues an invitation.
SELECT pg_catalog.set_config(
  'request.jwt.claim.sub',
  '10000000-0000-4000-8000-000000000001',
  true
);
SELECT pg_catalog.set_config(
  'test.couple_id',
  public.create_couple()::text,
  true
);

SELECT extensions.is(
  (SELECT pg_catalog.count(*)::integer
   FROM public.couple_members
   WHERE couple_id = current_setting('test.couple_id')::uuid
     AND user_id = '10000000-0000-4000-8000-000000000001'
     AND status = 'active'),
  1,
  'create_couple creates the first active membership atomically'
);

SELECT pg_catalog.set_config(
  'test.invitation',
  (
    SELECT invitation_id::text || ':' || token
    FROM public.create_pairing_invitation()
  ),
  true
);

SELECT extensions.ok(
  pg_catalog.split_part(current_setting('test.invitation'), ':', 2) ~ '^[0-9a-f]{64}

SELECT extensions.is(
  (SELECT pg_catalog.count(*)::integer
   FROM public.pairing_invitations
   WHERE couple_id = current_setting('test.couple_id')::uuid
     AND status = 'pending'
     AND token_hash <> pg_catalog.split_part(current_setting('test.invitation'), ':', 2)),
  1,
  'database stores a token hash rather than the plaintext invitation token'
);

-- User two accepts the single-use invitation.
SELECT pg_catalog.set_config(
  'request.jwt.claim.sub',
  '10000000-0000-4000-8000-000000000002',
  true
);
SELECT extensions.is(
  public.accept_pairing_invitation(
    pg_catalog.split_part(current_setting('test.invitation'), ':', 2)
  ),
  current_setting('test.couple_id')::uuid,
  'accept_pairing_invitation joins the invitee to the inviter couple'
);

SELECT extensions.is(
  (SELECT pg_catalog.count(*)::integer
   FROM public.couple_members
   WHERE couple_id = current_setting('test.couple_id')::uuid
     AND status = 'active'),
  2,
  'a couple has exactly two active members after invitation acceptance'
);

SELECT extensions.is(
  (SELECT status FROM public.pairing_invitations
   WHERE id = pg_catalog.split_part(current_setting('test.invitation'), ':', 1)::uuid),
  'accepted',
  'accepted invitation is marked as consumed'
);

SELECT pg_catalog.set_config(
  'request.jwt.claim.sub',
  '10000000-0000-4000-8000-000000000003',
  true
);
SELECT extensions.throws_ok(
  pg_catalog.format(
    'SELECT public.accept_pairing_invitation(%L)',
    pg_catalog.split_part(current_setting('test.invitation'), ':', 2)
  ),
  'P0001',
  'Invitation is invalid or expired',
  'an invitation token cannot be accepted twice'
);

SELECT pg_catalog.set_config(
  'request.jwt.claim.sub',
  '10000000-0000-4000-8000-000000000001',
  true
);
SELECT extensions.throws_ok(
  'SELECT public.create_pairing_invitation()',
  'P0001',
  'This couple already has two active members',
  'a full couple cannot issue another invitation'
);

-- Check profile and couple visibility through actual authenticated RLS queries.
SELECT pg_catalog.set_config(
  'request.jwt.claim.sub',
  '10000000-0000-4000-8000-000000000001',
  true
);
SET LOCAL ROLE authenticated;
SELECT pg_catalog.set_config(
  'test.owner_profile_rows',
  (SELECT pg_catalog.count(*)::text FROM public.profiles),
  true
);
SELECT pg_catalog.set_config(
  'test.owner_couple_rows',
  (SELECT pg_catalog.count(*)::text FROM public.couples),
  true
);
SELECT pg_catalog.set_config(
  'test.owner_member_rows',
  (SELECT pg_catalog.count(*)::text FROM public.couple_members),
  true
);
RESET ROLE;

SELECT extensions.is(current_setting('test.owner_profile_rows')::integer, 2, 'an active member sees their own and their partner profile');
SELECT extensions.is(current_setting('test.owner_couple_rows')::integer, 1, 'a couple member can read their couple row');
SELECT extensions.is(current_setting('test.owner_member_rows')::integer, 2, 'an active member can see both active membership rows');

-- An unrelated authenticated user can see only their own profile and no couple.
SELECT pg_catalog.set_config(
  'request.jwt.claim.sub',
  '10000000-0000-4000-8000-000000000003',
  true
);
SET LOCAL ROLE authenticated;
SELECT pg_catalog.set_config(
  'test.outsider_profile_rows',
  (SELECT pg_catalog.count(*)::text FROM public.profiles),
  true
);
SELECT pg_catalog.set_config(
  'test.outsider_couple_rows',
  (SELECT pg_catalog.count(*)::text FROM public.couples),
  true
);
RESET ROLE;

SELECT extensions.is(current_setting('test.outsider_profile_rows')::integer, 1, 'an unrelated user cannot read other profiles');
SELECT extensions.is(current_setting('test.outsider_couple_rows')::integer, 0, 'an unrelated user cannot read another couple');

SELECT extensions.ok(
  NOT pg_catalog.has_table_privilege('authenticated', 'public.pairing_invitations', 'SELECT'),
  'authenticated clients cannot read invitation rows or token hashes directly'
);
SELECT extensions.ok(
  pg_catalog.has_function_privilege('authenticated', 'public.accept_pairing_invitation(text)', 'EXECUTE'),
  'authenticated clients can accept invitations through the RPC'
);
SELECT extensions.ok(
  NOT pg_catalog.has_function_privilege('anon', 'public.accept_pairing_invitation(text)', 'EXECUTE'),
  'anonymous clients cannot accept invitations'
);

SELECT * FROM extensions.finish();

ROLLBACK;
,
  'pairing invitation returns a 256-bit hex token'
);

SELECT extensions.is(
  (SELECT pg_catalog.count(*)::integer
   FROM public.pairing_invitations
   WHERE couple_id = current_setting('test.couple_id')::uuid
     AND status = 'pending'
     AND token_hash <> pg_catalog.split_part(current_setting('test.invitation'), ':', 2)),
  1,
  'database stores a token hash rather than the plaintext invitation token'
);

-- User two accepts the single-use invitation.
SELECT pg_catalog.set_config(
  'request.jwt.claim.sub',
  '10000000-0000-4000-8000-000000000002',
  true
);
SELECT extensions.is(
  public.accept_pairing_invitation(
    pg_catalog.split_part(current_setting('test.invitation'), ':', 2)
  ),
  current_setting('test.couple_id')::uuid,
  'accept_pairing_invitation joins the invitee to the inviter couple'
);

SELECT extensions.is(
  (SELECT pg_catalog.count(*)::integer
   FROM public.couple_members
   WHERE couple_id = current_setting('test.couple_id')::uuid
     AND status = 'active'),
  2,
  'a couple has exactly two active members after invitation acceptance'
);

SELECT extensions.is(
  (SELECT status FROM public.pairing_invitations
   WHERE id = pg_catalog.split_part(current_setting('test.invitation'), ':', 1)::uuid),
  'accepted',
  'accepted invitation is marked as consumed'
);

SELECT extensions.throws_ok(
  pg_catalog.format(
    'SELECT public.accept_pairing_invitation(%L)',
    pg_catalog.split_part(current_setting('test.invitation'), ':', 2)
  ),
  'P0001',
  'Invitation is invalid or expired',
  'an invitation token cannot be accepted twice'
);

SELECT extensions.throws_ok(
  'SELECT public.create_pairing_invitation()',
  'P0001',
  'This couple already has two active members',
  'a full couple cannot issue another invitation'
);

-- Check profile and couple visibility through actual authenticated RLS queries.
SELECT pg_catalog.set_config(
  'request.jwt.claim.sub',
  '10000000-0000-4000-8000-000000000001',
  true
);
SET LOCAL ROLE authenticated;
SELECT pg_catalog.set_config(
  'test.owner_profile_rows',
  (SELECT pg_catalog.count(*)::text FROM public.profiles),
  true
);
SELECT pg_catalog.set_config(
  'test.owner_couple_rows',
  (SELECT pg_catalog.count(*)::text FROM public.couples),
  true
);
SELECT pg_catalog.set_config(
  'test.owner_member_rows',
  (SELECT pg_catalog.count(*)::text FROM public.couple_members),
  true
);
RESET ROLE;

SELECT extensions.is(current_setting('test.owner_profile_rows')::integer, 2, 'an active member sees their own and their partner profile');
SELECT extensions.is(current_setting('test.owner_couple_rows')::integer, 1, 'a couple member can read their couple row');
SELECT extensions.is(current_setting('test.owner_member_rows')::integer, 2, 'an active member can see both active membership rows');

-- An unrelated authenticated user can see only their own profile and no couple.
SELECT pg_catalog.set_config(
  'request.jwt.claim.sub',
  '10000000-0000-4000-8000-000000000003',
  true
);
SET LOCAL ROLE authenticated;
SELECT pg_catalog.set_config(
  'test.outsider_profile_rows',
  (SELECT pg_catalog.count(*)::text FROM public.profiles),
  true
);
SELECT pg_catalog.set_config(
  'test.outsider_couple_rows',
  (SELECT pg_catalog.count(*)::text FROM public.couples),
  true
);
RESET ROLE;

SELECT extensions.is(current_setting('test.outsider_profile_rows')::integer, 1, 'an unrelated user cannot read other profiles');
SELECT extensions.is(current_setting('test.outsider_couple_rows')::integer, 0, 'an unrelated user cannot read another couple');

SELECT extensions.ok(
  NOT pg_catalog.has_table_privilege('authenticated', 'public.pairing_invitations', 'SELECT'),
  'authenticated clients cannot read invitation rows or token hashes directly'
);
SELECT extensions.ok(
  pg_catalog.has_function_privilege('authenticated', 'public.accept_pairing_invitation(text)', 'EXECUTE'),
  'authenticated clients can accept invitations through the RPC'
);
SELECT extensions.ok(
  NOT pg_catalog.has_function_privilege('anon', 'public.accept_pairing_invitation(text)', 'EXECUTE'),
  'anonymous clients cannot accept invitations'
);

SELECT * FROM extensions.finish();

ROLLBACK;
