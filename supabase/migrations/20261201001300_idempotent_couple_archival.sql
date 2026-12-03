-- Make archive retries idempotent for either retained former member.
CREATE OR REPLACE FUNCTION public.archive_couple(p_couple_id uuid)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_user_id uuid := auth.uid();
  v_status text;
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Authentication is required' USING ERRCODE = '28000';
  END IF;

  SELECT couple.status
  INTO v_status
  FROM public.couples AS couple
  WHERE couple.id = p_couple_id
    AND EXISTS (
      SELECT 1 FROM public.couple_members AS member
      WHERE member.couple_id = couple.id
        AND member.user_id = v_user_id
    )
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'A couple membership is required' USING ERRCODE = '42501';
  END IF;

  IF v_status = 'archived' THEN
    RETURN false;
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.couple_members AS member
    WHERE member.couple_id = p_couple_id
      AND member.user_id = v_user_id
      AND member.status = 'active'
  ) THEN
    RAISE EXCEPTION 'An active couple membership is required' USING ERRCODE = '42501';
  END IF;

  PERFORM pg_catalog.set_config('priki.internal_archive', 'on', true);
  UPDATE public.love_notes
  SET status = 'cancelled'
  WHERE couple_id = p_couple_id
    AND status IN ('scheduled', 'sent');
  PERFORM pg_catalog.set_config('priki.internal_archive', 'off', true);

  UPDATE public.couples
  SET status = 'archived',
      archived_at = pg_catalog.clock_timestamp()
  WHERE id = p_couple_id AND status = 'active';

  RETURN FOUND;
END;
$function$;

REVOKE ALL ON FUNCTION public.archive_couple(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.archive_couple(uuid) TO authenticated;
