-- PHASE 2 / 04: fee reminders reach only parents who owe (F2).
-- APPLIED to live 2026-12-08 (migration 20261208163353). Checked: largest school, 156 of 258 parents (those who owe) get the push.
-- Owner approved all Phase 2 fixes on 2026-12-08.
--
-- Today: "Send fee reminder" posts one school-wide alert, and the push goes
-- to EVERY parent, including those who have paid in full.
-- After: for a fee alert (fee_urgent, fee, debtor) the push goes only to the
-- parents of students who owe something (past arrears or this term), worked
-- out by student_term_balances. This works for older app versions too,
-- because the database decides the audience. Removing a fee alert no longer
-- pushes "Alert removed" to anybody.
-- Everything else in the function is unchanged (Phase 1 / 05). No row changed.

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
  v_debtors uuid[];
  v_session text;
  v_term text;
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

  -- Fee reminders: only parents of students who owe (F2).
  if v_alert.type in ('fee_urgent', 'fee', 'debtor') and v_alert.student_id is null then
    if tg_op = 'DELETE' then
      return null;
    end if;
    select current_session, current_term into v_session, v_term
      from public.schools where id = v_alert.school_id;
    select coalesce(array_agg(b.student_id), '{}') into v_debtors
      from public.student_term_balances(v_alert.school_id, coalesce(v_session, ''), coalesce(v_term, '1st Term')) b
     where b.total_owed > 0;
  end if;

  -- Same audience as before: parents of active students in that school,
  -- matched by the parent email on the student record. An alert about ONE
  -- student (student_id set) goes only to that student's parent.
  select array_agg(distinct p.id) into v_parents
    from public.students s
    join auth.users u on lower(u.email) = lower(s.parent_email)
    join public.profiles p on p.id = u.id and trim(lower(p.role)) = 'parent'
   where s.school_id = v_alert.school_id
     and s.parent_email is not null
     and coalesce(s.is_active, true)
     and (v_alert.student_id is null or s.id = v_alert.student_id)
     and (v_debtors is null or s.id = any(v_debtors));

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
