-- APPLIED to live 2026-12-08 (simulated first: refund, voiding, closed-term refusal, delete restrictions all passed).
-- PHASE 2 / 06: deleting a fee keeps its receipts (F3), a fee whose term has
-- closed can't be deleted (F4), and payment and score records can't be
-- deleted from the app (F9). Owner approved all Phase 2 fixes on 2026-12-08.
--
-- Today: delete_fee permanently deletes every payment on the fee (parents'
-- receipts are lost). A fee can be deleted after End of Term has moved its
-- unpaid part into the wallets, leaving debt for a fee that no longer exists.
-- Admins can delete any payment, and admins/teachers any score, directly.
-- After:
--  * A deleted fee is hidden, not destroyed (fee_structures.deleted_at), and
--    its payments are marked voided (transactions.voided_at), not deleted.
--    Hidden fees and voided payments disappear from every screen and every
--    calculation, exactly as a deletion did, but stay in the database for the
--    school's records. "Refund to wallet" works as before.
--  * A fee from a term that has already closed can't be deleted (its unpaid
--    part is already in past arrears). The message says to contact support.
--  * Payments can't be deleted from the app (only by the Trideta team).
--    Scores can only be deleted while empty (total 0, as the subject clean-up
--    in School Configuration does); real scores only by the Trideta team.
-- No row is changed by this file.

-- 1. New columns -------------------------------------------------------------
alter table public.fee_structures
  add column if not exists deleted_at timestamptz,
  add column if not exists deleted_by uuid;
alter table public.transactions
  add column if not exists voided_at timestamptz,
  add column if not exists voided_by uuid,
  add column if not exists void_reason text;

-- 2. Hidden from the app ------------------------------------------------------
create policy "Deleted fees are hidden" on public.fee_structures
  as restrictive for select to authenticated
  using (deleted_at is null or public.is_super_admin());
create policy "Deleted fees cannot be edited" on public.fee_structures
  as restrictive for update to authenticated
  using (deleted_at is null or public.is_super_admin());
create policy "Voided payments are hidden" on public.transactions
  as restrictive for select to authenticated
  using (voided_at is null or public.is_super_admin());

-- 3. F9: deletes of records ----------------------------------------------------
create policy "Only the Trideta team deletes payments" on public.transactions
  as restrictive for delete to authenticated
  using (public.is_super_admin());
create policy "Only empty scores can be deleted" on public.exam_scores
  as restrictive for delete to authenticated
  using (coalesce(total_score, 0) = 0 or public.is_super_admin());

-- 4. Has a fee's term closed? ----------------------------------------------------
create or replace function public.fee_term_closed(p_fee public.fee_structures)
returns boolean language sql stable security definer set search_path to 'public' as $$
  select coalesce(p_fee.academic_session, '') <> ''
     and (p_fee.academic_session < s.current_session
          or (p_fee.academic_session = s.current_session
              and (case coalesce(p_fee.academic_term, 'All Terms')
                     when '2nd Term' then 2 when '3rd Term' then 3 else 1 end)
                  < (case s.current_term when '2nd Term' then 2 when '3rd Term' then 3 else 1 end)))
    from public.schools s
   where s.id = p_fee.school_id;
$$;
revoke execute on function public.fee_term_closed(public.fee_structures) from public, anon;

-- 5. Deleting a fee hides it -----------------------------------------------------
create or replace function public.soft_delete_fee()
returns trigger language plpgsql security definer set search_path to 'public' as $$
begin
  -- The Trideta team (SQL editor) can still really delete, on purpose.
  if auth.uid() is null and coalesce(current_setting('trideta.hard_delete', true), '') = 'on' then
    return old;
  end if;
  if auth.uid() is not null and not public.is_super_admin() and public.fee_term_closed(old) then
    raise exception 'FEE_TERM_CLOSED: This fee belongs to a term that has already closed, and its unpaid part has been moved to past arrears, so it can no longer be deleted. Contact Trideta IT Support if it was charged by mistake.';
  end if;
  update public.fee_structures
     set deleted_at = now(), deleted_by = auth.uid()
   where id = old.id and deleted_at is null;
  return null;
end;
$$;
revoke execute on function public.soft_delete_fee() from public, anon, authenticated;

create trigger trg_soft_delete_fee
  before delete on public.fee_structures
  for each row execute function public.soft_delete_fee();

-- 6. delete_fee keeps the payments, marked voided ----------------------------------
--    Runs with owner rights to mark the payments; it checks the caller is the
--    school's admin (as before) and that the subscription is active.
create or replace function public.delete_fee(p_fee_id uuid, p_refund boolean)
 returns jsonb
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
declare
  f          public.fee_structures;
  v_payments int     := 0;
  v_students int     := 0;
  v_total    numeric := 0;
  v_updated  int     := 0;
begin
  select * into f from public.fee_structures where id = p_fee_id and deleted_at is null;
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
  if not public.school_can_write(f.school_id) then
    raise exception 'Your school subscription is not active, so fees cannot be changed.';
  end if;
  if public.fee_term_closed(f) then
    raise exception 'FEE_TERM_CLOSED: This fee belongs to a term that has already closed, and its unpaid part has been moved to past arrears, so it can no longer be deleted. Contact Trideta IT Support if it was charged by mistake.';
  end if;

  perform 1 from public.fee_structures where id = p_fee_id for update;

  select count(*), coalesce(sum(amount), 0), count(distinct student_id)
    into v_payments, v_total, v_students
    from public.transactions
   where fee_id = p_fee_id and school_id = f.school_id and voided_at is null;

  -- Refund only what has not already been credited to the wallet as an
  -- overpayment, so nobody is credited twice.
  if p_refund and v_payments > 0 then
    perform set_config('trideta.wallet_write', 'on', true);
    perform set_config('trideta.wallet_reason', jsonb_build_object('reason', 'fee_refund', 'fee_id', f.id, 'fee_name', f.fee_name, 'academic_session', f.academic_session, 'academic_term', f.academic_term)::text, true);  -- ledger
    update public.students s
       set wallet_balance = coalesce(s.wallet_balance, 0) + x.total
      from (select student_id, sum(amount - wallet_credit) as total
              from public.transactions
             where fee_id = p_fee_id and school_id = f.school_id and voided_at is null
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

  -- Kept for the records, hidden from the app.
  update public.transactions
     set voided_at = now(), voided_by = auth.uid(),
         void_reason = 'Fee deleted: ' || coalesce(f.fee_name, '')
                       || case when p_refund then ' (refunded to wallet)' else '' end
   where fee_id = p_fee_id and voided_at is null;
  update public.fee_structures
     set deleted_at = now(), deleted_by = auth.uid()
   where id = p_fee_id;

  return jsonb_build_object(
    'status',   'deleted',
    'refunded', p_refund,
    'payments', v_payments,
    'students', v_students,
    'total',    v_total
  );
end;
$function$;
revoke execute on function public.delete_fee(uuid, boolean) from public, anon;
grant execute on function public.delete_fee(uuid, boolean) to authenticated, service_role;

-- 7. The balance rule ignores hidden fees and voided payments explicitly (it
--    is also used with owner rights, e.g. by the fee-reminder push).
create or replace function public.student_term_fees(
  p_school_id uuid, p_session text, p_term text, p_student_id uuid default null)
returns table (student_id uuid, fee_id uuid, fee_name text, amount numeric, paid numeric, owed numeric)
language sql stable set search_path to 'public' as $$
  with st as (
    select s.id, s.class_id, s.class_level, s.category
      from public.students s
     where s.school_id = p_school_id
       and s.deleted_at is null and s.exited_at is null
       and (p_student_id is null or s.id = p_student_id)
  ), fe as (
    select f.*
      from public.fee_structures f
     where f.school_id = p_school_id
       and f.deleted_at is null
       and coalesce(f.academic_session, '') in (p_session, '')
       and (coalesce(f.academic_term, 'All Terms') = p_term
            or (coalesce(f.academic_term, 'All Terms') = 'All Terms' and p_term = '1st Term'))
  ), sf as (
    select st.id as student_id, fe.id as fee_id, fe.fee_name,
           lower(trim(coalesce(fe.fee_name, ''))) as name, coalesce(fe.amount, 0) as amount
      from st join fe
        on public.fee_applies(fe.applicable_classes, fe.applicable_class_ids, fe.applicable_categories,
                              st.class_id, st.class_level, st.category)
  ), tx as (
    select t.student_id, t.fee_id, lower(trim(coalesce(t.category, ''))) as name, t.amount
      from public.transactions t
     where t.school_id = p_school_id
       and t.voided_at is null
       and t.student_id in (select id from st)
       and (t.fee_id in (select id from fe)
            or (t.fee_id is null
                and lower(coalesce(t.category, '')) not like '%arrear%'
                and coalesce(t.academic_session, '') in ('', p_session)
                and coalesce(t.academic_term, '') in ('', 'All Terms', p_term)))
  ), direct as (
    select tx.student_id, tx.fee_id, sum(tx.amount) as paid
      from tx join sf on sf.student_id = tx.student_id and sf.fee_id = tx.fee_id
     group by tx.student_id, tx.fee_id
  ), by_name as (
    select tx.student_id, tx.name, sum(tx.amount) as paid
      from tx
     where tx.fee_id is null
        or not exists (select 1 from sf where sf.student_id = tx.student_id and sf.fee_id = tx.fee_id)
     group by tx.student_id, tx.name
  ), lines as (
    select sf.student_id, sf.fee_id, sf.fee_name, sf.amount,
           coalesce(d.paid, 0) + coalesce(n.paid, 0) as paid
      from sf
      left join direct d on d.student_id = sf.student_id and d.fee_id = sf.fee_id
      left join by_name n on n.student_id = sf.student_id and n.name = sf.name
  )
  select student_id, fee_id, fee_name, amount,
         least(paid, amount), greatest(amount - paid, 0)
    from lines;
$$;

-- 8. An overpayment is measured against live payments only.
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

  select amount into v_fee_amount from public.fee_structures where id = new.fee_id and deleted_at is null;
  if not found or v_fee_amount is null then
    return new;
  end if;

  -- One payment at a time per student, so two cannot count the same room.
  perform 1 from public.students where id = new.student_id for update;

  select coalesce(sum(amount), 0) into v_prior
    from public.transactions
   where student_id = new.student_id and fee_id = new.fee_id and voided_at is null;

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
