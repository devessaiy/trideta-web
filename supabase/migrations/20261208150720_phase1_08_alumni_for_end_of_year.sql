-- PHASE 1 / 08: let End of Year record graduates (new finding H3)
-- APPLIED to live 2026-12-08 (migration 20261208150720) with owner approval. Adds two access rules. No data changes.
--
-- End of Year (execute_end_of_year_proceedings) runs with the admin's own
-- permissions and inserts each graduating student into `alumni`. That table
-- has row-level security switched on but NO rules, so the insert is refused
-- and the WHOLE End of Year is rolled back for any school that has graduates.
-- Evidence: `alumni` has 0 rows and no student has ever been marked
-- "Graduating". Schools will hit this at the end of the 2026/2027 session.
--
-- After: a school Admin can add and read their own school's alumni records.
-- Nobody else gains access. (Alumni accounts are a later phase.)

begin;

create policy "Admins add their school's alumni" on public.alumni
  as permissive for insert to authenticated
  with check (public.check_is_tenant_admin(school_id));

create policy "Admins view their school's alumni" on public.alumni
  as permissive for select to authenticated
  using (public.check_is_tenant_admin(school_id) or public.is_super_admin());

commit;

-- ROLLBACK
-- drop policy "Admins add their school's alumni" on public.alumni;
-- drop policy "Admins view their school's alumni" on public.alumni;
