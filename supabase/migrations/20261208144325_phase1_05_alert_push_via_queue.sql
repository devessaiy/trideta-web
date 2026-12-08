-- PHASE 1 / 05: alert push notifications through the notification queue (C10)
-- APPLIED to live 2026-12-08 (migration 20261208144325) with owner approval. Replaces one trigger. No data changes.
--
-- Today: a new or deleted alert makes the database call the
-- `send-push-notifications` edge function with the PUBLIC anon key. Because
-- that function trusts whatever it is sent, anyone who has the app's public
-- key can call it directly and push any text to every parent of any school.
--
-- After: the alert trigger puts one message per parent into
-- notification_outbox (the same queue already used for payment, lesson-note
-- and holiday notices). The existing `notify-users` function delivers it.
-- The title and text come from the saved alert row, so nobody can inject text.
-- Parents get the same notice as today ("School Alert" / "Alert Removed").
-- Two audience fixes: an alert about one student goes only to that parent,
-- and staff-only alerts (teacher_alert) are no longer pushed to parents.
--
-- Step 2 (done 2026-12-08, function version 7): replace
-- `send-push-notifications` with a version that refuses every request, so the
-- public door is closed. Verified: it now answers HTTP 410.

begin;

create or replace function public.notify_parents_on_alert()
returns trigger
language plpgsql
security definer
set search_path to 'public', 'auth'
as $$
declare
  v_alert public.alerts;
  v_parents uuid[];
  v_title text;
  v_body text;
  v_queued int;
begin
  if tg_op = 'DELETE' then
    v_alert := old;
    v_title := 'Alert Removed 🗑️';
    v_body  := 'A previous school notice has been removed.';
  else
    v_alert := new;
    v_title := coalesce(nullif(trim(new.title), ''), 'School Alert 🔔');
    v_body  := coalesce(nullif(trim(new.message), ''), 'You have a new message from the school.');
  end if;

  -- Staff-only notices are not for parents. The old function pushed them to
  -- parents anyway (the parent app never shows them).
  if v_alert.type = 'teacher_alert' then
    return null;
  end if;

  -- Same audience as before: parents of active students in that school,
  -- matched by the parent email on the student record. One change: an alert
  -- about ONE student (student_id set) now goes only to that student's
  -- parent, instead of to every parent in the school.
  select array_agg(distinct p.id) into v_parents
    from public.students s
    join auth.users u on lower(u.email) = lower(s.parent_email)
    join public.profiles p on p.id = u.id and trim(lower(p.role)) = 'parent'
   where s.school_id = v_alert.school_id
     and s.parent_email is not null
     and coalesce(s.is_active, true)
     and (v_alert.student_id is null or s.id = v_alert.student_id);

  v_queued := public.queue_notification(
    v_parents,
    v_title,
    v_body,
    jsonb_build_object('type', 'alert', 'id', v_alert.id, 'event', lower(tg_op)),
    'alert-' || v_alert.id::text || '-' || lower(tg_op)
  );

  -- Inserting into the queue already starts one delivery run (up to 200
  -- messages). For bigger schools, start one more run per extra 200 so every
  -- parent gets it at once instead of waiting for the 5-minute job. Runs
  -- share the queue safely (claim_notifications uses SKIP LOCKED).
  for i in 2 .. ceil(coalesce(v_queued, 0) / 200.0)::int loop
    perform public.notify_dispatch();
  end loop;

  return null;
end;
$$;
revoke execute on function public.notify_parents_on_alert() from public, anon, authenticated;

drop trigger notify_on_new_alert on public.alerts;

create trigger trg_notify_parents_on_alert
  after insert or delete on public.alerts
  for each row execute function public.notify_parents_on_alert();

commit;

-- ============================================================================
-- ROLLBACK (restores the exact live trigger from 2026-12-08)
-- ============================================================================
-- begin;
-- drop trigger trg_notify_parents_on_alert on public.alerts;
-- drop function public.notify_parents_on_alert();
-- CREATE TRIGGER notify_on_new_alert AFTER INSERT OR DELETE ON public.alerts FOR EACH ROW EXECUTE FUNCTION supabase_functions.http_request('https://tkuupmyrodazfrrembsc.supabase.co/functions/v1/send-push-notifications', 'POST', '{"Content-Type":"application/json","Authorization":"Bearer eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6InRrdXVwbXlyb2RhemZycmVtYnNjIiwicm9sZSI6ImFub24iLCJpYXQiOjE3NzA2MzE2MTAsImV4cCI6MjA4NjIwNzYxMH0.D46NbF3tu7Eaq2HreH4auh0flNNggubZZdKs9xgZQ4k"}', '{}', '5000');
-- commit;
