-- PHASE 2 / 01: students who have left are never charged again (F1, D3);
-- an arrears payment can't also count against a fee (F8).
-- APPLIED to live 2026-12-08 (migration 20261208154218) with owner approval.
-- Adds 1 column and 1 trigger; changes 3 functions; updates 1 existing row
-- (the one student already marked Withdrawn: their class link is cleared
-- and the exit is dated; their wallet is NOT touched).
--
-- Owner decision D3 (2026-12-08): a withdrawn student is never charged after
-- they leave; debt from before they left stays until it is paid.
--
-- Today: moving a student to Withdrawn / Graduated / Expelled only changes
-- the class name. The class link stays, so End of Term keeps charging them
-- and End of Year promotes them back into a class.
--
-- After:
--   * Moving a student to Withdrawn, Graduated or Expelled (Student
--     Management, unchanged screen) records the exit date (exited_at) and
--     clears the class link. Moving them back into a class re-admits them.
--   * End of Term and End of Year skip any student who has left, whatever
--     amount the app sends. Their existing wallet (debt or credit) stays, so
--     old debt can still be paid through Record Payment and still shows in
--     the debtors list.
--   * End of Year can no longer promote or graduate a student who has left.
--   * A payment can't be both "arrears" and linked to a fee (it would count
--     twice). The app never sends that; the database now refuses it too.

begin;

-- 1. Record when a student leaves -------------------------------------------
alter table public.students add column if not exists exited_at timestamptz;

create or replace function public.track_student_exit()
returns trigger
language plpgsql
set search_path to 'public'
as $$
begin
  if lower(trim(coalesce(new.class_level, ''))) in ('withdrawn', 'graduated', 'expelled') then
    new.class_id := null;
    if new.exited_at is null then
      new.exited_at := now();
    end if;
  else
    new.exited_at := null;   -- (re-)admitted to a class
  end if;
  return new;
end;
$$;
revoke execute on function public.track_student_exit() from public, anon, authenticated;

create trigger trg_track_student_exit
  before insert or update on public.students
  for each row execute function public.track_student_exit();

-- 2. Students already marked as left (1 row today). Wallet untouched. -------
update public.students
   set exited_at = now()
 where lower(trim(coalesce(class_level, ''))) in ('withdrawn', 'graduated', 'expelled')
   and exited_at is null;

-- 3. End of Term: never charge a student who has left ------------------------
create or replace function public.apply_term_rollover(p_school_id uuid, p_session text, p_from_term text, p_next_term text, p_debits jsonb)
 returns jsonb
 language plpgsql
 set search_path to 'public'
as $function$
declare
  v_term text;
  v_session text;
  v_expected int;
  v_skipped int;
  v_updated int := 0;
  v_rows int;
begin
  -- Lock the school row so two runs cannot overlap. Access rules (RLS) still
  -- apply: someone who may not change this school gets nothing back.
  select current_term, current_session into v_term, v_session
    from public.schools where id = p_school_id for update;
  if not found then
    raise exception 'School not found or access denied';
  end if;

  -- Already advanced (for example a retry after a dropped connection): do
  -- nothing, so nobody is charged twice.
  if v_term is distinct from p_from_term or v_session is distinct from p_session then
    return jsonb_build_object('status', 'already_advanced', 'current_term', v_term);
  end if;

  -- Students who have left are skipped (owner decision D3).
  select count(*), count(*) filter (where s.exited_at is not null)
    into v_expected, v_skipped
    from jsonb_to_recordset(coalesce(p_debits, '[]'::jsonb)) as d(student_id uuid, amount numeric)
    left join public.students s on s.id = d.student_id and s.school_id = p_school_id
    where d.amount > 0;

  -- Approved wallet change (see guard_student_writes).
  perform set_config('trideta.wallet_write', 'on', true);
  -- Take each unpaid amount off the wallet (a subtraction, not an overwrite).
  update public.students s
     set wallet_balance = coalesce(s.wallet_balance, 0) - d.amount
    from jsonb_to_recordset(coalesce(p_debits, '[]'::jsonb)) as d(student_id uuid, amount numeric)
   where s.id = d.student_id and s.school_id = p_school_id and d.amount > 0
     and s.exited_at is null;
  get diagnostics v_updated = row_count;
  perform set_config('trideta.wallet_write', 'off', true);
  if v_updated <> v_expected - v_skipped then
    raise exception 'Wallet update mismatch (% of %)', v_updated, v_expected - v_skipped;
  end if;

  update public.schools set current_term = p_next_term where id = p_school_id;
  get diagnostics v_rows = row_count;
  if v_rows <> 1 then
    raise exception 'Could not advance the term';
  end if;

  return jsonb_build_object('status', 'advanced', 'students_updated', v_updated,
                            'skipped_left_school', v_skipped);
end;
$function$;

-- 4. End of Year: no charge, promotion or graduation for students who left --
create or replace function public.execute_end_of_year_proceedings(p_school_id uuid, p_new_session text, p_new_term text, p_new_classes jsonb, p_promotions jsonb, p_graduations jsonb, p_debts jsonb)
 returns void
 language plpgsql
 set search_path to 'public'
as $function$
declare
  v_class jsonb;
  v_promo jsonb;
  v_grad text;
  v_debt jsonb;
  v_current_session text;
begin
  select current_session into v_current_session
    from public.schools where id = p_school_id for update;
  if not found then
    raise exception 'School not found or access denied';
  end if;

  if v_current_session is not distinct from p_new_session then
    return;
  end if;

  if jsonb_typeof(p_new_classes) = 'array' then
    for v_class in select * from jsonb_array_elements(p_new_classes)
    loop
      insert into classes (school_id, name, list_order, promotion_criteria)
      values (p_school_id, v_class->>'name', (v_class->>'list_order')::int, v_class->'promotion_criteria');
    end loop;
  end if;

  perform set_config('trideta.wallet_write', 'on', true);
  if jsonb_typeof(p_debts) = 'array' then
    for v_debt in select * from jsonb_array_elements(p_debts)
    loop
      update students
         set wallet_balance = wallet_balance - (v_debt->>'unpaid_amount')::numeric
       where id = (v_debt->>'student_id')::uuid
         and school_id = p_school_id
         and exited_at is null;
    end loop;
  end if;

  perform set_config('trideta.wallet_write', 'off', true);

  if jsonb_typeof(p_promotions) = 'array' then
    for v_promo in select * from jsonb_array_elements(p_promotions)
    loop
      update students
         set class_id = (select id from classes where school_id = p_school_id and name = v_promo->>'new_class_level' limit 1),
             class_level = v_promo->>'new_class_level'
       where id = (v_promo->>'student_id')::uuid
         and school_id = p_school_id
         and exited_at is null;
    end loop;
  end if;

  if jsonb_typeof(p_graduations) = 'array' then
    for v_grad in select * from jsonb_array_elements_text(p_graduations)
    loop
      update students
         set class_level = 'Graduating',
             class_id = null
       where id = v_grad::uuid and school_id = p_school_id
         and exited_at is null;

      if found then
        insert into alumni (school_id, student_id, graduation_session, status)
        values (p_school_id, v_grad::uuid, p_new_session, 'Graduating soon');
      end if;
    end loop;
  end if;

  update schools
     set current_session = p_new_session,
         current_term = p_new_term
   where id = p_school_id;
end;
$function$;

-- 5. record_payment: arrears can't also be linked to a fee (F8) --------------
create or replace function public.record_payment(p_payload jsonb, p_is_arrears boolean)
 returns transactions
 language plpgsql
 set search_path to 'public'
as $function$
declare
  t public.transactions;
  r public.transactions;
  v_rows int;
begin
  r := jsonb_populate_record(null::public.transactions, p_payload);

  if r.school_id is null or r.student_id is null then
    raise exception 'A school and a student are required';
  end if;
  if r.amount is null or r.amount <= 0 then
    raise exception 'Payment amount must be greater than zero';
  end if;
  if p_is_arrears and r.fee_id is not null then
    raise exception 'An arrears payment cannot also be linked to a fee';
  end if;
  if not exists (
    select 1 from public.students s
    where s.id = r.student_id and s.school_id = r.school_id
  ) then
    raise exception 'This student does not belong to this school';
  end if;
  if r.fee_id is not null and not exists (
    select 1 from public.fee_structures f
    where f.id = r.fee_id and f.school_id = r.school_id
  ) then
    raise exception 'This fee does not belong to this school';
  end if;

  select * into t from public.transactions
   where request_id = r.request_id and school_id = r.school_id;
  if found then
    return t;
  end if;

  begin
    insert into public.transactions (
      school_id, student_id, fee_id, student_name, amount, category, title,
      payment_method, academic_session, academic_term, receipt_no, request_id
    ) values (
      r.school_id, r.student_id, r.fee_id, r.student_name, r.amount, r.category, r.title,
      r.payment_method, r.academic_session, r.academic_term, r.receipt_no, r.request_id
    )
    returning * into t;
  exception when unique_violation then
    select * into t from public.transactions
     where request_id = r.request_id and school_id = r.school_id;
    if not found then
      raise exception 'Duplicate payment reference';
    end if;
    return t;
  end;

  if p_is_arrears then
    perform set_config('trideta.wallet_write', 'on', true);
    update public.students
       set wallet_balance = coalesce(wallet_balance, 0) + r.amount
     where id = r.student_id and school_id = r.school_id;
    get diagnostics v_rows = row_count;
    perform set_config('trideta.wallet_write', 'off', true);
    if v_rows <> 1 then
      raise exception 'Could not update the student wallet';
    end if;
  end if;

  return t;
end;
$function$;

commit;

-- ============================================================================
-- ROLLBACK
-- ============================================================================
-- The three functions: re-create from supabase/migrations/
--   20261208143212_phase1_03_wallet_and_student_writes.sql (apply_term_rollover,
--   record_payment) and the 7-argument execute_end_of_year_proceedings there
--   (then: alter function ... set search_path = public, as in phase1_07).
-- begin;
-- drop trigger trg_track_student_exit on public.students;
-- drop function public.track_student_exit();
-- alter table public.students drop column exited_at;
-- commit;
-- (The one student's cleared class link is not restored automatically. It was
--  student 15182c34-ed3f-4ada-9749-8faada9e1bf3, class BASIC 4
--  d297c2b6-799a-4a16-9a5a-409ffdedff0a. Restore by hand only if needed.)
