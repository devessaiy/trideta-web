-- PHASE 1 / 07: function permissions and search_path (L1)
-- APPLIED to live 2026-12-08 (migration 20261208150541) with owner approval. Permission settings only. No data changes.
-- Run after 03 (which removes two of the functions that had these issues).
--
-- 1. Signed-out callers (anon key) can call 19 internal functions. None of them
--    is needed before login. Revoke that; logged-in users and the server keep
--    exactly the access they have now (explicit grant, because today they get
--    it through PUBLIC).
-- 2. Three functions don't pin their search_path (security advisor warning).

begin;

do $$
declare
  fn text;
begin
  foreach fn in array array[
    -- trigger functions (fire automatically; nobody calls them directly)
    'public.alert_parents_on_holiday_change()',
    'public.credit_wallet_on_fee_overpayment()',
    'public.enforce_holiday_before_calendar_change()',
    'public.lesson_note_guard()',
    'public.notify_admins_of_bursar_payment()',
    'public.notify_dispatch_trigger()',
    'public.notify_on_curriculum_doc()',
    'public.notify_on_lesson_note()',
    'public.quiz_dispatch_trigger()',
    'public.quiz_notify_teacher()',
    'public.quiz_on_note_status()',
    'public.quiz_on_school_toggle()',
    'public.quiz_question_guard()',
    'public.resume_school_on_term_change()',
    'public.sync_auth_ban_with_suspension()',
    -- helpers used inside access rules (logged-in only)
    'public.auth_is_admin()',
    'public.can_self_register_profile(text, uuid)',
    'public.check_is_tenant_admin(uuid)',
    'public.teacher_has_assignment(uuid, text, text)',
    -- app functions that need a login anyway
    'public.execute_end_of_year_proceedings(uuid, text, text, jsonb, jsonb, jsonb, jsonb)',
    'public.purge_old_activity_logs()'
  ]
  loop
    execute format('revoke execute on function %s from public, anon', fn);
    execute format('grant execute on function %s to authenticated, service_role', fn);
  end loop;
end $$;

alter function public.execute_end_of_year_proceedings(uuid, text, text, jsonb, jsonb, jsonb, jsonb)
  set search_path = public;
alter function public.purge_old_activity_logs() set search_path = public;
alter function public.create_admin_profile(uuid, uuid, text, text, text) set search_path = public;

commit;

-- ============================================================================
-- ROLLBACK
-- ============================================================================
-- Re-grant to PUBLIC (restores today's state), for each function listed above:
--   grant execute on function <name> to public, anon;
-- and remove the pinned search_path:
--   alter function public.execute_end_of_year_proceedings(uuid, text, text, jsonb, jsonb, jsonb, jsonb) reset search_path;
--   alter function public.purge_old_activity_logs() reset search_path;
--   alter function public.create_admin_profile(uuid, uuid, text, text, text) reset search_path;
