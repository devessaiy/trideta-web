-- PHASE 2 / 02: wallet history (wallet_ledger)
-- APPLIED to live 2026-12-08 (migration 20261208155112) with owner approval.
-- Verified: 434 opening lines, ledger total = wallet total (-4,381,750), 0 mismatches.
-- Adds 1 table, 2 triggers and 1 function; re-creates 5 functions with ONE
-- extra line each (the reason for the wallet change) plus its reset.
-- No existing row is changed. The table is filled with one "opening balance"
-- line per student whose wallet isn't zero (434 today), so that from now on
-- every wallet equals the sum of its history.
--
-- Today: wallet balances change through payments, overpayment credit, fee
-- refunds, End of Term and End of Year, but nothing records the change.
-- A wrong debit can't be traced, explained to a parent, or reversed.
--
-- After: every change to a student's wallet writes one line, automatically,
-- in the same transaction (if the change is undone, so is the line):
--   when, which student, by how much, the balance before and after, who did
--   it, and why: arrears_payment, overpayment_credit, fee_refund,
--   term_rollover, end_of_year, opening_balance, or manual (a change made
--   from the SQL editor or by the super admin).
-- School admins and bursars can read their school's lines; nobody can add,
-- change or delete them from the app.
-- The five functions behave exactly as before; each only adds the reason.

begin;

-- 1. The table ---------------------------------------------------------------
create table public.wallet_ledger (
  id             bigint generated always as identity primary key,
  school_id      uuid not null references public.schools(id),
  student_id     uuid not null references public.students(id) on delete restrict,
  change         numeric not null,
  balance_before numeric not null,
  balance_after  numeric not null,
  reason         text not null,
  details        jsonb not null default '{}'::jsonb,
  actor          uuid,
  created_at     timestamptz not null default now()
);
create index wallet_ledger_student_idx on public.wallet_ledger (student_id, created_at);
create index wallet_ledger_school_idx  on public.wallet_ledger (school_id, created_at);

alter table public.wallet_ledger enable row level security;
revoke all on public.wallet_ledger from anon, authenticated;
grant select on public.wallet_ledger to authenticated;
grant all on public.wallet_ledger to service_role;

create policy "Admin and bursar read their school's wallet history" on public.wallet_ledger
  as permissive for select to authenticated
  using ((school_id = public.get_my_school_id() and public.my_role() in ('admin', 'bursar', 'finance'))
         or public.is_super_admin());

-- 2. Write a line on every wallet change -------------------------------------
create or replace function public.log_wallet_change()
returns trigger
language plpgsql
security definer
set search_path to 'public'
as $$
declare
  v_before numeric := case when tg_op = 'INSERT' then 0 else coalesce(old.wallet_balance, 0) end;
  v_after  numeric := coalesce(new.wallet_balance, 0);
  v_ctx    jsonb;
begin
  if v_after = v_before then
    return null;
  end if;

  begin
    v_ctx := nullif(current_setting('trideta.wallet_reason', true), '')::jsonb;
  exception when others then
    v_ctx := null;
  end;

  insert into public.wallet_ledger
    (school_id, student_id, change, balance_before, balance_after, reason, details, actor)
  values
    (new.school_id, new.id, v_after - v_before, v_before, v_after,
     coalesce(v_ctx->>'reason', 'manual'),
     coalesce(v_ctx - 'reason', '{}'::jsonb),
     auth.uid());
  return null;
end;
$$;
revoke execute on function public.log_wallet_change() from public, anon, authenticated;

create trigger trg_log_wallet_change_ins
  after insert on public.students
  for each row when (coalesce(new.wallet_balance, 0) <> 0)
  execute function public.log_wallet_change();

create trigger trg_log_wallet_change_upd
  after update of wallet_balance on public.students
  for each row when (old.wallet_balance is distinct from new.wallet_balance)
  execute function public.log_wallet_change();

-- 3. Opening balances (new rows in the new table only) ----------------------
insert into public.wallet_ledger
  (school_id, student_id, change, balance_before, balance_after, reason, details, actor, created_at)
select s.school_id, s.id, s.wallet_balance, 0, s.wallet_balance, 'opening_balance',
       jsonb_build_object('note', 'Balance when the wallet history started. Earlier changes were not recorded.'),
       null, now()
  from public.students s
 where coalesce(s.wallet_balance, 0) <> 0;

-- 4. Each wallet-changing function states its reason -------------------------
--    (identical to the live versions except the lines marked "-- ledger")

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
    perform set_config('trideta.wallet_reason', jsonb_build_object('reason', 'arrears_payment', 'transaction_id', t.id, 'receipt_no', t.receipt_no)::text, true);  -- ledger
    update public.students
       set wallet_balance = coalesce(wallet_balance, 0) + r.amount
     where id = r.student_id and school_id = r.school_id;
    get diagnostics v_rows = row_count;
    perform set_config('trideta.wallet_write', 'off', true);
    perform set_config('trideta.wallet_reason', '', true);  -- ledger
    if v_rows <> 1 then
      raise exception 'Could not update the student wallet';
    end if;
  end if;

  return t;
end;
$function$;

create or replace function public.credit_wallet_on_fee_overpayment()
 returns trigger
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
declare
  v_fee_amount numeric;
  v_prior      numeric;
  v_room       numeric;
  v_excess     numeric;
  v_rows       int;
begin
  new.wallet_credit := 0;

  if new.fee_id is null or new.amount is null or new.amount <= 0 then
    return new;
  end if;

  select amount into v_fee_amount from public.fee_structures where id = new.fee_id;
  if not found or v_fee_amount is null then
    return new;
  end if;

  -- One payment at a time per student, so two cannot count the same room.
  perform 1 from public.students where id = new.student_id for update;

  select coalesce(sum(amount), 0) into v_prior
    from public.transactions
   where student_id = new.student_id and fee_id = new.fee_id;

  v_room   := greatest(v_fee_amount - v_prior, 0);
  v_excess := greatest(new.amount - v_room, 0);

  if v_excess > 0 then
    perform set_config('trideta.wallet_write', 'on', true);
    perform set_config('trideta.wallet_reason', jsonb_build_object('reason', 'overpayment_credit', 'transaction_id', new.id, 'receipt_no', new.receipt_no, 'fee_id', new.fee_id)::text, true);  -- ledger
    update public.students
       set wallet_balance = coalesce(wallet_balance, 0) + v_excess
     where id = new.student_id and school_id = new.school_id;
    get diagnostics v_rows = row_count;
    perform set_config('trideta.wallet_write', 'off', true);
    perform set_config('trideta.wallet_reason', '', true);  -- ledger
    if v_rows <> 1 then
      raise exception 'Could not credit the extra amount to the student wallet';
    end if;
    new.wallet_credit := v_excess;
  end if;

  return new;
end;
$function$;

create or replace function public.delete_fee(p_fee_id uuid, p_refund boolean)
 returns jsonb
 language plpgsql
 set search_path to 'public'
as $function$
declare
  f          public.fee_structures;
  v_payments int     := 0;
  v_students int     := 0;
  v_total    numeric := 0;
  v_updated  int     := 0;
begin
  select * into f from public.fee_structures where id = p_fee_id;
  if not found then
    return jsonb_build_object('status', 'not_found');
  end if;

  if not exists (
    select 1 from public.profiles p
    where p.id = auth.uid()
      and p.school_id = f.school_id
      and lower(p.role) = 'admin'
  ) then
    raise exception 'Only the school admin can delete a fee';
  end if;

  perform 1 from public.fee_structures where id = p_fee_id for update;
  if not found then
    return jsonb_build_object('status', 'not_found');
  end if;

  select count(*), coalesce(sum(amount), 0), count(distinct student_id)
    into v_payments, v_total, v_students
    from public.transactions
   where fee_id = p_fee_id and school_id = f.school_id;

  -- Refund only what has not already been credited to the wallet as an
  -- overpayment, so nobody is credited twice.
  if p_refund and v_payments > 0 then
    perform set_config('trideta.wallet_write', 'on', true);
    perform set_config('trideta.wallet_reason', jsonb_build_object('reason', 'fee_refund', 'fee_id', f.id, 'fee_name', f.fee_name, 'academic_session', f.academic_session, 'academic_term', f.academic_term)::text, true);  -- ledger
    update public.students s
       set wallet_balance = coalesce(s.wallet_balance, 0) + x.total
      from (select student_id, sum(amount - wallet_credit) as total
              from public.transactions
             where fee_id = p_fee_id and school_id = f.school_id
             group by student_id) x
     where s.id = x.student_id and s.school_id = f.school_id;
    get diagnostics v_updated = row_count;
    perform set_config('trideta.wallet_write', 'off', true);
    perform set_config('trideta.wallet_reason', '', true);  -- ledger
    if v_updated <> v_students then
      raise exception 'Wallet update mismatch (% of %)', v_updated, v_students;
    end if;
  end if;

  insert into public.fee_deletion_log (
    school_id, fee_id, fee_name, fee_amount, academic_session, academic_term,
    refunded, payments_count, total_amount, students_affected
  ) values (
    f.school_id, f.id, f.fee_name, f.amount, f.academic_session, f.academic_term,
    p_refund, v_payments, v_total, v_students
  );

  delete from public.transactions where fee_id = p_fee_id;
  delete from public.fee_structures where id = p_fee_id;

  return jsonb_build_object(
    'status',   'deleted',
    'refunded', p_refund,
    'payments', v_payments,
    'students', v_students,
    'total',    v_total
  );
end;
$function$;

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
  perform set_config('trideta.wallet_reason', jsonb_build_object('reason', 'term_rollover', 'academic_session', p_session, 'closed_term', p_from_term)::text, true);  -- ledger
  -- Take each unpaid amount off the wallet (a subtraction, not an overwrite).
  update public.students s
     set wallet_balance = coalesce(s.wallet_balance, 0) - d.amount
    from jsonb_to_recordset(coalesce(p_debits, '[]'::jsonb)) as d(student_id uuid, amount numeric)
   where s.id = d.student_id and s.school_id = p_school_id and d.amount > 0
     and s.exited_at is null;
  get diagnostics v_updated = row_count;
  perform set_config('trideta.wallet_write', 'off', true);
  perform set_config('trideta.wallet_reason', '', true);  -- ledger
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
  perform set_config('trideta.wallet_reason', jsonb_build_object('reason', 'end_of_year', 'closed_session', v_current_session, 'closed_term', '3rd Term')::text, true);  -- ledger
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
  perform set_config('trideta.wallet_reason', '', true);  -- ledger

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

commit;

-- Check at any time (should return no rows): wallets that don't match their history
--   select s.id, s.wallet_balance, coalesce(sum(l.change), 0) as history
--     from public.students s left join public.wallet_ledger l on l.student_id = s.id
--    group by s.id, s.wallet_balance
--   having coalesce(s.wallet_balance, 0) <> coalesce(sum(l.change), 0);

-- ============================================================================
-- ROLLBACK
-- ============================================================================
-- The five functions: re-create from migrations/20261208154218_phase2_01_stop_charging_exited_students.sql
-- (record_payment, apply_term_rollover, execute_end_of_year_proceedings) and
-- migrations/20261208143212_phase1_03_wallet_and_student_writes.sql
-- (credit_wallet_on_fee_overpayment, delete_fee). Then:
-- begin;
-- drop trigger trg_log_wallet_change_ins on public.students;
-- drop trigger trg_log_wallet_change_upd on public.students;
-- drop function public.log_wallet_change();
-- drop table public.wallet_ledger;
-- commit;
