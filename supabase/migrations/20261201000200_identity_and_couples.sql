-- Priki identity and couple foundation.
-- Authentication is owned by Supabase Auth. This migration adds profile,
-- couple membership, and single-use pairing invitation persistence.

CREATE TABLE public.profiles (
  id uuid PRIMARY KEY REFERENCES auth.users (id) ON DELETE CASCADE,
  display_name text NOT NULL DEFAULT '',
  avatar_path text,
  created_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  updated_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  version integer NOT NULL DEFAULT 1,
  CONSTRAINT profiles_display_name_length_check
    CHECK (pg_catalog.char_length(display_name) <= 60),
  CONSTRAINT profiles_avatar_path_length_check
    CHECK (avatar_path IS NULL OR pg_catalog.char_length(avatar_path) <= 1024),
  CONSTRAINT profiles_version_positive_check CHECK (version >= 1)
);

CREATE TABLE public.couples (
  id uuid PRIMARY KEY DEFAULT extensions.gen_random_uuid(),
  created_by uuid REFERENCES auth.users (id) ON DELETE SET NULL,
  status text NOT NULL DEFAULT 'active',
  archived_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  updated_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  version integer NOT NULL DEFAULT 1,
  CONSTRAINT couples_status_check CHECK (status IN ('active', 'archived')),
  CONSTRAINT couples_archive_state_check CHECK (
    (status = 'active' AND archived_at IS NULL)
    OR (status = 'archived' AND archived_at IS NOT NULL)
  ),
  CONSTRAINT couples_version_positive_check CHECK (version >= 1)
);

CREATE TABLE public.couple_members (
  couple_id uuid NOT NULL REFERENCES public.couples (id) ON DELETE CASCADE,
  user_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  status text NOT NULL DEFAULT 'active',
  joined_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  ended_at timestamptz,
  updated_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  version integer NOT NULL DEFAULT 1,
  CONSTRAINT couple_members_pkey PRIMARY KEY (couple_id, user_id),
  CONSTRAINT couple_members_status_check CHECK (status IN ('active', 'ended')),
  CONSTRAINT couple_members_state_check CHECK (
    (status = 'active' AND ended_at IS NULL)
    OR (status = 'ended' AND ended_at IS NOT NULL)
  ),
  CONSTRAINT couple_members_version_positive_check CHECK (version >= 1)
);

-- A user may belong to only one active couple at a time. Historical memberships
-- remain available after they are ended.
CREATE UNIQUE INDEX couple_members_one_active_couple_per_user_idx
  ON public.couple_members (user_id)
  WHERE status = 'active';

CREATE INDEX couple_members_user_history_idx
  ON public.couple_members (user_id, joined_at DESC);

CREATE TABLE public.pairing_invitations (
  id uuid PRIMARY KEY DEFAULT extensions.gen_random_uuid(),
  couple_id uuid NOT NULL REFERENCES public.couples (id) ON DELETE CASCADE,
  created_by uuid REFERENCES auth.users (id) ON DELETE SET NULL,
  token_hash text NOT NULL UNIQUE,
  status text NOT NULL DEFAULT 'pending',
  expires_at timestamptz NOT NULL,
  accepted_by uuid REFERENCES auth.users (id) ON DELETE SET NULL,
  accepted_at timestamptz,
  revoked_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  updated_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  version integer NOT NULL DEFAULT 1,
  CONSTRAINT pairing_invitations_status_check
    CHECK (status IN ('pending', 'accepted', 'revoked')),
  CONSTRAINT pairing_invitations_token_hash_format_check
    CHECK (token_hash ~ '^[0-9a-f]{64}$'),
  CONSTRAINT pairing_invitations_expiry_check
    CHECK (expires_at > created_at),
  CONSTRAINT pairing_invitations_state_check CHECK (
    (status = 'pending' AND accepted_by IS NULL AND accepted_at IS NULL AND revoked_at IS NULL)
    OR (status = 'accepted' AND accepted_by IS NOT NULL AND accepted_at IS NOT NULL AND revoked_at IS NULL)
    OR (status = 'revoked' AND accepted_by IS NULL AND accepted_at IS NULL AND revoked_at IS NOT NULL)
  ),
  CONSTRAINT pairing_invitations_version_positive_check CHECK (version >= 1)
);

CREATE UNIQUE INDEX pairing_invitations_one_pending_per_couple_idx
  ON public.pairing_invitations (couple_id)
  WHERE status = 'pending';

CREATE INDEX pairing_invitations_couple_created_idx
  ON public.pairing_invitations (couple_id, created_at DESC);

-- Mutable rows use the common timestamp/version helpers from migration 001.
CREATE TRIGGER profiles_set_updated_at_and_version
BEFORE UPDATE ON public.profiles
FOR EACH ROW EXECUTE FUNCTION private.set_updated_at_and_version();

CREATE TRIGGER couples_set_updated_at_and_version
BEFORE UPDATE ON public.couples
FOR EACH ROW EXECUTE FUNCTION private.set_updated_at_and_version();

CREATE TRIGGER couple_members_set_updated_at_and_version
BEFORE UPDATE ON public.couple_members
FOR EACH ROW EXECUTE FUNCTION private.set_updated_at_and_version();

CREATE TRIGGER pairing_invitations_set_updated_at_and_version
BEFORE UPDATE ON public.pairing_invitations
FOR EACH ROW EXECUTE FUNCTION private.set_updated_at_and_version();

-- Serialize membership changes on the parent couple row. This enforces the
-- two-person limit even when two invitation acceptances race concurrently.
CREATE OR REPLACE FUNCTION private.enforce_couple_member_limit()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_couple_status text;
  v_active_members integer;
BEGIN
  IF NEW.status <> 'active' THEN
    RETURN NEW;
  END IF;

  SELECT couple.status
  INTO v_couple_status
  FROM public.couples AS couple
  WHERE couple.id = NEW.couple_id
  FOR UPDATE;

  IF v_couple_status IS DISTINCT FROM 'active' THEN
    RAISE EXCEPTION 'Cannot add a member to an inactive couple'
      USING ERRCODE = '23514';
  END IF;

  SELECT pg_catalog.count(*)
  INTO v_active_members
  FROM public.couple_members AS member
  WHERE member.couple_id = NEW.couple_id
    AND member.status = 'active'
    AND member.user_id <> NEW.user_id;

  IF v_active_members >= 2 THEN
    RAISE EXCEPTION 'A couple can have at most two active members'
      USING ERRCODE = '23514';
  END IF;

  RETURN NEW;
END;
$function$;

CREATE TRIGGER couple_members_enforce_limit
BEFORE INSERT OR UPDATE OF couple_id, status ON public.couple_members
FOR EACH ROW EXECUTE FUNCTION private.enforce_couple_member_limit();

-- If a couple is archived by a trusted administrative workflow in a later
-- migration, end its active memberships atomically.
CREATE OR REPLACE FUNCTION private.end_memberships_when_couple_archived()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
BEGIN
  IF OLD.status = 'active' AND NEW.status = 'archived' THEN
    UPDATE public.couple_members
    SET status = 'ended',
        ended_at = COALESCE(NEW.archived_at, pg_catalog.clock_timestamp())
    WHERE couple_id = NEW.id
      AND status = 'active';
  END IF;

  RETURN NEW;
END;
$function$;

CREATE TRIGGER couples_end_memberships_on_archive
AFTER UPDATE OF status ON public.couples
FOR EACH ROW EXECUTE FUNCTION private.end_memberships_when_couple_archived();

-- Create a profile automatically for every newly registered Auth user.
CREATE OR REPLACE FUNCTION private.handle_new_auth_user()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
BEGIN
  INSERT INTO public.profiles (id, display_name)
  VALUES (
    NEW.id,
    pg_catalog.left(
      pg_catalog.btrim(COALESCE(NEW.raw_user_meta_data ->> 'display_name', '')),
      60
    )
  )
  ON CONFLICT (id) DO NOTHING;

  RETURN NEW;
END;
$function$;

CREATE TRIGGER on_auth_user_created_create_priki_profile
AFTER INSERT ON auth.users
FOR EACH ROW EXECUTE FUNCTION private.handle_new_auth_user();

-- Create the first couple and its first membership as one atomic operation.
CREATE OR REPLACE FUNCTION public.create_couple()
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_user_id uuid := auth.uid();
  v_couple_id uuid;
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Authentication is required' USING ERRCODE = '28000';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM public.couple_members AS member
    WHERE member.user_id = v_user_id
      AND member.status = 'active'
  ) THEN
    RAISE EXCEPTION 'User already belongs to an active couple'
      USING ERRCODE = '23505';
  END IF;

  INSERT INTO public.couples (created_by)
  VALUES (v_user_id)
  RETURNING id INTO v_couple_id;

  INSERT INTO public.couple_members (couple_id, user_id)
  VALUES (v_couple_id, v_user_id);

  RETURN v_couple_id;
END;
$function$;

-- Generate a high-entropy invite token. Only its SHA-256 hash is persisted;
-- the plaintext token is returned once to the inviter.
CREATE OR REPLACE FUNCTION public.create_pairing_invitation(
  p_expires_in interval DEFAULT interval '7 days'
)
RETURNS TABLE (invitation_id uuid, token text, expires_at timestamptz)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_user_id uuid := auth.uid();
  v_couple_id uuid;
  v_active_members integer;
  v_token text;
  v_expires_at timestamptz;
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Authentication is required' USING ERRCODE = '28000';
  END IF;

  IF p_expires_in IS NULL
     OR p_expires_in <= interval '0 seconds'
     OR p_expires_in > interval '30 days' THEN
    RAISE EXCEPTION 'Invitation expiry must be between 1 second and 30 days'
      USING ERRCODE = '22023';
  END IF;

  SELECT couple.id
  INTO v_couple_id
  FROM public.couples AS couple
  JOIN public.couple_members AS member
    ON member.couple_id = couple.id
  WHERE member.user_id = v_user_id
    AND member.status = 'active'
    AND couple.status = 'active'
  FOR UPDATE OF couple;

  IF v_couple_id IS NULL THEN
    RAISE EXCEPTION 'An active couple is required to create an invitation'
      USING ERRCODE = 'P0001';
  END IF;

  SELECT pg_catalog.count(*)
  INTO v_active_members
  FROM public.couple_members AS member
  WHERE member.couple_id = v_couple_id
    AND member.status = 'active';

  IF v_active_members >= 2 THEN
    RAISE EXCEPTION 'This couple already has two active members'
      USING ERRCODE = 'P0001';
  END IF;

  -- Reissuing an invite invalidates any previous pending token for the couple.
  UPDATE public.pairing_invitations
  SET status = 'revoked',
      revoked_at = pg_catalog.clock_timestamp()
  WHERE couple_id = v_couple_id
    AND status = 'pending';

  v_token := pg_catalog.encode(extensions.gen_random_bytes(32), 'hex');
  v_expires_at := pg_catalog.clock_timestamp() + p_expires_in;

  INSERT INTO public.pairing_invitations (
    couple_id,
    created_by,
    token_hash,
    expires_at
  )
  VALUES (
    v_couple_id,
    v_user_id,
    pg_catalog.encode(
      extensions.digest(pg_catalog.convert_to(v_token, 'UTF8'), 'sha256'),
      'hex'
    ),
    v_expires_at
  )
  RETURNING id INTO invitation_id;

  token := v_token;
  expires_at := v_expires_at;
  RETURN NEXT;
END;
$function$;

-- Accepting an invitation is serialized on the invitation and couple rows.
-- A token is single-use, expires, and cannot add a third active member.
CREATE OR REPLACE FUNCTION public.accept_pairing_invitation(p_token text)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_user_id uuid := auth.uid();
  v_invitation public.pairing_invitations%ROWTYPE;
  v_couple_status text;
  v_active_members integer;
  v_token_hash text;
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Authentication is required' USING ERRCODE = '28000';
  END IF;

  IF p_token IS NULL OR p_token !~ '^[0-9a-f]{64}$' THEN
    RAISE EXCEPTION 'Invitation is invalid or expired' USING ERRCODE = 'P0001';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM public.couple_members AS member
    WHERE member.user_id = v_user_id
      AND member.status = 'active'
  ) THEN
    RAISE EXCEPTION 'User already belongs to an active couple'
      USING ERRCODE = '23505';
  END IF;

  v_token_hash := pg_catalog.encode(
    extensions.digest(pg_catalog.convert_to(p_token, 'UTF8'), 'sha256'),
    'hex'
  );

  -- Read the target couple first, then lock in the same couple -> invitation
  -- order used by invitation creation/reissue to avoid lock-order deadlocks.
  SELECT invitation.*
  INTO v_invitation
  FROM public.pairing_invitations AS invitation
  WHERE invitation.token_hash = v_token_hash;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Invitation is invalid or expired' USING ERRCODE = 'P0001';
  END IF;

  SELECT couple.status
  INTO v_couple_status
  FROM public.couples AS couple
  WHERE couple.id = v_invitation.couple_id
  FOR UPDATE;

  IF v_couple_status IS DISTINCT FROM 'active' THEN
    RAISE EXCEPTION 'Invitation is invalid or expired' USING ERRCODE = 'P0001';
  END IF;

  SELECT invitation.*
  INTO v_invitation
  FROM public.pairing_invitations AS invitation
  WHERE invitation.id = v_invitation.id
  FOR UPDATE;

  IF NOT FOUND
     OR v_invitation.status <> 'pending'
     OR v_invitation.expires_at <= pg_catalog.clock_timestamp() THEN
    RAISE EXCEPTION 'Invitation is invalid or expired' USING ERRCODE = 'P0001';
  END IF;

  SELECT pg_catalog.count(*)
  INTO v_active_members
  FROM public.couple_members AS member
  WHERE member.couple_id = v_invitation.couple_id
    AND member.status = 'active';

  IF v_active_members >= 2 THEN
    RAISE EXCEPTION 'This couple already has two active members'
      USING ERRCODE = 'P0001';
  END IF;

  INSERT INTO public.couple_members (couple_id, user_id)
  VALUES (v_invitation.couple_id, v_user_id);

  UPDATE public.pairing_invitations
  SET status = 'accepted',
      accepted_by = v_user_id,
      accepted_at = pg_catalog.clock_timestamp()
  WHERE id = v_invitation.id;

  RETURN v_invitation.couple_id;
END;
$function$;

-- Only the creator can revoke a still-pending invitation for their active couple.
CREATE OR REPLACE FUNCTION public.revoke_pairing_invitation(p_invitation_id uuid)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_user_id uuid := auth.uid();
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Authentication is required' USING ERRCODE = '28000';
  END IF;

  UPDATE public.pairing_invitations AS invitation
  SET status = 'revoked',
      revoked_at = pg_catalog.clock_timestamp()
  WHERE invitation.id = p_invitation_id
    AND invitation.created_by = v_user_id
    AND invitation.status = 'pending'
    AND EXISTS (
      SELECT 1
      FROM public.couple_members AS member
      JOIN public.couples AS couple
        ON couple.id = member.couple_id
      WHERE member.couple_id = invitation.couple_id
        AND member.user_id = v_user_id
        AND member.status = 'active'
        AND couple.status = 'active'
    );

  RETURN FOUND;
END;
$function$;

-- RLS policies call this SECURITY DEFINER helper to avoid recursive
-- evaluation of couple_members policies when checking partner membership.
CREATE OR REPLACE FUNCTION private.is_active_couple_member(
  p_couple_id uuid,
  p_user_id uuid
)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
  SELECT EXISTS (
    SELECT 1
    FROM public.couple_members AS member
    JOIN public.couples AS couple
      ON couple.id = member.couple_id
    WHERE member.couple_id = p_couple_id
      AND member.user_id = p_user_id
      AND member.status = 'active'
      AND couple.status = 'active'
  );
$function$;

REVOKE ALL ON FUNCTION private.is_active_couple_member(uuid, uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION private.is_active_couple_member(uuid, uuid)
  TO authenticated, service_role;

-- RLS: profiles are visible to their owner and their current active partner.
ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.couples ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.couple_members ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.pairing_invitations ENABLE ROW LEVEL SECURITY;

CREATE POLICY profiles_select_self_or_active_partner
ON public.profiles
FOR SELECT
TO authenticated
USING (
  id = (SELECT auth.uid())
  OR EXISTS (
    SELECT 1
    FROM public.couple_members AS subject
    WHERE subject.user_id = profiles.id
      AND subject.status = 'active'
      AND private.is_active_couple_member(subject.couple_id, (SELECT auth.uid()))
  )
);

CREATE POLICY profiles_update_self
ON public.profiles
FOR UPDATE
TO authenticated
USING (id = (SELECT auth.uid()))
WITH CHECK (id = (SELECT auth.uid()));

-- Couple metadata is readable by current and former members. Access to feature
-- data belonging to archived couples is intentionally left to its own policy.
CREATE POLICY couples_select_members
ON public.couples
FOR SELECT
TO authenticated
USING (
  EXISTS (
    SELECT 1
    FROM public.couple_members AS member
    WHERE member.couple_id = couples.id
      AND member.user_id = (SELECT auth.uid())
  )
);

CREATE POLICY couple_members_select_self_or_active_couple
ON public.couple_members
FOR SELECT
TO authenticated
USING (
  user_id = (SELECT auth.uid())
  OR private.is_active_couple_member(couple_members.couple_id, (SELECT auth.uid()))
);

-- Invitations have no client table policies. All access is through narrow RPCs;
-- this prevents clients from reading token hashes or changing invitation state.

REVOKE ALL ON TABLE
  public.profiles,
  public.couples,
  public.couple_members,
  public.pairing_invitations
FROM anon, authenticated;

GRANT SELECT ON TABLE
  public.profiles,
  public.couples,
  public.couple_members
TO authenticated;

GRANT UPDATE (display_name, avatar_path)
ON TABLE public.profiles
TO authenticated;

GRANT ALL ON TABLE
  public.profiles,
  public.couples,
  public.couple_members,
  public.pairing_invitations
TO service_role;

REVOKE ALL ON FUNCTION private.enforce_couple_member_limit() FROM PUBLIC;
REVOKE ALL ON FUNCTION private.end_memberships_when_couple_archived() FROM PUBLIC;
REVOKE ALL ON FUNCTION private.handle_new_auth_user() FROM PUBLIC;

REVOKE ALL ON FUNCTION public.create_couple() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.create_pairing_invitation(interval) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.accept_pairing_invitation(text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.revoke_pairing_invitation(uuid) FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION public.create_couple() TO authenticated;
GRANT EXECUTE ON FUNCTION public.create_pairing_invitation(interval) TO authenticated;
GRANT EXECUTE ON FUNCTION public.accept_pairing_invitation(text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.revoke_pairing_invitation(uuid) TO authenticated;
