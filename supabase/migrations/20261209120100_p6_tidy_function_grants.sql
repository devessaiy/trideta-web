-- Phase 6 tidy-up (applied 2026-12-08): guests can't call helper functions
-- they never need. Triggers still fire (checked): EXECUTE is only checked
-- when a trigger is created, not when it fires.
revoke execute on function public.guard_school_verification() from public, anon, authenticated;
revoke execute on function public.touch_public_rows() from public, anon, authenticated;
revoke execute on function public.is_school_member(uuid) from public, anon;
grant execute on function public.is_school_member(uuid) to authenticated;
revoke execute on function public.school_is_verified(uuid) from public, anon;
grant execute on function public.school_is_verified(uuid) to authenticated, service_role;
