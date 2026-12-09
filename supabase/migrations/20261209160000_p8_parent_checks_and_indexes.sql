-- Phase 8, batch 2: parent checks worked out once per query + missing indexes.
-- APPLIED 2026-12-09 (owner gave standing approval for Phase 8). Live after: admin 39 ms, bursar 20, parent 71.
--
-- Before: the results rules (exam_scores, term_results, affective_traits) and
-- the parents' quiz rule called is_parent_of_student(student_id) and the fee
-- lock student_results_unlocked(student_id) once for EVERY row in the table
-- (13k+ exam scores), for every user, even staff.
-- After: the signed-in parent's children (and which of them have results
-- unlocked) are listed once per query, and each row is checked against that
-- short list. The matching and the fee check are exactly the existing ones:
--   my_children_ids()          = the students is_parent_of_student() accepts
--   my_unlocked_children_ids() = those for which student_results_unlocked() is true
--
-- Simulated on live data 2026-12-09 (rolled back): 7 rules changed; 418 checks
-- (admin, teacher, bursar, super admin, 7 parents incl. fee-locked ones x 38
-- tables) saw exactly the same rows. Time to read all tables:
-- parents ~2200 -> 30-53 ms, bursar 2212 -> 20, admin/teacher 890 -> 21,
-- super admin 300 -> 41.
--
-- No data is touched. New: 2 functions, 13 indexes. Changed: 7 rule expressions.

-- 1. Indexes on columns the app and the rules search by ------------------------
create index if not exists students_school_idx              on public.students (school_id);
create index if not exists students_parent_email_idx        on public.students (parent_email);
create index if not exists students_parent_email_lower_idx  on public.students (lower(parent_email));
create index if not exists students_class_idx               on public.students (class_id);
create index if not exists exam_scores_school_idx           on public.exam_scores (school_id);
create index if not exists attendance_school_date_idx       on public.attendance (school_id, date);
create index if not exists term_results_school_idx          on public.term_results (school_id);
create index if not exists transactions_student_idx         on public.transactions (student_id);
create index if not exists profiles_school_idx              on public.profiles (school_id);
create index if not exists alerts_school_created_idx        on public.alerts (school_id, created_at desc);
create index if not exists fee_structures_school_idx        on public.fee_structures (school_id);
create index if not exists staff_assignments_staff_idx      on public.staff_assignments (staff_id);
create index if not exists affective_traits_school_idx      on public.affective_traits (school_id);

-- 2. The signed-in parent's children, listed once ------------------------------
create or replace function public.my_children_ids()
 returns setof uuid
 language sql
 stable security definer
 set search_path to 'public'
as $function$
  select s.id from public.students s
   where s.parent_email is not null
     and lower(s.parent_email) = lower(coalesce(auth.jwt() ->> 'email', ''));
$function$;

create or replace function public.my_unlocked_children_ids()
 returns setof uuid
 language sql
 stable security definer
 set search_path to 'public'
as $function$
  select c.id from public.my_children_ids() as c(id)
   where public.student_results_unlocked(c.id);
$function$;

revoke all on function public.my_children_ids() from public, anon;
revoke all on function public.my_unlocked_children_ids() from public, anon;
grant execute on function public.my_children_ids() to authenticated, service_role;
grant execute on function public.my_unlocked_children_ids() to authenticated, service_role;

-- 3. Rules: per-row calls -> "is the row's child in my (unlocked) list" --------
--   is_parent_of_student(student_id)     -> (student_id IN (SELECT public.my_children_ids()))
--   student_results_unlocked(student_id) -> (student_id IN (SELECT public.my_unlocked_children_ids()))
-- Affects: exam_scores, term_results, affective_traits (2 rules each), quiz_attempts (1).
do $migrate$
declare
  pol record;
  nq text;
  nc text;
begin
  for pol in select tablename, policyname, qual, with_check from pg_policies
              where schemaname = 'public'
                and (coalesce(qual, '') || coalesce(with_check, '')) ~ '(is_parent_of_student|student_results_unlocked)\(' loop
    nq := regexp_replace(regexp_replace(pol.qual,
            '(?<![.\w])is_parent_of_student\(student_id\)', '(student_id IN (SELECT public.my_children_ids()))', 'g'),
            '(?<![.\w])student_results_unlocked\(student_id\)', '(student_id IN (SELECT public.my_unlocked_children_ids()))', 'g');
    nc := regexp_replace(regexp_replace(pol.with_check,
            '(?<![.\w])is_parent_of_student\(student_id\)', '(student_id IN (SELECT public.my_children_ids()))', 'g'),
            '(?<![.\w])student_results_unlocked\(student_id\)', '(student_id IN (SELECT public.my_unlocked_children_ids()))', 'g');
    if nq is distinct from pol.qual or nc is distinct from pol.with_check then
      execute format('alter policy %I on public.%I', pol.policyname, pol.tablename)
           || case when nq is not null then ' using (' || nq || ')' else '' end
           || case when nc is not null then ' with check (' || nc || ')' else '' end;
    end if;
  end loop;
end
$migrate$;

analyze public.students, public.exam_scores, public.attendance, public.term_results,
        public.transactions, public.profiles, public.alerts, public.fee_structures,
        public.staff_assignments, public.affective_traits;
