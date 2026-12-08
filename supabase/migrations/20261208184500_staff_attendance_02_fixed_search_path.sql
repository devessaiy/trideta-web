-- APPLIED to live 2026-12-08 (owner approved). Clears the two "mutable search_path"
-- warnings from staff_attendance_01. Neither function reads a table, so nothing
-- changes in behaviour.
alter function public.school_local_now() set search_path to 'public';
alter function public.staff_attendance_roles() set search_path to 'public';
