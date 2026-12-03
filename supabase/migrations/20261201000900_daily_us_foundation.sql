-- Daily Us database foundation. The couple timezone defines the shared day.
CREATE TABLE public.daily_questions (
  id text PRIMARY KEY,
  category text NOT NULL,
  question_text text NOT NULL,
  is_active boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  CONSTRAINT daily_questions_id_check CHECK (id ~ '^[a-z0-9-]{3,32}$'),
  CONSTRAINT daily_questions_category_check CHECK (category IN (
    'Getting to Know You', 'Memories', 'Future Together',
    'Love & Appreciation', 'Just for Fun', 'Deep Conversations'
  )),
  CONSTRAINT daily_questions_text_check CHECK (pg_catalog.char_length(pg_catalog.btrim(question_text)) BETWEEN 1 AND 500)
);

INSERT INTO public.daily_questions (id, category, question_text) VALUES
('know-01','Getting to Know You','What is something small that can instantly make an ordinary day better for you?'),
('know-02','Getting to Know You','When do you feel most like yourself?'),
('know-03','Getting to Know You','What is one thing you wish people understood about you without having to explain it?'),
('know-04','Getting to Know You','What does a genuinely restful day look like to you?'),
('memory-01','Memories','Which little moment together do you find yourself replaying in your head?'),
('memory-02','Memories','What is a childhood memory that still makes you smile?'),
('memory-03','Memories','When did you last feel completely carefree?'),
('memory-04','Memories','What is one ordinary day with us that you would happily relive?'),
('future-01','Future Together','What is one simple tradition you would love for us to build together?'),
('future-02','Future Together','If we had an entirely free weekend together, how would you want to spend it?'),
('future-03','Future Together','What is a place you would love to discover with me someday?'),
('future-04','Future Together','What does a happy, ordinary life together look like in your imagination?'),
('love-01','Love & Appreciation','What is one thing I do that makes you feel cared for?'),
('love-02','Love & Appreciation','When have you felt especially understood by me?'),
('love-03','Love & Appreciation','What is something about us that you are quietly proud of?'),
('love-04','Love & Appreciation','What kind of affection means the most to you on a difficult day?'),
('fun-01','Just for Fun','If we opened a tiny café together, what would we call it?'),
('fun-02','Just for Fun','Which fictional world would you want us to visit for one day?'),
('fun-03','Just for Fun','What silly little competition do you think you could definitely beat me at?'),
('fun-04','Just for Fun','If our relationship had a theme song today, what would it be?'),
('deep-01','Deep Conversations','What has been taking up the most space in your mind lately?'),
('deep-02','Deep Conversations','What helps you feel safe enough to be completely honest?'),
('deep-03','Deep Conversations','What is something you are still learning to be gentle with yourself about?'),
('deep-04','Deep Conversations','When life feels overwhelming, what kind of support feels right to you?');

CREATE TABLE public.daily_prompts (
  id uuid PRIMARY KEY DEFAULT extensions.gen_random_uuid(),
  couple_id uuid NOT NULL REFERENCES public.couples(id) ON DELETE CASCADE,
  question_id text NOT NULL REFERENCES public.daily_questions(id) ON DELETE RESTRICT,
  local_date date NOT NULL,
  timezone text NOT NULL,
  question_text text NOT NULL,
  category text NOT NULL,
  cycle_number integer NOT NULL,
  assigned_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  UNIQUE (couple_id, local_date),
  UNIQUE (couple_id, cycle_number, question_id),
  CONSTRAINT daily_prompts_timezone_check CHECK (private.is_valid_timezone(timezone)),
  CONSTRAINT daily_prompts_cycle_check CHECK (cycle_number > 0)
);
CREATE INDEX daily_prompts_couple_history_idx ON public.daily_prompts(couple_id, local_date DESC);

CREATE TABLE public.daily_answers (
  id uuid PRIMARY KEY DEFAULT extensions.gen_random_uuid(),
  prompt_id uuid NOT NULL REFERENCES public.daily_prompts(id) ON DELETE CASCADE,
  couple_id uuid NOT NULL REFERENCES public.couples(id) ON DELETE CASCADE,
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT,
  answer_text text NOT NULL,
  submitted_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  updated_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  version integer NOT NULL DEFAULT 1,
  UNIQUE (prompt_id, user_id),
  CONSTRAINT daily_answers_text_check CHECK (pg_catalog.char_length(pg_catalog.btrim(answer_text)) BETWEEN 1 AND 2000),
  CONSTRAINT daily_answers_version_check CHECK (version >= 1)
);
CREATE INDEX daily_answers_couple_prompt_idx ON public.daily_answers(couple_id, prompt_id);

CREATE TABLE public.daily_prompt_skips (
  prompt_id uuid NOT NULL REFERENCES public.daily_prompts(id) ON DELETE CASCADE,
  couple_id uuid NOT NULL REFERENCES public.couples(id) ON DELETE CASCADE,
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT,
  skipped_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  PRIMARY KEY (prompt_id, user_id)
);

CREATE TABLE public.daily_reactions (
  prompt_id uuid NOT NULL REFERENCES public.daily_prompts(id) ON DELETE CASCADE,
  couple_id uuid NOT NULL REFERENCES public.couples(id) ON DELETE CASCADE,
  from_user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT,
  to_user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT,
  reaction text NOT NULL DEFAULT 'heart',
  created_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  PRIMARY KEY (prompt_id, from_user_id),
  CONSTRAINT daily_reactions_distinct_people CHECK (from_user_id <> to_user_id),
  CONSTRAINT daily_reactions_type_check CHECK (reaction = 'heart')
);

CREATE OR REPLACE FUNCTION private.daily_prompt_is_revealed(p_prompt_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
  SELECT pg_catalog.count(*) = 2
  FROM public.daily_answers AS answer
  WHERE answer.prompt_id = p_prompt_id;
$function$;

CREATE OR REPLACE FUNCTION private.assert_daily_answer_access()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_couple_id uuid;
  v_local_date date;
  v_timezone text;
BEGIN
  IF TG_OP = 'UPDATE' AND (
    NEW.id IS DISTINCT FROM OLD.id
    OR NEW.prompt_id IS DISTINCT FROM OLD.prompt_id
    OR NEW.couple_id IS DISTINCT FROM OLD.couple_id
    OR NEW.user_id IS DISTINCT FROM OLD.user_id
    OR NEW.submitted_at IS DISTINCT FROM OLD.submitted_at
  ) THEN
    RAISE EXCEPTION 'Daily Us answer identity is immutable' USING ERRCODE = '23514';
  END IF;
  IF NEW.user_id IS DISTINCT FROM auth.uid() THEN
    RAISE EXCEPTION 'You can only submit your own Daily Us answer' USING ERRCODE = '42501';
  END IF;
  SELECT prompt.couple_id, prompt.local_date, prompt.timezone
  INTO v_couple_id, v_local_date, v_timezone
  FROM public.daily_prompts AS prompt WHERE prompt.id = NEW.prompt_id;
  IF v_couple_id IS NULL OR NEW.couple_id IS DISTINCT FROM v_couple_id
     OR NOT private.is_current_user_active_couple_member(v_couple_id)
     OR v_local_date <> (pg_catalog.clock_timestamp() AT TIME ZONE v_timezone)::date THEN
    RAISE EXCEPTION 'Daily Us answers can only be changed for the active couple-day'
      USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END;
$function$;
CREATE TRIGGER daily_answers_assert_access
BEFORE INSERT OR UPDATE ON public.daily_answers
FOR EACH ROW EXECUTE FUNCTION private.assert_daily_answer_access();
CREATE TRIGGER daily_answers_set_updated_at_and_version
BEFORE UPDATE ON public.daily_answers
FOR EACH ROW EXECUTE FUNCTION private.set_updated_at_and_version();

CREATE OR REPLACE FUNCTION private.assert_daily_skip_access()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE v_couple_id uuid; v_day date; v_tz text;
BEGIN
  SELECT couple_id, local_date, timezone INTO v_couple_id, v_day, v_tz
  FROM public.daily_prompts WHERE id = NEW.prompt_id;
  IF NEW.user_id IS DISTINCT FROM auth.uid()
     OR NEW.couple_id IS DISTINCT FROM v_couple_id
     OR NOT private.is_current_user_active_couple_member(v_couple_id)
     OR v_day <> (pg_catalog.clock_timestamp() AT TIME ZONE v_tz)::date THEN
    RAISE EXCEPTION 'Only an active partner can skip their current prompt' USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END;
$function$;
CREATE TRIGGER daily_skips_assert_access
BEFORE INSERT OR UPDATE ON public.daily_prompt_skips
FOR EACH ROW EXECUTE FUNCTION private.assert_daily_skip_access();

CREATE OR REPLACE FUNCTION private.assert_daily_reaction_access()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE v_couple_id uuid; v_members integer; v_partner uuid;
BEGIN
  SELECT prompt.couple_id INTO v_couple_id
  FROM public.daily_prompts AS prompt WHERE prompt.id = NEW.prompt_id;
  SELECT pg_catalog.count(*)::integer INTO v_members
  FROM public.daily_answers AS answer WHERE answer.prompt_id = NEW.prompt_id;
  SELECT member.user_id INTO v_partner
  FROM public.couple_members AS member
  WHERE member.couple_id = v_couple_id AND member.status = 'active'
    AND member.user_id <> auth.uid();
  IF NEW.from_user_id IS DISTINCT FROM auth.uid()
     OR NEW.couple_id IS DISTINCT FROM v_couple_id
     OR NEW.to_user_id IS DISTINCT FROM v_partner
     OR v_members <> 2
     OR NOT private.is_current_user_active_couple_member(v_couple_id) THEN
    RAISE EXCEPTION 'Daily Us reactions require a revealed answer from your active partner'
      USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END;
$function$;
CREATE TRIGGER daily_reactions_assert_access
BEFORE INSERT OR UPDATE ON public.daily_reactions
FOR EACH ROW EXECUTE FUNCTION private.assert_daily_reaction_access();

CREATE OR REPLACE FUNCTION public.get_or_create_daily_prompt()
RETURNS SETOF public.daily_prompts
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_user uuid := auth.uid();
  v_couple uuid;
  v_timezone text;
  v_day date;
  v_cycle integer;
  v_question public.daily_questions%ROWTYPE;
  v_prompt public.daily_prompts%ROWTYPE;
BEGIN
  IF v_user IS NULL THEN RAISE EXCEPTION 'Authentication is required' USING ERRCODE = '28000'; END IF;
  SELECT member.couple_id INTO v_couple
  FROM public.couple_members member
  JOIN public.couples couple ON couple.id = member.couple_id
  WHERE member.user_id = v_user AND member.status = 'active' AND couple.status = 'active';
  IF v_couple IS NULL THEN RAISE EXCEPTION 'An active couple is required' USING ERRCODE = '42501'; END IF;

  SELECT couple.id INTO v_couple FROM public.couples couple
  WHERE couple.id = v_couple AND couple.status = 'active' FOR UPDATE;
  SELECT timezone INTO v_timezone FROM public.couple_settings WHERE couple_id = v_couple;
  IF v_timezone IS NULL THEN RAISE EXCEPTION 'Couple timezone is not configured' USING ERRCODE = '23514'; END IF;
  v_day := (pg_catalog.clock_timestamp() AT TIME ZONE v_timezone)::date;

  RETURN QUERY SELECT * FROM public.daily_prompts
    WHERE couple_id = v_couple AND local_date = v_day;
  IF FOUND THEN RETURN; END IF;

  SELECT COALESCE(pg_catalog.max(cycle_number), 1) INTO v_cycle
  FROM public.daily_prompts WHERE couple_id = v_couple;
  IF NOT EXISTS (
    SELECT 1 FROM public.daily_questions q
    WHERE q.is_active
      AND NOT EXISTS (
        SELECT 1 FROM public.daily_prompts p
        WHERE p.couple_id = v_couple AND p.cycle_number = v_cycle AND p.question_id = q.id
      )
  ) THEN
    v_cycle := v_cycle + 1;
  END IF;

  SELECT q.* INTO v_question
  FROM public.daily_questions q
  WHERE q.is_active
    AND NOT EXISTS (
      SELECT 1 FROM public.daily_prompts p
      WHERE p.couple_id = v_couple AND p.cycle_number = v_cycle AND p.question_id = q.id
    )
  ORDER BY pg_catalog.md5(v_couple::text || ':' || v_cycle::text || ':' || q.id)
  LIMIT 1;
  IF v_question.id IS NULL THEN RAISE EXCEPTION 'No active Daily Us questions are configured' USING ERRCODE = '23514'; END IF;

  INSERT INTO public.daily_prompts (
    couple_id, question_id, local_date, timezone, question_text, category, cycle_number
  ) VALUES (
    v_couple, v_question.id, v_day, v_timezone, v_question.question_text, v_question.category, v_cycle
  ) RETURNING * INTO v_prompt;
  RETURN NEXT v_prompt;
END;
$function$;

ALTER TABLE public.daily_questions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.daily_prompts ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.daily_answers ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.daily_prompt_skips ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.daily_reactions ENABLE ROW LEVEL SECURITY;

CREATE POLICY daily_questions_read_active ON public.daily_questions
FOR SELECT TO authenticated USING (is_active);
CREATE POLICY daily_prompts_read_members ON public.daily_prompts
FOR SELECT TO authenticated USING (
  private.is_current_user_active_couple_member(couple_id)
  OR private.is_current_or_former_couple_member(couple_id)
);
CREATE POLICY daily_answers_read_own_or_revealed ON public.daily_answers
FOR SELECT TO authenticated USING (
  user_id = (SELECT auth.uid())
  OR (
    private.daily_prompt_is_revealed(prompt_id)
    AND (
      private.is_current_user_active_couple_member(couple_id)
      OR private.is_current_or_former_couple_member(couple_id)
    )
  )
);
CREATE POLICY daily_answers_insert_owner ON public.daily_answers
FOR INSERT TO authenticated WITH CHECK (
  user_id = (SELECT auth.uid())
  AND private.is_current_user_active_couple_member(couple_id)
);
CREATE POLICY daily_answers_update_owner ON public.daily_answers
FOR UPDATE TO authenticated USING (
  user_id = (SELECT auth.uid())
  AND private.is_current_user_active_couple_member(couple_id)
) WITH CHECK (
  user_id = (SELECT auth.uid())
  AND private.is_current_user_active_couple_member(couple_id)
);
CREATE POLICY daily_skips_owner ON public.daily_prompt_skips
FOR ALL TO authenticated USING (
  user_id = (SELECT auth.uid())
  AND private.is_current_user_active_couple_member(couple_id)
) WITH CHECK (
  user_id = (SELECT auth.uid())
  AND private.is_current_user_active_couple_member(couple_id)
);
CREATE POLICY daily_reactions_read_members ON public.daily_reactions
FOR SELECT TO authenticated USING (
  private.is_current_user_active_couple_member(couple_id)
  OR private.is_current_or_former_couple_member(couple_id)
);
CREATE POLICY daily_reactions_insert_sender ON public.daily_reactions
FOR INSERT TO authenticated WITH CHECK (
  from_user_id = (SELECT auth.uid())
  AND private.is_current_user_active_couple_member(couple_id)
);

REVOKE ALL ON TABLE public.daily_questions, public.daily_prompts, public.daily_answers,
  public.daily_prompt_skips, public.daily_reactions FROM anon, authenticated;
GRANT SELECT ON public.daily_questions TO authenticated;
GRANT SELECT ON public.daily_prompts TO authenticated;
GRANT SELECT, INSERT, UPDATE ON public.daily_answers TO authenticated;
GRANT SELECT, INSERT, DELETE ON public.daily_prompt_skips TO authenticated;
GRANT SELECT, INSERT ON public.daily_reactions TO authenticated;
GRANT ALL ON public.daily_questions, public.daily_prompts, public.daily_answers,
  public.daily_prompt_skips, public.daily_reactions TO service_role;

REVOKE ALL ON FUNCTION private.daily_prompt_is_revealed(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION private.assert_daily_answer_access() FROM PUBLIC;
REVOKE ALL ON FUNCTION private.assert_daily_skip_access() FROM PUBLIC;
REVOKE ALL ON FUNCTION private.assert_daily_reaction_access() FROM PUBLIC;
REVOKE ALL ON FUNCTION public.get_or_create_daily_prompt() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.daily_prompt_is_revealed(uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION private.assert_daily_answer_access() TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION private.assert_daily_skip_access() TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION private.assert_daily_reaction_access() TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.get_or_create_daily_prompt() TO authenticated;
