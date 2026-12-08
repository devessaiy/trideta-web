-- PHASE 2 / 03: one way to work out what a student owes (F2, F5, F6, F7).
-- APPLIED to live 2026-12-08 (migration 20261208161537).
-- Owner approved all Phase 2 fixes on 2026-12-08 ("I approve all").
--
-- Today: 8 copies of the balance rule in the app, and End of Term / End of
-- Year subtract whatever amounts the phone sends.
-- After: the database works out each student's fees for a term with ONE rule
-- (the one the student profile and receipts already use), and End of Term and
-- End of Year use it themselves. Amounts sent by older app versions are
-- ignored, so a stale phone or a modified request can't charge wrong amounts.
--
-- The rule (same as lib/utils/student_finance.dart):
--  * A fee applies when its session is the term's session (or blank) and its
--    term is that term, or "All Terms" in 1st Term only.
--  * Class: by class link when the fee has class links and the student has a
--    class; otherwise by class name. Category: blank means "Regular".
--  * A payment counts for a fee when linked to it (any term), or, for older
--    unlinked records, when its name, session and term match. A payment
--    linked to another fee of the same term that no longer applies to the
--    student (paid before a class change) counts by name. Arrears payments
--    never count towards fees.
--  Checked on live data before applying: for all 1,607 active students, the
--  amount End of Term would carry is identical to the old app calculation.
--  * Students who have left (exited_at) or were deleted owe no new fees.
-- No existing row is changed.

-- 1. Matching helpers ---------------------------------------------------------
create or replace function public.fee_std_class(v text)
returns text language sql immutable set search_path to 'public' as $$
  select replace(replace(replace(replace(replace(replace(replace(replace(replace(
           lower(replace(coalesce(v, ''), ' ', '')),
           'one','1'),'two','2'),'three','3'),'four','4'),'five','5'),'six','6'),
           'seven','7'),'eight','8'),'nine','9');
$$;

create or replace function public.fee_applies(
  p_classes text[], p_class_ids jsonb, p_categories text[],
  s_class_id uuid, s_class text, s_category text)
returns boolean language sql immutable set search_path to 'public' as $$
  select
    (case
       when jsonb_typeof(p_class_ids) = 'array' and jsonb_array_length(p_class_ids) > 0
            and s_class_id is not null
         then p_class_ids ? s_class_id::text
       else
         public.fee_std_class(s_class) not in ('', 'notfound')
         and (coalesce(cardinality(p_classes), 0) = 0
              or exists (select 1 from unnest(p_classes) c
                          where public.fee_std_class(c) in ('all', public.fee_std_class(s_class))))
     end)
    and
    (coalesce(cardinality(p_categories), 0) = 0
     or exists (select 1 from unnest(p_categories) c
                 where lower(replace(c, ' ', '')) in
                       ('all', case when lower(replace(coalesce(s_category, ''), ' ', '')) in ('', 'notfound')
                                    then 'regular'
                                    else lower(replace(coalesce(s_category, ''), ' ', '')) end)));
$$;

-- 2. Per fee: what each student was charged and has paid for a term -----------
--    Runs with the caller's own access rules: an admin sees the school, a
--    parent only their children.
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
       and coalesce(f.academic_session, '') in (p_session, '')
       and (coalesce(f.academic_term, 'All Terms') = p_term
            or (coalesce(f.academic_term, 'All Terms') = 'All Terms' and p_term = '1st Term'))
  ), sf as (
    -- the fees that apply to each student
    select st.id as student_id, fe.id as fee_id, fe.fee_name,
           lower(trim(coalesce(fe.fee_name, ''))) as name, coalesce(fe.amount, 0) as amount
      from st join fe
        on public.fee_applies(fe.applicable_classes, fe.applicable_class_ids, fe.applicable_categories,
                              st.class_id, st.class_level, st.category)
  ), tx as (
    select t.student_id, t.fee_id, lower(trim(coalesce(t.category, ''))) as name, t.amount
      from public.transactions t
     where t.school_id = p_school_id
       and t.student_id in (select id from st)
       and (t.fee_id in (select id from fe)
            or (t.fee_id is null
                and lower(coalesce(t.category, '')) not like '%arrear%'
                and coalesce(t.academic_session, '') in ('', p_session)
                and coalesce(t.academic_term, '') in ('', 'All Terms', p_term)))
  ), direct as (
    -- paid against the fee itself
    select tx.student_id, tx.fee_id, sum(tx.amount) as paid
      from tx join sf on sf.student_id = tx.student_id and sf.fee_id = tx.fee_id
     group by tx.student_id, tx.fee_id
  ), by_name as (
    -- older unlinked payments, and payments linked to a fee of this term
    -- that no longer applies to the student (e.g. paid before a class
    -- change): matched by name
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

-- 3. Per student: this term, the wallet, and the total owed --------------------
create or replace function public.student_term_balances(
  p_school_id uuid, p_session text, p_term text, p_student_id uuid default null)
returns table (student_id uuid, fees_due numeric, fees_paid numeric, term_unpaid numeric,
               wallet_balance numeric, past_arrears numeric, credit numeric,
               term_owed numeric, total_owed numeric)
language sql stable set search_path to 'public' as $$
  with f as (
    select l.student_id, sum(l.amount) as due, sum(l.paid) as paid, sum(l.owed) as unpaid
      from public.student_term_fees(p_school_id, p_session, p_term, p_student_id) l
     group by l.student_id
  )
  select s.id,
         coalesce(f.due, 0), coalesce(f.paid, 0), coalesce(f.unpaid, 0),
         coalesce(s.wallet_balance, 0),
         greatest(-coalesce(s.wallet_balance, 0), 0),
         greatest(coalesce(s.wallet_balance, 0), 0),
         greatest(coalesce(f.unpaid, 0) - greatest(coalesce(s.wallet_balance, 0), 0), 0),
         greatest(-coalesce(s.wallet_balance, 0), 0)
           + greatest(coalesce(f.unpaid, 0) - greatest(coalesce(s.wallet_balance, 0), 0), 0)
    from public.students s
    left join f on f.student_id = s.id
   where s.school_id = p_school_id
     and s.deleted_at is null
     and (p_student_id is null or s.id = p_student_id);
$$;

revoke execute on function public.fee_std_class(text) from public, anon;
revoke execute on function public.fee_applies(text[], jsonb, text[], uuid, text, text) from public, anon;
revoke execute on function public.student_term_fees(uuid, text, text, uuid) from public, anon;
revoke execute on function public.student_term_balances(uuid, text, text, uuid) from public, anon;
grant execute on function public.fee_std_class(text) to authenticated, service_role;
grant execute on function public.fee_applies(text[], jsonb, text[], uuid, text, text) to authenticated, service_role;
grant execute on function public.student_term_fees(uuid, text, text, uuid) to authenticated, service_role;
grant execute on function public.student_term_balances(uuid, text, text, uuid) to authenticated, service_role;

-- 4. End of Term works out the debts itself (F5) -------------------------------
--    p_debits is still accepted so older app versions keep working, but it is
--    no longer used.
create or replace function public.apply_term_rollover(p_school_id uuid, p_session text, p_from_term text, p_next_term text, p_debits jsonb)
 returns jsonb
 language plpgsql
 set search_path to 'public'
as $function$
declare
  v_term text;
  v_session text;
  v_expected int;
  v_total numeric;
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

  if auth.uid() is not null
     and not (public.check_is_tenant_admin(p_school_id) or public.is_super_admin()) then
    raise exception 'Only the school admin can close the term';
  end if;

  -- What each student still owes on the closing term's fees, worked out here
  -- and taken off the wallet (a subtraction, not an overwrite).
  -- Approved wallet change (see guard_student_writes).
  perform set_config('trideta.wallet_write', 'on', true);
  perform set_config('trideta.wallet_reason', jsonb_build_object('reason', 'term_rollover', 'academic_session', p_session, 'closed_term', p_from_term)::text, true);  -- ledger
  with d as (
    select b.student_id, b.term_unpaid as amount
      from public.student_term_balances(p_school_id, v_session, v_term) b
     where b.term_unpaid > 0
  ), u as (
    update public.students s
       set wallet_balance = coalesce(s.wallet_balance, 0) - d.amount
      from d
     where s.id = d.student_id and s.school_id = p_school_id
       and s.exited_at is null and s.deleted_at is null
    returning d.amount
  )
  select (select count(*) from d), (select count(*) from u), (select coalesce(sum(amount), 0) from u)
    into v_expected, v_updated, v_total;
  perform set_config('trideta.wallet_write', 'off', true);
  perform set_config('trideta.wallet_reason', '', true);  -- ledger
  if v_updated <> v_expected then
    raise exception 'Wallet update mismatch (% of %)', v_updated, v_expected;
  end if;

  update public.schools set current_term = p_next_term where id = p_school_id;
  get diagnostics v_rows = row_count;
  if v_rows <> 1 then
    raise exception 'Could not advance the term';
  end if;

  return jsonb_build_object('status', 'advanced', 'students_updated', v_updated,
                            'total_carried', v_total, 'skipped_left_school', 0);
end;
$function$;

-- 5. End of Year works out the 3rd Term debts itself (F5, F7) ------------------
--    p_debts is still accepted for older app versions, but no longer used.
create or replace function public.execute_end_of_year_proceedings(p_school_id uuid, p_new_session text, p_new_term text, p_new_classes jsonb, p_promotions jsonb, p_graduations jsonb, p_debts jsonb)
 returns void
 language plpgsql
 set search_path to 'public'
as $function$
declare
  v_class jsonb;
  v_promo jsonb;
  v_grad text;
  v_current_session text;
  v_current_term text;
begin
  select current_session, current_term into v_current_session, v_current_term
    from public.schools where id = p_school_id for update;
  if not found then
    raise exception 'School not found or access denied';
  end if;

  if v_current_session is not distinct from p_new_session then
    return;
  end if;

  if auth.uid() is not null
     and not (public.check_is_tenant_admin(p_school_id) or public.is_super_admin()) then
    raise exception 'Only the school admin can run End of Year';
  end if;
  -- 1st and 2nd Term debts are carried by End of Term; End of Year closes
  -- 3rd Term only (the app already allows it only then).
  if v_current_term is distinct from '3rd Term' then
    raise exception 'End of Year can only be run in 3rd Term';
  end if;

  if jsonb_typeof(p_new_classes) = 'array' then
    for v_class in select * from jsonb_array_elements(p_new_classes)
    loop
      insert into classes (school_id, name, list_order, promotion_criteria)
      values (p_school_id, v_class->>'name', (v_class->>'list_order')::int, v_class->'promotion_criteria');
    end loop;
  end if;

  -- 3rd Term debts, worked out here, before anyone changes class.
  perform set_config('trideta.wallet_write', 'on', true);
  perform set_config('trideta.wallet_reason', jsonb_build_object('reason', 'end_of_year', 'closed_session', v_current_session, 'closed_term', '3rd Term')::text, true);  -- ledger
  update public.students s
     set wallet_balance = coalesce(s.wallet_balance, 0) - b.term_unpaid
    from public.student_term_balances(p_school_id, v_current_session, '3rd Term') b
   where s.id = b.student_id and s.school_id = p_school_id
     and b.term_unpaid > 0
     and s.exited_at is null and s.deleted_at is null;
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
