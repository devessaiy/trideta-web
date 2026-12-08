-- PHASE 1 / 03: wallet protection (C5), bursar limits (C6), broken functions (H1)
-- APPLIED to live 2026-12-08 (migration 20261208143212) with owner approval. No data changes.
--
-- What changes for people:
--   * Nobody can type a new wallet balance into a student record any more
--     (Admin and Bursar could, with no trace). Wallets change only through the
--     5 finance functions the app already uses: record_payment, the
--     overpayment credit on a fee payment, delete_fee (refund), the end-of-term
--     rollover and the end-of-year proceedings. Each of these now marks its
--     own wallet change as approved; the guard rejects every other change.
--   * Bursar: can no longer admit, delete, or edit student details (no bursar
--     screen does this). Bursars still record payments, including arrears.
--   * Admin: unchanged, except for typing a wallet balance directly.
--   * Service-role code (edge functions, SQL editor) is not affected.
--   * Two broken functions that nothing calls are removed (they reference a
--     column that does not exist, so they fail if anyone calls them).
--
-- The 5 finance functions below are the live code with ONLY the
-- `perform set_config('trideta.wallet_write', ...)` lines added (10 lines).

begin;

-- 1. Guard on every student insert/update made by a logged-in user.
create or replace function public.guard_student_writes()
returns trigger
language plpgsql
security definer
set search_path to 'public'
as $$
declare
  v_wallet_ok boolean := coalesce(current_setting('trideta.wallet_write', true), '') = 'on';
  v_role text;
begin
  -- Service role, SQL editor, scheduled jobs: no user to check.
  if auth.uid() is null or public.is_super_admin() then
    return new;
  end if;

  if tg_op = 'INSERT' then
    if coalesce(new.wallet_balance, 0) <> 0 and not v_wallet_ok then
      raise exception 'A new student starts with a zero wallet balance. Record payments or charges in Finance.'
        using errcode = '42501';
    end if;
    return new;
  end if;

  if new.wallet_balance is distinct from old.wallet_balance and not v_wallet_ok then
    raise exception 'A wallet balance can only change through Finance (payments, rollover, fee refunds).'
      using errcode = '42501';
  end if;

  v_role := public.my_role();
  if v_role in ('bursar', 'finance')
     and (to_jsonb(new) - 'wallet_balance') is distinct from (to_jsonb(old) - 'wallet_balance') then
    raise exception 'A bursar cannot change student details.'
      using errcode = '42501';
  end if;

  return new;
end;
$$;
revoke execute on function public.guard_student_writes() from public, anon;
grant execute on function public.guard_student_writes() to authenticated, service_role;

create trigger trg_guard_student_writes
  before insert or update on public.students
  for each row execute function public.guard_student_writes();

-- 2. Bursar out of admit / delete (update stays: record_payment needs it for
--    arrears, and the guard above limits a bursar to approved wallet changes).
drop policy "Tenant staff can admit students" on public.students;
create policy "Tenant staff can admit students" on public.students
  as permissive for insert to authenticated
  with check (public.is_super_admin()
              or (school_id = public.get_my_school_id() and public.my_role() in ('admin', 'principal')));

drop policy "Tenant staff can remove students" on public.students;
create policy "Tenant staff can remove students" on public.students
  as permissive for delete to authenticated
  using (public.is_super_admin()
         or (school_id = public.get_my_school_id() and public.my_role() in ('admin', 'principal')));

-- 3. Remove the two broken, unused functions (H1).
drop function public.bulk_advance_financials(uuid, jsonb, uuid[], text, text);
drop function public.execute_end_of_year_proceedings(uuid, uuid, text, text, jsonb, jsonb);

-- 4. The 5 approved wallet writers (live code + the wallet_write lines).
CREATE OR REPLACE FUNCTION public.apply_term_rollover(p_school_id uuid, p_session text, p_from_term text, p_next_term text, p_debits jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
declare
  v_term text;
  v_session text;
  v_expected int;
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

  select count(*) into v_expected
    from jsonb_to_recordset(coalesce(p_debits, '[]'::jsonb)) as d(student_id uuid, amount numeric)
    where d.amount > 0;

  -- Approved wallet change (see guard_student_writes).
  perform set_config('trideta.wallet_write', 'on', true);
  -- Take each unpaid amount off the wallet (a subtraction, not an overwrite).
  update public.students s
     set wallet_balance = coalesce(s.wallet_balance, 0) - d.amount
    from jsonb_to_recordset(coalesce(p_debits, '[]'::jsonb)) as d(student_id uuid, amount numeric)
   where s.id = d.student_id and s.school_id = p_school_id and d.amount > 0;
  get diagnostics v_updated = row_count;
  perform set_config('trideta.wallet_write', 'off', true);
  if v_updated <> v_expected then
    raise exception 'Wallet update mismatch (% of %)', v_updated, v_expected;
  end if;

  update public.schools set current_term = p_next_term where id = p_school_id;
  get diagnostics v_rows = row_count;
  if v_rows <> 1 then
    raise exception 'Could not advance the term';
  end if;

  return jsonb_build_object('status', 'advanced', 'students_updated', v_updated);
end;
$function$
;

CREATE OR REPLACE FUNCTION public.credit_wallet_on_fee_overpayment()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
    update public.students
       set wallet_balance = coalesce(wallet_balance, 0) + v_excess
     where id = new.student_id and school_id = new.school_id;
    get diagnostics v_rows = row_count;
    perform set_config('trideta.wallet_write', 'off', true);
    if v_rows <> 1 then
      raise exception 'Could not credit the extra amount to the student wallet';
    end if;
    new.wallet_credit := v_excess;
  end if;

  return new;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.delete_fee(p_fee_id uuid, p_refund boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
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
    update public.students s
       set wallet_balance = coalesce(s.wallet_balance, 0) + x.total
      from (select student_id, sum(amount - wallet_credit) as total
              from public.transactions
             where fee_id = p_fee_id and school_id = f.school_id
             group by student_id) x
     where s.id = x.student_id and s.school_id = f.school_id;
    get diagnostics v_updated = row_count;
    perform set_config('trideta.wallet_write', 'off', true);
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
$function$
;

CREATE OR REPLACE FUNCTION public.execute_end_of_year_proceedings(p_school_id uuid, p_new_session text, p_new_term text, p_new_classes jsonb, p_promotions jsonb, p_graduations jsonb, p_debts jsonb)
 RETURNS void
 LANGUAGE plpgsql
AS $function$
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
         and school_id = p_school_id;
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
         and school_id = p_school_id;
    end loop;
  end if;

  if jsonb_typeof(p_graduations) = 'array' then
    for v_grad in select * from jsonb_array_elements_text(p_graduations)
    loop
      update students
         set class_level = 'Graduating',
             class_id = null
       where id = v_grad::uuid and school_id = p_school_id;

      insert into alumni (school_id, student_id, graduation_session, status)
      values (p_school_id, v_grad::uuid, p_new_session, 'Graduating soon');
    end loop;
  end if;

  update schools
     set current_session = p_new_session,
         current_term = p_new_term
   where id = p_school_id;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.record_payment(p_payload jsonb, p_is_arrears boolean)
 RETURNS transactions
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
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
$function$
;


commit;

-- ============================================================================
-- ROLLBACK (restores the exact live definitions from 2026-12-08)
-- ============================================================================
-- Run the block below as one statement in the SQL editor (remove the "-- ").
-- begin;
-- drop trigger trg_guard_student_writes on public.students;
-- drop function public.guard_student_writes();
-- drop policy "Tenant staff can admit students" on public.students;
-- create policy "Tenant staff can admit students" on public.students as permissive for insert to authenticated with check ((is_super_admin() OR ((school_id = get_my_school_id()) AND (EXISTS ( SELECT 1 FROM profiles WHERE ((profiles.id = auth.uid()) AND (lower(profiles.role) = ANY (ARRAY['admin'::text, 'principal'::text, 'bursar'::text]))))))));
-- drop policy "Tenant staff can remove students" on public.students;
-- create policy "Tenant staff can remove students" on public.students as permissive for delete to authenticated using ((is_super_admin() OR ((school_id = get_my_school_id()) AND (EXISTS ( SELECT 1 FROM profiles WHERE ((profiles.id = auth.uid()) AND (lower(profiles.role) = ANY (ARRAY['admin'::text, 'principal'::text, 'bursar'::text]))))))));
-- commit;
-- Then re-create the 5 finance functions and the 2 removed functions from
-- supabase/schema/baseline_2026-12-08.sql (section 2): apply_term_rollover,
-- credit_wallet_on_fee_overpayment, delete_fee, execute_end_of_year_proceedings
-- (both versions), record_payment, bulk_advance_financials. Leaving the
-- wallet_write lines in place is harmless once the trigger is gone.
