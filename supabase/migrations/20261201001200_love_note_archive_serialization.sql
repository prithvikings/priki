-- Serialize every client-side Love Note mutation against couple archival.
-- The couple row is the lifecycle mutex shared with archive_couple() and
-- deliver_love_note(). A deadlock under opposing row-lock order aborts one
-- transaction; PostgreSQL therefore cannot commit an archive while leaving a
-- concurrently-created or concurrently-rescheduled eligible note behind.

CREATE OR REPLACE FUNCTION private.lock_active_couple_for_love_note()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_status text;
BEGIN
  SELECT couple.status
  INTO v_status
  FROM public.couples AS couple
  WHERE couple.id = NEW.couple_id
  FOR UPDATE;

  IF v_status IS DISTINCT FROM 'active' THEN
    RAISE EXCEPTION 'Love Notes can only be created or changed while the couple is active'
      USING ERRCODE = '42501';
  END IF;

  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS love_notes_00_lock_active_couple ON public.love_notes;
CREATE TRIGGER love_notes_00_lock_active_couple
BEFORE INSERT OR UPDATE ON public.love_notes
FOR EACH ROW EXECUTE FUNCTION private.lock_active_couple_for_love_note();

REVOKE ALL ON FUNCTION private.lock_active_couple_for_love_note() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.lock_active_couple_for_love_note() TO authenticated, service_role;
