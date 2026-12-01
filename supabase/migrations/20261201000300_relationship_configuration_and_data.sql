-- Priki relationship configuration and shared relationship data.
-- All shared rows are visible only while the couple is active. Archiving ends
-- memberships in migration 002, which immediately removes normal client access.

CREATE TABLE public.couple_settings (
  couple_id uuid PRIMARY KEY REFERENCES public.couples (id) ON DELETE CASCADE,
  timezone text NOT NULL DEFAULT 'UTC',
  created_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  updated_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  version integer NOT NULL DEFAULT 1,
  CONSTRAINT couple_settings_timezone_check CHECK (private.is_valid_timezone(timezone)),
  CONSTRAINT couple_settings_version_check CHECK (version >= 1)
);

CREATE TABLE public.member_preferences (
  couple_id uuid NOT NULL,
  user_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  date_format text NOT NULL DEFAULT 'DD MMM YYYY',
  clock_format text NOT NULL DEFAULT '12h',
  created_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  updated_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  version integer NOT NULL DEFAULT 1,
  PRIMARY KEY (couple_id, user_id),
  FOREIGN KEY (couple_id, user_id)
    REFERENCES public.couple_members (couple_id, user_id) ON DELETE CASCADE,
  CONSTRAINT member_preferences_date_format_check
    CHECK (date_format IN ('DD MMM YYYY', 'DD/MM/YYYY', 'MM/DD/YYYY', 'YYYY-MM-DD')),
  CONSTRAINT member_preferences_clock_format_check
    CHECK (clock_format IN ('12h', '24h')),
  CONSTRAINT member_preferences_version_check CHECK (version >= 1)
);

CREATE TABLE public.important_dates (
  id uuid PRIMARY KEY DEFAULT extensions.gen_random_uuid(),
  couple_id uuid NOT NULL REFERENCES public.couples (id) ON DELETE CASCADE,
  title text NOT NULL,
  date_value date NOT NULL,
  date_type text NOT NULL DEFAULT 'custom',
  notes text,
  created_by uuid NOT NULL DEFAULT auth.uid() REFERENCES auth.users (id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  updated_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  version integer NOT NULL DEFAULT 1,
  CONSTRAINT important_dates_title_check CHECK (pg_catalog.char_length(pg_catalog.btrim(title)) BETWEEN 1 AND 80),
  CONSTRAINT important_dates_type_check CHECK (date_type IN ('anniversary', 'birthday', 'custom')),
  CONSTRAINT important_dates_notes_check CHECK (notes IS NULL OR pg_catalog.char_length(notes) <= 1000),
  CONSTRAINT important_dates_version_check CHECK (version >= 1)
);

CREATE INDEX important_dates_couple_date_idx
  ON public.important_dates (couple_id, date_value);

CREATE TABLE public.meetings (
  id uuid PRIMARY KEY DEFAULT extensions.gen_random_uuid(),
  couple_id uuid NOT NULL REFERENCES public.couples (id) ON DELETE CASCADE,
  title text NOT NULL DEFAULT 'Our meeting',
  status text NOT NULL DEFAULT 'upcoming',
  starts_at timestamptz NOT NULL,
  ends_at timestamptz,
  location text,
  notes text,
  created_by uuid NOT NULL DEFAULT auth.uid() REFERENCES auth.users (id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  updated_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  version integer NOT NULL DEFAULT 1,
  CONSTRAINT meetings_title_check CHECK (pg_catalog.char_length(pg_catalog.btrim(title)) BETWEEN 1 AND 100),
  CONSTRAINT meetings_status_check CHECK (status IN ('upcoming', 'completed', 'cancelled')),
  CONSTRAINT meetings_time_order_check CHECK (ends_at IS NULL OR ends_at >= starts_at),
  CONSTRAINT meetings_location_check CHECK (location IS NULL OR pg_catalog.char_length(location) <= 200),
  CONSTRAINT meetings_notes_check CHECK (notes IS NULL OR pg_catalog.char_length(notes) <= 2000),
  CONSTRAINT meetings_version_check CHECK (version >= 1)
);

CREATE INDEX meetings_couple_start_idx
  ON public.meetings (couple_id, starts_at DESC);

CREATE TABLE public.member_moods (
  couple_id uuid NOT NULL,
  user_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  mood text NOT NULL,
  note text,
  recorded_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  updated_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  version integer NOT NULL DEFAULT 1,
  PRIMARY KEY (couple_id, user_id),
  FOREIGN KEY (couple_id, user_id)
    REFERENCES public.couple_members (couple_id, user_id) ON DELETE CASCADE,
  CONSTRAINT member_moods_mood_check
    CHECK (mood IN ('happy', 'loved', 'calm', 'okay', 'low', 'stressed', 'sad', 'angry', 'tired', 'miss_you')),
  CONSTRAINT member_moods_note_check CHECK (note IS NULL OR pg_catalog.char_length(note) <= 280),
  CONSTRAINT member_moods_version_check CHECK (version >= 1)
);

CREATE TABLE public.manual_milestones (
  id uuid PRIMARY KEY DEFAULT extensions.gen_random_uuid(),
  couple_id uuid NOT NULL REFERENCES public.couples (id) ON DELETE CASCADE,
  title text NOT NULL,
  milestone_date date NOT NULL,
  description text,
  created_by uuid NOT NULL DEFAULT auth.uid() REFERENCES auth.users (id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  updated_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  version integer NOT NULL DEFAULT 1,
  CONSTRAINT manual_milestones_title_check CHECK (pg_catalog.char_length(pg_catalog.btrim(title)) BETWEEN 1 AND 100),
  CONSTRAINT manual_milestones_description_check CHECK (description IS NULL OR pg_catalog.char_length(description) <= 1000),
  CONSTRAINT manual_milestones_version_check CHECK (version >= 1)
);

CREATE INDEX manual_milestones_couple_date_idx
  ON public.manual_milestones (couple_id, milestone_date DESC);

-- Couple creation always gets a shared timezone row.
CREATE OR REPLACE FUNCTION private.create_default_couple_settings()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
BEGIN
  INSERT INTO public.couple_settings (couple_id, timezone)
  VALUES (NEW.id, 'UTC')
  ON CONFLICT (couple_id) DO NOTHING;
  RETURN NEW;
END;
$function$;

CREATE TRIGGER couples_create_default_settings
AFTER INSERT ON public.couples
FOR EACH ROW EXECUTE FUNCTION private.create_default_couple_settings();

-- Couple-scoped rows must belong to a currently active couple. This trigger
-- protects writes made through trusted server code as well as client policies.
CREATE OR REPLACE FUNCTION private.assert_active_couple_write()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_couple_id uuid;
BEGIN
  v_couple_id := NEW.couple_id;
  IF auth.uid() IS NOT NULL
     AND NOT private.is_current_user_active_couple_member(v_couple_id) THEN
    RAISE EXCEPTION 'An active couple membership is required'
      USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END;
$function$;

CREATE TRIGGER couple_settings_require_active_member
BEFORE INSERT OR UPDATE ON public.couple_settings
FOR EACH ROW EXECUTE FUNCTION private.assert_active_couple_write();

CREATE TRIGGER important_dates_require_active_member
BEFORE INSERT OR UPDATE ON public.important_dates
FOR EACH ROW EXECUTE FUNCTION private.assert_active_couple_write();

CREATE TRIGGER meetings_require_active_member
BEFORE INSERT OR UPDATE ON public.meetings
FOR EACH ROW EXECUTE FUNCTION private.assert_active_couple_write();

CREATE TRIGGER manual_milestones_require_active_member
BEFORE INSERT OR UPDATE ON public.manual_milestones
FOR EACH ROW EXECUTE FUNCTION private.assert_active_couple_write();

-- Member-owned rows may only be written by their owner while still paired.
CREATE OR REPLACE FUNCTION private.assert_own_active_member_row()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
BEGIN
  IF auth.uid() IS NOT NULL
     AND (
       NEW.user_id IS DISTINCT FROM auth.uid()
       OR NOT private.is_current_user_active_couple_member(NEW.couple_id)
     ) THEN
    RAISE EXCEPTION 'You can only update your own data in an active couple'
      USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END;
$function$;

CREATE TRIGGER member_preferences_require_owner
BEFORE INSERT OR UPDATE ON public.member_preferences
FOR EACH ROW EXECUTE FUNCTION private.assert_own_active_member_row();

CREATE TRIGGER member_moods_require_owner
BEFORE INSERT OR UPDATE ON public.member_moods
FOR EACH ROW EXECUTE FUNCTION private.assert_own_active_member_row();

-- Mutable records maintain updated_at and a server-controlled version counter.
CREATE TRIGGER couple_settings_set_updated_at_and_version
BEFORE UPDATE ON public.couple_settings
FOR EACH ROW EXECUTE FUNCTION private.set_updated_at_and_version();

CREATE TRIGGER member_preferences_set_updated_at_and_version
BEFORE UPDATE ON public.member_preferences
FOR EACH ROW EXECUTE FUNCTION private.set_updated_at_and_version();

CREATE TRIGGER important_dates_set_updated_at_and_version
BEFORE UPDATE ON public.important_dates
FOR EACH ROW EXECUTE FUNCTION private.set_updated_at_and_version();

CREATE TRIGGER meetings_set_updated_at_and_version
BEFORE UPDATE ON public.meetings
FOR EACH ROW EXECUTE FUNCTION private.set_updated_at_and_version();

CREATE TRIGGER member_moods_set_updated_at_and_version
BEFORE UPDATE ON public.member_moods
FOR EACH ROW EXECUTE FUNCTION private.set_updated_at_and_version();

CREATE TRIGGER manual_milestones_set_updated_at_and_version
BEFORE UPDATE ON public.manual_milestones
FOR EACH ROW EXECUTE FUNCTION private.set_updated_at_and_version();

ALTER TABLE public.couple_settings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.member_preferences ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.important_dates ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.meetings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.member_moods ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.manual_milestones ENABLE ROW LEVEL SECURITY;

-- Shared configuration and relationship records are accessible to both
-- active partners. Archiving ends memberships and therefore removes access.
CREATE POLICY couple_settings_active_members
ON public.couple_settings FOR SELECT TO authenticated
USING (private.is_current_user_active_couple_member(couple_id));
CREATE POLICY couple_settings_active_members_insert
ON public.couple_settings FOR INSERT TO authenticated
WITH CHECK (private.is_current_user_active_couple_member(couple_id));
CREATE POLICY couple_settings_active_members_update
ON public.couple_settings FOR UPDATE TO authenticated
USING (private.is_current_user_active_couple_member(couple_id))
WITH CHECK (private.is_current_user_active_couple_member(couple_id));

CREATE POLICY member_preferences_owner
ON public.member_preferences FOR ALL TO authenticated
USING (user_id = (SELECT auth.uid()) AND private.is_current_user_active_couple_member(couple_id))
WITH CHECK (user_id = (SELECT auth.uid()) AND private.is_current_user_active_couple_member(couple_id));

CREATE POLICY important_dates_active_members
ON public.important_dates FOR SELECT TO authenticated
USING (private.is_current_user_active_couple_member(couple_id));
CREATE POLICY important_dates_active_members_insert
ON public.important_dates FOR INSERT TO authenticated
WITH CHECK (
  private.is_current_user_active_couple_member(couple_id)
  AND created_by = (SELECT auth.uid())
);
CREATE POLICY important_dates_active_members_update
ON public.important_dates FOR UPDATE TO authenticated
USING (private.is_current_user_active_couple_member(couple_id))
WITH CHECK (private.is_current_user_active_couple_member(couple_id));
CREATE POLICY important_dates_active_members_delete
ON public.important_dates FOR DELETE TO authenticated
USING (private.is_current_user_active_couple_member(couple_id));

CREATE POLICY meetings_active_members
ON public.meetings FOR SELECT TO authenticated
USING (private.is_current_user_active_couple_member(couple_id));
CREATE POLICY meetings_active_members_insert
ON public.meetings FOR INSERT TO authenticated
WITH CHECK (
  private.is_current_user_active_couple_member(couple_id)
  AND created_by = (SELECT auth.uid())
);
CREATE POLICY meetings_active_members_update
ON public.meetings FOR UPDATE TO authenticated
USING (private.is_current_user_active_couple_member(couple_id))
WITH CHECK (private.is_current_user_active_couple_member(couple_id));
CREATE POLICY meetings_active_members_delete
ON public.meetings FOR DELETE TO authenticated
USING (private.is_current_user_active_couple_member(couple_id));

CREATE POLICY member_moods_select_active_couple
ON public.member_moods FOR SELECT TO authenticated
USING (private.is_current_user_active_couple_member(couple_id));
CREATE POLICY member_moods_owner_write
ON public.member_moods FOR ALL TO authenticated
USING (
  user_id = (SELECT auth.uid())
  AND private.is_current_user_active_couple_member(couple_id)
)
WITH CHECK (
  user_id = (SELECT auth.uid())
  AND private.is_current_user_active_couple_member(couple_id)
);

CREATE POLICY manual_milestones_active_members
ON public.manual_milestones FOR SELECT TO authenticated
USING (private.is_current_user_active_couple_member(couple_id));
CREATE POLICY manual_milestones_active_members_insert
ON public.manual_milestones FOR INSERT TO authenticated
WITH CHECK (
  private.is_current_user_active_couple_member(couple_id)
  AND created_by = (SELECT auth.uid())
);
CREATE POLICY manual_milestones_active_members_update
ON public.manual_milestones FOR UPDATE TO authenticated
USING (private.is_current_user_active_couple_member(couple_id))
WITH CHECK (private.is_current_user_active_couple_member(couple_id));
CREATE POLICY manual_milestones_active_members_delete
ON public.manual_milestones FOR DELETE TO authenticated
USING (private.is_current_user_active_couple_member(couple_id));

REVOKE ALL ON TABLE
  public.couple_settings,
  public.member_preferences,
  public.important_dates,
  public.meetings,
  public.member_moods,
  public.manual_milestones
FROM anon, authenticated;

GRANT SELECT, INSERT, UPDATE ON TABLE public.couple_settings TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE
  public.member_preferences,
  public.important_dates,
  public.meetings,
  public.member_moods,
  public.manual_milestones
TO authenticated;

GRANT ALL ON TABLE
  public.couple_settings,
  public.member_preferences,
  public.important_dates,
  public.meetings,
  public.member_moods,
  public.manual_milestones
TO service_role;

REVOKE ALL ON FUNCTION private.create_default_couple_settings() FROM PUBLIC;
REVOKE ALL ON FUNCTION private.assert_active_couple_write() FROM PUBLIC;
REVOKE ALL ON FUNCTION private.assert_own_active_member_row() FROM PUBLIC;

GRANT EXECUTE ON FUNCTION private.create_default_couple_settings() TO service_role;
GRANT EXECUTE ON FUNCTION private.assert_active_couple_write() TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION private.assert_own_active_member_row() TO authenticated, service_role;
