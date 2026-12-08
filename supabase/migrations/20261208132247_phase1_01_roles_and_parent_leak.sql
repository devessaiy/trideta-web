-- PHASE 1 / 01: role helper, parent leak (C3), teachers reading finance (C4)
-- APPLIED to live 2026-12-08 (migration 20261208132247) with owner approval. Policy and function changes only. No data changes.
--
-- What changes for people:
--   * The 9 parents whose profile carries a school_id stop being treated as
--     staff. They keep seeing their own children (separate parent policies).
--   * Teachers stop seeing fee payments (transactions) and fee structures.
--   * Bursars stop seeing attendance (not used by any bursar screen).
--   * Only Admin and Teacher can record or change attendance (parents could).
-- Admin, Bursar and Parent screens that work today keep working.

begin;

-- 1. my_role(): the caller's role in lower case, or null. Used by policies below.
create or replace function public.my_role()
returns text
language sql
stable
security definer
set search_path to 'public'
as $$
  select lower(trim(role)) from public.profiles where id = auth.uid();
$$;
revoke execute on function public.my_role() from public, anon;
grant execute on function public.my_role() to authenticated, service_role;

-- 2. get_my_school_id(): staff only. Parents get null, so every
--    "school member" policy built on it stops matching parents (C3).
--    Same signature; now also STABLE (faster: evaluated once per statement).
create or replace function public.get_my_school_id()
returns uuid
language sql
stable
security definer
set search_path to 'public'
as $$
  select school_id from public.profiles
  where id = auth.uid()
    and lower(trim(role)) in ('admin', 'teacher', 'bursar', 'finance', 'principal');
$$;
revoke execute on function public.get_my_school_id() from public, anon;
grant execute on function public.get_my_school_id() to authenticated, service_role;

-- auth_user_school_id() is an older copy of the same thing; same fix.
create or replace function public.auth_user_school_id()
returns uuid
language sql
stable
security definer
set search_path to 'public'
as $$
  select school_id from public.profiles
  where id = auth.uid()
    and lower(trim(role)) in ('admin', 'teacher', 'bursar', 'finance', 'principal');
$$;
revoke execute on function public.auth_user_school_id() from public, anon;
grant execute on function public.auth_user_school_id() to authenticated, service_role;

-- 3. Transactions and fee structures: Admin and Bursar only (C4).
drop policy "School members can view transactions" on public.transactions;
create policy "Admin and bursar view transactions" on public.transactions
  as permissive for select to authenticated
  using (school_id = public.get_my_school_id()
         and public.my_role() in ('admin', 'bursar', 'finance'));

drop policy "School members can view fee structures" on public.fee_structures;
create policy "Admin and bursar view fee structures" on public.fee_structures
  as permissive for select to authenticated
  using (school_id = public.get_my_school_id()
         and public.my_role() in ('admin', 'bursar', 'finance'));

-- 4. Attendance: Admin and Teacher of the school (was: anyone whose profile
--    has the school_id, including those 9 parents and bursars).
drop policy "Staff can view attendance in their school"   on public.attendance;
drop policy "Staff can insert attendance in their school" on public.attendance;
drop policy "Staff can update attendance in their school" on public.attendance;
drop policy "Staff can delete attendance in their school" on public.attendance;

create policy "Admin and teachers view attendance" on public.attendance
  as permissive for select to authenticated
  using (school_id = public.get_my_school_id() and public.my_role() in ('admin', 'teacher'));
create policy "Admin and teachers record attendance" on public.attendance
  as permissive for insert to authenticated
  with check (school_id = public.get_my_school_id() and public.my_role() in ('admin', 'teacher'));
create policy "Admin and teachers update attendance" on public.attendance
  as permissive for update to authenticated
  using (school_id = public.get_my_school_id() and public.my_role() in ('admin', 'teacher'))
  with check (school_id = public.get_my_school_id() and public.my_role() in ('admin', 'teacher'));
create policy "Admin and teachers delete attendance" on public.attendance
  as permissive for delete to authenticated
  using (school_id = public.get_my_school_id() and public.my_role() in ('admin', 'teacher'));
-- ("Parents can view their children's attendance" is unchanged.)

-- 5. Staff assignments: two identical read policies that also matched parents.
drop policy "Staff view assignments"  on public.staff_assignments;
drop policy "View school assignments" on public.staff_assignments;
create policy "Staff view assignments" on public.staff_assignments
  as permissive for select to authenticated
  using (school_id = public.get_my_school_id());

commit;

-- ============================================================================
-- ROLLBACK (restores the exact live definitions from 2026-12-08)
-- ============================================================================
-- begin;
-- drop policy "Admin and bursar view transactions" on public.transactions;
-- create policy "School members can view transactions" on public.transactions as permissive for select to authenticated using ((school_id = get_my_school_id()));
-- drop policy "Admin and bursar view fee structures" on public.fee_structures;
-- create policy "School members can view fee structures" on public.fee_structures as permissive for select to authenticated using ((school_id = get_my_school_id()));
-- drop policy "Admin and teachers view attendance" on public.attendance;
-- drop policy "Admin and teachers record attendance" on public.attendance;
-- drop policy "Admin and teachers update attendance" on public.attendance;
-- drop policy "Admin and teachers delete attendance" on public.attendance;
-- create policy "Staff can delete attendance in their school" on public.attendance as permissive for delete to public using ((school_id IN ( SELECT profiles.school_id FROM profiles WHERE (profiles.id = auth.uid()))));
-- create policy "Staff can insert attendance in their school" on public.attendance as permissive for insert to public with check ((school_id IN ( SELECT profiles.school_id FROM profiles WHERE (profiles.id = auth.uid()))));
-- create policy "Staff can update attendance in their school" on public.attendance as permissive for update to public using ((school_id IN ( SELECT profiles.school_id FROM profiles WHERE (profiles.id = auth.uid()))));
-- create policy "Staff can view attendance in their school" on public.attendance as permissive for select to public using ((school_id IN ( SELECT profiles.school_id FROM profiles WHERE (profiles.id = auth.uid()))));
-- drop policy "Staff view assignments" on public.staff_assignments;
-- create policy "Staff view assignments" on public.staff_assignments as permissive for select to public using ((school_id IN ( SELECT profiles.school_id FROM profiles WHERE (profiles.id = auth.uid()))));
-- create policy "View school assignments" on public.staff_assignments as permissive for select to public using ((school_id IN ( SELECT profiles.school_id FROM profiles WHERE (profiles.id = auth.uid()))));
-- create or replace function public.get_my_school_id() returns uuid language sql security definer set search_path to 'public' as $$ SELECT school_id FROM profiles WHERE id = auth.uid(); $$;
-- create or replace function public.auth_user_school_id() returns uuid language sql security definer set search_path to 'public' as $$ SELECT school_id FROM profiles WHERE id = auth.uid(); $$;
-- grant execute on function public.get_my_school_id() to public, anon;
-- grant execute on function public.auth_user_school_id() to public, anon;
-- drop function public.my_role();
-- commit;
