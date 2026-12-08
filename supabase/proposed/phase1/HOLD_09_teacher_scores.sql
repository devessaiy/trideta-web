-- PHASE 1 / 09: teachers write scores only for their own classes (C7)
-- ON HOLD. Do not apply yet. Applying this today would block real work.
--
-- Rule it would enforce: a teacher may write a score (and affective traits)
-- only for a class where they are the class teacher, or for a subject they
-- are assigned to in that class. Admin is unchanged.
--
-- Why on hold (live data, 2026-12-08): of 1,433 score rows last saved by
-- teachers, 97 rows from 6 teachers would have been refused, including saves
-- this week (2026/2027 1st Term). They are specialist teachers (AL QURAN,
-- AL ARABIA, AL AZKAR, AT TAUHID, AL HURUF) entering scores in classes they
-- aren't assigned to, plus assignment names typed differently from the class
-- name ("NUSURY 2E", "NURSERY2D"). 100 of 112 assignments use typed names,
-- not links to the class.
--
-- Before this can go live:
--   1. The app's assignment screen must save the class link (class_id), and
--      existing typed assignments must be matched to real classes.
--   2. Each school must add subject assignments for specialist teachers.
--   3. Re-run the check below until it returns 0 for the current term.
--
-- Check (read-only):
--   select count(*) from exam_scores e join profiles p on p.id = e.last_edited_by
--    where lower(trim(p.role)) = 'teacher'
--      and not public.teacher_can_write_scores_for(e.last_edited_by, e.school_id, e.class_id, e.class_level, e.subject_name);

create or replace function public.teacher_can_write_scores_for(
  p_staff uuid, p_school uuid, p_class_id uuid, p_class_name text, p_subject text)
returns boolean
language sql
stable
security definer
set search_path to 'public'
as $$
  select exists (
    select 1
      from public.staff_assignments sa
      left join public.classes c on c.id = p_class_id
     where sa.staff_id = p_staff
       and sa.school_id = p_school
       and (sa.class_id = p_class_id
            or lower(trim(sa.class_assigned)) in (lower(trim(p_class_name)), lower(trim(c.name))))
       and (sa.subject_assigned is null
            or lower(trim(sa.subject_assigned)) = lower(trim(p_subject)))
  );
$$;
revoke execute on function public.teacher_can_write_scores_for(uuid, uuid, uuid, text, text) from public, anon;
grant execute on function public.teacher_can_write_scores_for(uuid, uuid, uuid, text, text) to authenticated;

-- Restrictive rules (on top of the existing ones), teachers only:
create policy "Teachers score only their classes" on public.exam_scores
  as restrictive for insert to authenticated
  with check (public.my_role() <> 'teacher'
              or public.teacher_can_write_scores_for(auth.uid(), school_id, class_id, class_level, subject_name));
create policy "Teachers update only their classes" on public.exam_scores
  as restrictive for update to authenticated
  using (public.my_role() <> 'teacher'
         or public.teacher_can_write_scores_for(auth.uid(), school_id, class_id, class_level, subject_name))
  with check (public.my_role() <> 'teacher'
              or public.teacher_can_write_scores_for(auth.uid(), school_id, class_id, class_level, subject_name));
create policy "Teachers delete only their classes" on public.exam_scores
  as restrictive for delete to authenticated
  using (public.my_role() <> 'teacher'
         or public.teacher_can_write_scores_for(auth.uid(), school_id, class_id, class_level, subject_name));
