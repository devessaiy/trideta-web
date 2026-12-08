-- Phase 7: students take the AI quiz in the parent app ("Switch to child").
-- APPLIED 2026-12-09 with owner approval (simulated first, rolled back).
--
-- No student logins: every attempt is tied to students.id and to the parent
-- who was signed in. Parents never read quiz_questions directly (that would
-- show the answers); they go through three functions:
--   quiz_list_for_student(student)       - quizzes for the child's class
--   quiz_start(student, note)            - questions WITHOUT answers
--   quiz_submit(student, note, answers)  - marked on the server, saved
-- Questions per lesson note follow the school's tier (10 / 25 / 50).
--
-- Existing data: only subscription_tiers gets a new column (values set
-- below). Nothing else existing changes.

-- 1. Questions per note, by tier --------------------------------------------
alter table public.subscription_tiers
  add column if not exists max_quiz_questions integer not null default 10
  check (max_quiz_questions between 5 and 50);

update public.subscription_tiers
   set max_quiz_questions = case tier
         when 'tier_2' then 25
         when 'tier_3' then 50
         when 'tier_4' then 50
         else 10 end;

-- 2. Attempts -----------------------------------------------------------------
create table if not exists public.quiz_attempts (
  id             uuid primary key default gen_random_uuid(),
  school_id      uuid not null references public.schools(id) on delete cascade,
  student_id     uuid not null references public.students(id) on delete cascade,
  lesson_note_id uuid not null references public.lesson_notes(id) on delete cascade,
  taken_by       uuid references auth.users(id) on delete set null,
  answers        jsonb not null default '{}'::jsonb,
  score          integer not null check (score >= 0),
  total          integer not null check (total > 0 and score <= total),
  created_at     timestamptz not null default now()
);
create index if not exists quiz_attempts_student_idx
  on public.quiz_attempts (student_id, lesson_note_id, created_at desc);
create index if not exists quiz_attempts_school_idx
  on public.quiz_attempts (school_id, created_at desc);
create index if not exists quiz_attempts_note_idx
  on public.quiz_attempts (lesson_note_id);
alter table public.quiz_attempts enable row level security;

-- Read only. Rows are written by quiz_submit alone.
drop policy if exists "Parents read their children's quiz attempts" on public.quiz_attempts;
create policy "Parents read their children's quiz attempts" on public.quiz_attempts
  for select to authenticated
  using (public.is_parent_of_student(student_id));

drop policy if exists "School staff read quiz attempts" on public.quiz_attempts;
create policy "School staff read quiz attempts" on public.quiz_attempts
  for select to authenticated
  using (school_id = (select public.get_my_school_id()) or (select public.is_super_admin()));

revoke all on public.quiz_attempts from anon;
revoke insert, update, delete, truncate on public.quiz_attempts from authenticated;
grant select on public.quiz_attempts to authenticated;

-- 3. Shared check: may the signed-in parent quiz this child? -----------------
-- Returns the child's school and class name, or raises.
create or replace function public.quiz_child_context(p_student_id uuid,
  out o_school_id uuid, out o_class_name text)
 language plpgsql
 stable security definer
 set search_path to 'public'
as $function$
begin
  if not public.is_parent_of_student(p_student_id) then
    raise exception 'Not allowed' using errcode = '42501';
  end if;
  select s.school_id, coalesce(c.name, s.class_level)
    into o_school_id, o_class_name
    from public.students s
    left join public.classes c on c.id = s.class_id
    join public.schools sc on sc.id = s.school_id
   where s.id = p_student_id
     and s.deleted_at is null
     and sc.ai_quiz_enabled
     and coalesce(sc.subscription_status, 'active') <> 'terminated';
  if o_school_id is null then
    raise exception 'Quizzes are not available for this child' using errcode = 'P0001';
  end if;
end;
$function$;
revoke all on function public.quiz_child_context(uuid) from public, anon, authenticated;

-- 4. List ------------------------------------------------------------------------
create or replace function public.quiz_list_for_student(p_student_id uuid)
 returns table (lesson_note_id uuid, subject_name text, topic text, week_no integer,
                term text, session text, question_count integer,
                attempts integer, best_score integer, best_total integer,
                last_taken timestamptz)
 language plpgsql
 stable security definer
 set search_path to 'public'
as $function$
declare
  v_school uuid;
  v_class text;
begin
  select o_school_id, o_class_name into v_school, v_class
    from public.quiz_child_context(p_student_id);
  return query
    select n.id, n.subject_name, n.topic, n.week_no, n.term, n.session,
           q.cnt::integer,
           coalesce(a.cnt, 0)::integer, a.best_score, a.best_total, a.last_taken
      from public.lesson_notes n
      join lateral (select count(*) cnt from public.quiz_questions qq
                     where qq.lesson_note_id = n.id and qq.status = 'active') q on q.cnt > 0
      left join lateral (
        select count(*) cnt,
               (array_agg(x.score order by x.score::numeric / x.total desc, x.created_at desc))[1] best_score,
               (array_agg(x.total order by x.score::numeric / x.total desc, x.created_at desc))[1] best_total,
               max(x.created_at) last_taken
          from public.quiz_attempts x
         where x.student_id = p_student_id and x.lesson_note_id = n.id) a on true
     where n.school_id = v_school
       and n.class_name = v_class
       and n.status = 'approved'
       and n.deleted_at is null
     order by n.session desc, n.term desc, n.week_no desc nulls last, n.subject_name
     limit 200;
end;
$function$;

-- 5. Start: the questions, without answers --------------------------------------
create or replace function public.quiz_start(p_student_id uuid, p_lesson_note_id uuid)
 returns jsonb
 language plpgsql
 stable security definer
 set search_path to 'public'
as $function$
declare
  v_school uuid;
  v_class text;
  v_out jsonb;
begin
  select o_school_id, o_class_name into v_school, v_class
    from public.quiz_child_context(p_student_id);
  if not exists (select 1 from public.lesson_notes n
                  where n.id = p_lesson_note_id and n.school_id = v_school
                    and n.class_name = v_class and n.status = 'approved'
                    and n.deleted_at is null) then
    raise exception 'This quiz is not available' using errcode = 'P0001';
  end if;
  select coalesce(jsonb_agg(jsonb_build_object('id', q.id, 'question', q.question, 'options', q.options)
                            order by q.created_at, q.id), '[]'::jsonb)
    into v_out
    from public.quiz_questions q
   where q.lesson_note_id = p_lesson_note_id and q.status = 'active';
  return v_out;
end;
$function$;

-- 6. Submit: marked here, saved, answers shown after ------------------------------
-- p_answers: {"<question id>": <chosen option index>, ...}; unanswered = wrong.
create or replace function public.quiz_submit(p_student_id uuid, p_lesson_note_id uuid, p_answers jsonb)
 returns jsonb
 language plpgsql
 volatile security definer
 set search_path to 'public'
as $function$
declare
  v_school uuid;
  v_class text;
  v_total integer := 0;
  v_score integer := 0;
  v_results jsonb := '[]'::jsonb;
  v_clean jsonb := '{}'::jsonb;
  r record;
  v_choice integer;
begin
  select o_school_id, o_class_name into v_school, v_class
    from public.quiz_child_context(p_student_id);
  if not exists (select 1 from public.lesson_notes n
                  where n.id = p_lesson_note_id and n.school_id = v_school
                    and n.class_name = v_class and n.status = 'approved'
                    and n.deleted_at is null) then
    raise exception 'This quiz is not available' using errcode = 'P0001';
  end if;
  if p_answers is null or jsonb_typeof(p_answers) <> 'object' then
    raise exception 'Answers are missing' using errcode = '22023';
  end if;
  -- At most 20 tries per child per quiz per day.
  if (select count(*) from public.quiz_attempts a
       where a.student_id = p_student_id and a.lesson_note_id = p_lesson_note_id
         and a.created_at > now() - interval '1 day') >= 20 then
    raise exception 'Too many tries today. Please try again tomorrow.' using errcode = 'P0001';
  end if;

  for r in select q.id, q.correct_index, q.explanation
             from public.quiz_questions q
            where q.lesson_note_id = p_lesson_note_id and q.status = 'active'
            order by q.created_at, q.id loop
    v_total := v_total + 1;
    v_choice := case when jsonb_typeof(p_answers -> r.id::text) = 'number'
                     then (p_answers ->> r.id::text)::numeric::integer end;
    if v_choice is not null then
      v_clean := v_clean || jsonb_build_object(r.id::text, v_choice);
    end if;
    if v_choice is not distinct from r.correct_index then
      v_score := v_score + 1;
    end if;
    v_results := v_results || jsonb_build_array(jsonb_build_object(
      'id', r.id, 'chosen', v_choice, 'correct_index', r.correct_index,
      'explanation', r.explanation));
  end loop;

  if v_total = 0 then
    raise exception 'This quiz has no questions yet' using errcode = 'P0001';
  end if;

  insert into public.quiz_attempts (school_id, student_id, lesson_note_id, taken_by, answers, score, total)
  values (v_school, p_student_id, p_lesson_note_id, auth.uid(), v_clean, v_score, v_total);

  return jsonb_build_object('score', v_score, 'total', v_total, 'results', v_results);
end;
$function$;

revoke all on function public.quiz_list_for_student(uuid) from public, anon;
revoke all on function public.quiz_start(uuid, uuid) from public, anon;
revoke all on function public.quiz_submit(uuid, uuid, jsonb) from public, anon;
grant execute on function public.quiz_list_for_student(uuid) to authenticated;
grant execute on function public.quiz_start(uuid, uuid) to authenticated;
grant execute on function public.quiz_submit(uuid, uuid, jsonb) to authenticated;
