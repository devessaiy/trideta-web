-- APPLIED to live 2026-12-08 (owner approved). Simulated first: an owing parent sees no scores, results or remarks and cannot probe other children; a parent who owes nothing, and staff, see everything; paying unlocks at once; an admin reading 8,154 scores took 6 ms. At apply time 621 of 1,086 students with results owed something.
-- G4: a parent sees their ward's results (scores, term results, behaviour and
-- remarks) only while nothing is owed. "Owed" is the single balance from
-- phase2_03 (past arrears + this term, after any credit), for the school's
-- current session and term; less than one naira counts as paid.
-- School staff, the Trideta team and the SQL editor are not affected.
-- No data is changed.

-- 1. Is the ward's fee clear? (also used by the app to show the lock)
-- Answers only for the child's own parent (anyone else gets false), so it
-- can't be used to probe other families' balances.
create or replace function public.student_results_unlocked(p_student_id uuid)
returns boolean language sql stable security definer set search_path to 'public' as $$
  select public.is_parent_of_student(p_student_id) and coalesce((
    select b.total_owed < 1
      from public.students s
      join public.schools sc on sc.id = s.school_id
      cross join lateral public.student_term_balances(
        s.school_id, coalesce(sc.current_session, ''), coalesce(sc.current_term, '1st Term'), s.id) b
     where s.id = p_student_id
  ), false);
$$;
-- Read rules run as the signed-in user, so they need to be able to call it.
revoke execute on function public.student_results_unlocked(uuid) from public, anon;
grant execute on function public.student_results_unlocked(uuid) to authenticated;

-- What the app asks: may I see this child's results, and if not, how much is owed?
-- Only the child's parent or the school's staff get an answer.
create or replace function public.my_child_results_access(p_student_id uuid)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $$
declare
  v_school uuid;
  v_owed numeric;
begin
  select s.school_id into v_school from public.students s where s.id = p_student_id;
  if v_school is null
     or not (public.is_parent_of_student(p_student_id)
             or coalesce(v_school = public.get_my_school_id(), false)
             or public.is_super_admin()) then
    raise exception 'You can only check your own child.';
  end if;
  select b.total_owed into v_owed
    from public.schools sc
    cross join lateral public.student_term_balances(
      sc.id, coalesce(sc.current_session, ''), coalesce(sc.current_term, '1st Term'), p_student_id) b
   where sc.id = v_school;
  return jsonb_build_object(
    'unlocked', coalesce(v_owed, 0) < 1,
    'total_owed', coalesce(v_owed, 0));
end;
$$;
revoke execute on function public.my_child_results_access(uuid) from public, anon;
grant execute on function public.my_child_results_access(uuid) to authenticated;

-- 2. "Position x of N" for a report sheet: how many were ranked with this
-- student. Parents can't count the class themselves (they only see their own
-- children), so this answers it.
create or replace function public.class_ranked_count(p_student_id uuid, p_session text, p_term text)
returns integer language plpgsql stable security definer set search_path to 'public' as $$
declare
  r public.term_results;
begin
  select * into r from public.term_results
   where student_id = p_student_id and academic_session = p_session and term = p_term
   limit 1;
  if r.id is null then return 0; end if;
  -- coalesce: for a parent "my school" is null, and null must mean no.
  if not (public.is_super_admin()
          or coalesce(r.school_id = public.get_my_school_id(), false)
          or public.student_results_unlocked(p_student_id)) then
    return 0;
  end if;
  return (select count(*) from public.term_results t
           where t.school_id = r.school_id
             and t.academic_session = p_session and t.term = p_term
             and (t.class_id = r.class_id
                  or (r.class_id is null and t.class_id is null and t.class_level = r.class_level)));
end;
$$;
revoke execute on function public.class_ranked_count(uuid, text, text) from public, anon;
grant execute on function public.class_ranked_count(uuid, text, text) to authenticated;

-- 3. The lock. Restrictive: it narrows the existing read rules, it adds no access.
create policy "Parents see results only when fees are paid" on public.exam_scores
  as restrictive for select to authenticated
  using ((select public.is_super_admin())
         or school_id = (select public.get_my_school_id())
         or public.student_results_unlocked(student_id));

create policy "Parents see results only when fees are paid" on public.term_results
  as restrictive for select to authenticated
  using ((select public.is_super_admin())
         or school_id = (select public.get_my_school_id())
         or public.student_results_unlocked(student_id));

create policy "Parents see results only when fees are paid" on public.affective_traits
  as restrictive for select to authenticated
  using ((select public.is_super_admin())
         or school_id = (select public.get_my_school_id())
         or public.student_results_unlocked(student_id));
