-- PHASE 2 / 05: results integrity (R1, R2, R3, R4, R5, R7) and premium
-- APPLIED to live 2026-12-08 (migration 20261208164344). 43 past class-terms locked; 13,437 scores unchanged.
-- result methods (P1). Owner approved all Phase 2 fixes on 2026-12-08.
--
--  * Premium switches per plan (subscription_tiers.features). Premium and
--    Enterprise get: result_methods, report_designs, id_card_designs. The
--    database refuses premium choices for other plans (not only the app).
--  * A school's result method (schools.result_method). Empty = the standard
--    method (Attendance 5 + Assignment 10 + Mid-Term 25 + Exam 60), exactly as
--    today. Premium schools may choose e.g. 1st CA + 2nd CA + Exam, with their
--    own maximum marks (they must add up to 100). The parts map onto the
--    existing score columns, so nothing is migrated.
--  * Score checks (R4): every part between 0 and its maximum for the school's
--    method. The total, grade and remark are worked out by the database
--    (A >= 75, B >= 65, C >= 50, D >= 40, E >= 35, else F), so they always
--    agree with the parts. Checked first: all 13,437 live rows already pass.
--  * Publishing (R3, R2, R7): publish_class_results works out totals,
--    averages and positions in the database from the saved scores (never a
--    phone's old copy), ranks by AVERAGE (owner decision D1), saves them and
--    locks the class for that term. Only the school admin may publish.
--  * Publish lock (R1, R5, owner decision D2): once a class's results for a
--    term are published, nobody using the app can add, change or delete that
--    term's scores or affective-domain ratings for that class, or change the
--    published totals and positions. The Trideta team can still correct
--    genuine errors from the SQL editor.
--  * Past terms already published (43 class-terms) are locked now. The 5
--    classes published in the current term stay open until the admin
--    publishes them again (their teachers may still be entering scores).
-- No score, trait or result row is changed.

-- 1. Premium switches per plan -------------------------------------------------
alter table public.subscription_tiers
  add column if not exists features jsonb not null default '{}'::jsonb;
update public.subscription_tiers
   set features = '{"result_methods": true, "report_designs": true, "id_card_designs": true}'::jsonb
 where tier in ('tier_3', 'tier_4');

create or replace function public.school_has_feature(p_school_id uuid, p_feature text)
returns boolean language sql stable security definer set search_path to 'public' as $$
  select coalesce((
    select (t.features ->> p_feature)::boolean
      from public.schools s
      join public.subscription_tiers t on t.tier = s.subscription_tier
     where s.id = p_school_id), false);
$$;
revoke execute on function public.school_has_feature(uuid, text) from public, anon;
grant execute on function public.school_has_feature(uuid, text) to authenticated, service_role;

-- 2. The school's choices --------------------------------------------------------
alter table public.schools
  add column if not exists result_method jsonb,
  add column if not exists report_designs jsonb,
  add column if not exists id_card_design text;

create or replace function public.standard_result_parts()
returns jsonb language sql immutable set search_path to 'public' as $$
  select '[{"key": "ca_attendance", "label": "Attendance", "max": 5},
           {"key": "ca_assignment", "label": "Assignment", "max": 10},
           {"key": "ca_midterm",    "label": "Mid-Term",   "max": 25},
           {"key": "exam_score",    "label": "Exam",       "max": 60}]'::jsonb;
$$;

-- The parts a school's scores are made of (standard when none chosen).
create or replace function public.school_result_parts(p_school_id uuid)
returns jsonb language sql stable security definer set search_path to 'public' as $$
  select coalesce((select s.result_method -> 'parts' from public.schools s where s.id = p_school_id),
                  public.standard_result_parts());
$$;
revoke execute on function public.standard_result_parts() from public, anon;
revoke execute on function public.school_result_parts(uuid) from public, anon;
grant execute on function public.standard_result_parts() to authenticated, service_role;
grant execute on function public.school_result_parts(uuid) to authenticated, service_role;

create or replace function public.valid_result_method(p jsonb)
returns boolean language plpgsql immutable set search_path to 'public' as $$
declare
  v_part jsonb; v_keys text[] := '{}'; v_sum numeric := 0;
begin
  if p is null then return true; end if;
  if jsonb_typeof(p) <> 'object' or jsonb_typeof(p -> 'parts') <> 'array'
     or jsonb_array_length(p -> 'parts') not between 1 and 4 then
    return false;
  end if;
  for v_part in select * from jsonb_array_elements(p -> 'parts') loop
    if (v_part ->> 'key') not in ('ca_attendance', 'ca_assignment', 'ca_midterm', 'exam_score')
       or (v_part ->> 'key') = any(v_keys)
       or coalesce(length(trim(v_part ->> 'label')), 0) not between 1 and 20
       or jsonb_typeof(v_part -> 'max') <> 'number'
       or (v_part ->> 'max')::numeric <= 0 then
      return false;
    end if;
    v_keys := v_keys || (v_part ->> 'key');
    v_sum := v_sum + (v_part ->> 'max')::numeric;
  end loop;
  return v_sum = 100;
end;
$$;

create or replace function public.guard_school_premium_choices()
returns trigger language plpgsql security definer set search_path to 'public' as $$
begin
  if not public.valid_result_method(new.result_method) then
    raise exception 'The result method is not valid: give 1 to 4 parts with names and maximum marks that add up to 100.';
  end if;
  if new.report_designs is not null and jsonb_typeof(new.report_designs) <> 'object' then
    raise exception 'The report sheet designs are not valid.';
  end if;

  -- The Trideta team (SQL editor, super admin) may set anything.
  if auth.uid() is null or public.is_super_admin() then
    return new;
  end if;

  if new.result_method is not null
     and new.result_method is distinct from old.result_method
     and not public.school_has_feature(new.id, 'result_methods') then
    raise exception 'PREMIUM_REQUIRED: Custom result calculation is available on the Premium and Enterprise plans.';
  end if;
  if coalesce(new.report_designs, '{}'::jsonb) <> '{}'::jsonb
     and new.report_designs is distinct from old.report_designs
     and not public.school_has_feature(new.id, 'report_designs') then
    raise exception 'PREMIUM_REQUIRED: Report sheet designs are available on the Premium and Enterprise plans.';
  end if;
  if coalesce(new.id_card_design, 'classic') <> 'classic'
     and new.id_card_design is distinct from old.id_card_design
     and not public.school_has_feature(new.id, 'id_card_designs') then
    raise exception 'PREMIUM_REQUIRED: ID card designs are available on the Premium and Enterprise plans.';
  end if;
  return new;
end;
$$;
revoke execute on function public.guard_school_premium_choices() from public, anon, authenticated;

create trigger trg_guard_school_premium_choices
  before update of result_method, report_designs, id_card_design on public.schools
  for each row execute function public.guard_school_premium_choices();

-- 3. Published class-terms -------------------------------------------------------
create table public.result_publications (
  school_id        uuid not null references public.schools(id),
  class_id         uuid not null,
  academic_session text not null,
  term             text not null,
  class_level      text,
  published_at     timestamptz not null default now(),
  published_by     uuid,
  students         int,
  primary key (school_id, class_id, academic_session, term)
);
alter table public.result_publications enable row level security;
revoke all on public.result_publications from anon, authenticated;
grant select on public.result_publications to authenticated;
grant all on public.result_publications to service_role;
create policy "School staff see their published results" on public.result_publications
  as permissive for select to authenticated
  using (school_id = public.get_my_school_id() or public.is_super_admin());

create or replace function public.results_locked(p_school_id uuid, p_class_id uuid, p_session text, p_term text)
returns boolean language sql stable security definer set search_path to 'public' as $$
  select exists (select 1 from public.result_publications r
                  where r.school_id = p_school_id and r.class_id = p_class_id
                    and r.academic_session = p_session and r.term = p_term);
$$;
revoke execute on function public.results_locked(uuid, uuid, text, text) from public, anon;
grant execute on function public.results_locked(uuid, uuid, text, text) to authenticated, service_role;

-- Lock existing published past terms (R5). Current-term ones stay open.
insert into public.result_publications (school_id, class_id, academic_session, term, class_level, published_at, students)
select t.school_id, t.class_id, t.academic_session, t.term, max(t.class_level), max(t.updated_at), count(*)
  from public.term_results t
  join public.schools s on s.id = t.school_id
 where t.class_id is not null
   and (t.academic_session, t.term) is distinct from (s.current_session, s.current_term)
 group by t.school_id, t.class_id, t.academic_session, t.term
on conflict do nothing;

-- 4. Scores: checks, worked-out total and grade, and the lock -------------------
create or replace function public.guard_exam_scores()
returns trigger language plpgsql security definer set search_path to 'public' as $$
declare
  v_parts jsonb;
  v_col text;
  v_val numeric;
  v_max numeric;
  v_total numeric;
begin
  if tg_op in ('UPDATE', 'DELETE') and auth.uid() is not null
     and public.results_locked(old.school_id, old.class_id, old.academic_session, old.term) then
    raise exception 'RESULTS_PUBLISHED: These results have been published and can no longer be changed. Contact Trideta IT Support if a published score is wrong.';
  end if;
  if tg_op = 'DELETE' then
    return old;
  end if;
  if auth.uid() is not null
     and public.results_locked(new.school_id, new.class_id, new.academic_session, new.term) then
    raise exception 'RESULTS_PUBLISHED: These results have been published and can no longer be changed. Contact Trideta IT Support if a published score is wrong.';
  end if;

  v_parts := public.school_result_parts(new.school_id);
  foreach v_col in array array['ca_attendance', 'ca_assignment', 'ca_midterm', 'exam_score'] loop
    v_val := coalesce((to_jsonb(new) ->> v_col)::numeric, 0);
    select coalesce(max((p ->> 'max')::numeric), 0) into v_max
      from jsonb_array_elements(v_parts) p where p ->> 'key' = v_col;
    if v_max = 0 and v_val <> 0 then
      raise exception 'SCORE_OUT_OF_RANGE: % is not part of this school''s result method, so it must be left empty.',
        case v_col when 'ca_attendance' then 'Attendance' when 'ca_assignment' then 'Assignment'
                   when 'ca_midterm' then 'Mid-Term' else 'Exam' end;
    end if;
    if v_val < 0 or v_val > v_max then
      raise exception 'SCORE_OUT_OF_RANGE: % must be between 0 and %.',
        coalesce((select p ->> 'label' from jsonb_array_elements(v_parts) p where p ->> 'key' = v_col), v_col),
        v_max;
    end if;
  end loop;

  v_total := coalesce(new.ca_attendance, 0) + coalesce(new.ca_assignment, 0)
           + coalesce(new.ca_midterm, 0) + coalesce(new.exam_score, 0);
  new.total_score := v_total;
  new.grade := case when v_total >= 75 then 'A' when v_total >= 65 then 'B'
                    when v_total >= 50 then 'C' when v_total >= 40 then 'D'
                    when v_total >= 35 then 'E' else 'F' end;
  new.remark := case when v_total >= 75 then 'Excellent' when v_total >= 65 then 'Very Good'
                     when v_total >= 50 then 'Credit' when v_total >= 40 then 'Pass'
                     when v_total >= 35 then 'Poor' else 'Fail' end;
  return new;
end;
$$;
revoke execute on function public.guard_exam_scores() from public, anon, authenticated;

create trigger trg_guard_exam_scores
  before insert or update or delete on public.exam_scores
  for each row execute function public.guard_exam_scores();

-- 5. Affective domain: the lock ---------------------------------------------------
create or replace function public.guard_affective_traits()
returns trigger language plpgsql security definer set search_path to 'public' as $$
begin
  if auth.uid() is null then
    return coalesce(new, old);
  end if;
  if tg_op in ('UPDATE', 'DELETE')
     and public.results_locked(old.school_id, old.class_id, old.academic_session, old.term) then
    raise exception 'RESULTS_PUBLISHED: These results have been published and can no longer be changed. Contact Trideta IT Support if a published rating is wrong.';
  end if;
  if tg_op in ('INSERT', 'UPDATE')
     and public.results_locked(new.school_id, new.class_id, new.academic_session, new.term) then
    raise exception 'RESULTS_PUBLISHED: These results have been published and can no longer be changed. Contact Trideta IT Support if a published rating is wrong.';
  end if;
  return coalesce(new, old);
end;
$$;
revoke execute on function public.guard_affective_traits() from public, anon, authenticated;

create trigger trg_guard_affective_traits
  before insert or update or delete on public.affective_traits
  for each row execute function public.guard_affective_traits();

-- 6. Published results: locked too; older app versions that publish directly
--    also lock the class, so the rule holds whichever app version is used.
create or replace function public.guard_term_results()
returns trigger language plpgsql security definer set search_path to 'public' as $$
begin
  if auth.uid() is null or coalesce(current_setting('trideta.publishing', true), '') = 'on' then
    return coalesce(new, old);
  end if;
  if tg_op = 'DELETE' then
    if public.results_locked(old.school_id, old.class_id, old.academic_session, old.term) then
      raise exception 'RESULTS_PUBLISHED: These results have been published and can no longer be changed.';
    end if;
    return old;
  end if;
  if tg_op = 'UPDATE'
     and public.results_locked(old.school_id, old.class_id, old.academic_session, old.term)
     and (new.total_score, new.average_score, new.position, new.position_suffix, new.class_id,
          new.academic_session, new.term, new.student_id)
         is distinct from
         (old.total_score, old.average_score, old.position, old.position_suffix, old.class_id,
          old.academic_session, old.term, old.student_id) then
    raise exception 'RESULTS_PUBLISHED: These results have been published and can no longer be changed.';
  end if;
  if tg_op = 'INSERT'
     and public.results_locked(new.school_id, new.class_id, new.academic_session, new.term) then
    raise exception 'RESULTS_PUBLISHED: These results have been published and can no longer be changed.';
  end if;
  return new;
end;
$$;
revoke execute on function public.guard_term_results() from public, anon, authenticated;

create trigger trg_guard_term_results
  before insert or update or delete on public.term_results
  for each row execute function public.guard_term_results();

create or replace function public.lock_on_direct_publish()
returns trigger language plpgsql security definer set search_path to 'public' as $$
begin
  if auth.uid() is null or coalesce(current_setting('trideta.publishing', true), '') = 'on'
     or new.position is null or new.class_id is null then
    return null;
  end if;
  insert into public.result_publications (school_id, class_id, academic_session, term, class_level, published_by)
  values (new.school_id, new.class_id, new.academic_session, new.term, new.class_level, auth.uid())
  on conflict do nothing;
  return null;
end;
$$;
revoke execute on function public.lock_on_direct_publish() from public, anon, authenticated;

create trigger trg_lock_on_direct_publish
  after insert or update of position on public.term_results
  for each row execute function public.lock_on_direct_publish();

-- 7. Publish a class's results for a term ----------------------------------------
create or replace function public.publish_class_results(
  p_school_id uuid, p_class_id uuid, p_session text, p_term text)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_class text;
  v_count int;
begin
  -- Runs with owner rights (it records the lock), so it checks access itself:
  -- the school's own admin, with an active subscription (as the table rules).
  if auth.uid() is not null
     and not (public.check_is_tenant_admin(p_school_id) or public.is_super_admin()) then
    raise exception 'Only the school admin can publish results.';
  end if;
  if auth.uid() is not null and not public.is_super_admin()
     and not public.school_can_write(p_school_id) then
    raise exception 'Your school subscription is not active, so results cannot be published.';
  end if;

  select name into v_class from public.classes where id = p_class_id and school_id = p_school_id;
  if not found then
    raise exception 'Class not found.';
  end if;

  -- One publish at a time per class and term.
  perform pg_advisory_xact_lock(hashtextextended(p_school_id::text || p_class_id::text || p_session || p_term, 0));

  if public.results_locked(p_school_id, p_class_id, p_session, p_term) then
    return jsonb_build_object('status', 'already_published');
  end if;

  perform set_config('trideta.publishing', 'on', true);

  -- Students in the class now, and anyone with scores in it for this term
  -- (students who left or were deleted are not ranked).
  with roster as (
    select s.id
      from public.students s
     where s.school_id = p_school_id and s.class_id = p_class_id
       and s.deleted_at is null and s.exited_at is null
    union
    select e.student_id
      from public.exam_scores e
      join public.students s on s.id = e.student_id
     where e.school_id = p_school_id and e.class_id = p_class_id
       and e.academic_session = p_session and e.term = p_term
       and s.deleted_at is null and s.exited_at is null
  ), totals as (
    select r.id as student_id,
           coalesce(sum(e.total_score), 0) as total,
           count(e.id) as subjects
      from roster r
      left join public.exam_scores e
        on e.student_id = r.id and e.school_id = p_school_id and e.class_id = p_class_id
       and e.academic_session = p_session and e.term = p_term
     group by r.id
  ), ranked as (
    select t.student_id, t.total,
           case when t.subjects > 0 then round(t.total / t.subjects, 2) else 0 end as average,
           rank() over (order by case when t.subjects > 0 then round(t.total / t.subjects, 2) else 0 end desc) as pos
      from totals t
  )
  insert into public.term_results
    (school_id, student_id, academic_session, term, class_id, class_level,
     total_score, average_score, position, position_suffix, updated_at)
  select p_school_id, r.student_id, p_session, p_term, p_class_id, v_class,
         r.total, r.average, r.pos,
         case when r.pos % 100 between 11 and 13 then 'th'
              when r.pos % 10 = 1 then 'st'
              when r.pos % 10 = 2 then 'nd'
              when r.pos % 10 = 3 then 'rd'
              else 'th' end,
         now()
    from ranked r
  on conflict (student_id, academic_session, term) do update
     set class_id = excluded.class_id,
         class_level = excluded.class_level,
         total_score = excluded.total_score,
         average_score = excluded.average_score,
         position = excluded.position,
         position_suffix = excluded.position_suffix,
         updated_at = excluded.updated_at
   -- never move a result that another class has already published
   where term_results.class_id = excluded.class_id
      or not public.results_locked(term_results.school_id, term_results.class_id,
                                   term_results.academic_session, term_results.term);
  get diagnostics v_count = row_count;

  insert into public.result_publications
    (school_id, class_id, academic_session, term, class_level, published_by, students)
  values (p_school_id, p_class_id, p_session, p_term, v_class, auth.uid(), v_count);

  perform set_config('trideta.publishing', '', true);

  return jsonb_build_object('status', 'published', 'students', v_count);
end;
$function$;
revoke execute on function public.publish_class_results(uuid, uuid, text, text) from public, anon;
grant execute on function public.publish_class_results(uuid, uuid, text, text) to authenticated, service_role;
