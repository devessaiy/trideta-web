-- Phase 7 follow-up: quiz results are read by the school's admin, the teacher
-- who wrote the lesson note, and Trideta's owner (same people who can read the
-- note itself). Before this, any staff member of the school could read them.
-- APPLIED 2026-12-09 with owner approval (simulated first, rolled back):
--   parent 1, other parent 0, note's teacher 1, other teacher 0, admin 1,
--   other school's admin 0, super admin 1.
-- The parents' rule ("Parents read their children's quiz attempts") is unchanged.

drop policy if exists "School staff read quiz attempts" on public.quiz_attempts;
create policy "Admin and the note's teacher read quiz attempts" on public.quiz_attempts
  for select to authenticated
  using (
    public.check_is_tenant_admin(school_id)
    or exists (select 1 from public.lesson_notes n
                where n.id = quiz_attempts.lesson_note_id
                  and n.teacher_id = (select auth.uid()))
    or (select public.is_super_admin())
  );
