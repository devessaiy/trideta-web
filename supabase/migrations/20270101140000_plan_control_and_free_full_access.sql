-- Super admin plan control, full access for free-granted schools, and fair
-- early renewals. Changes no school's stored data.

-- 1. The plan a school actually gets: a free-granted school gets the biggest
--    plan (Enterprise, tier_4), whatever plan is stored on it.
create or replace function public.school_effective_tier(p_school_id uuid)
returns text
language sql
stable
security definer
set search_path to 'public'
as $function$
  select case when coalesce(s.is_free_granted, false) then 'tier_4'
              else coalesce(s.subscription_tier, 'tier_1') end
    from public.schools s
   where s.id = p_school_id;
$function$;

revoke execute on function public.school_effective_tier(uuid) from public, anon;
grant execute on function public.school_effective_tier(uuid) to authenticated, service_role;

-- 2. Features follow the plan the school actually gets.
create or replace function public.school_has_feature(p_school_id uuid, p_feature text)
returns boolean
language sql
stable
security definer
set search_path to 'public'
as $function$
  select coalesce((
    select (t.features ->> p_feature)::boolean
      from public.subscription_tiers t
     where t.tier = public.school_effective_tier(p_school_id)), false);
$function$;

-- 3. Super admin moves a school to any plan without a payment. The reason is
--    required and goes into the audit log.
create or replace function public.set_school_tier(p_school_id uuid, p_tier text, p_reason text)
returns void
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_old text;
begin
  if not public.is_super_admin() then
    raise exception 'Only a super admin can change a school''s plan.';
  end if;
  if not exists (select 1 from public.subscription_tiers where tier = p_tier) then
    raise exception 'Unknown plan: %', p_tier;
  end if;
  if nullif(trim(coalesce(p_reason, '')), '') is null then
    raise exception 'Give a reason for the plan change.';
  end if;

  select subscription_tier into v_old from public.schools where id = p_school_id for update;
  if not found then
    raise exception 'School not found.';
  end if;
  if v_old is not distinct from p_tier then
    return;
  end if;

  update public.schools
     set subscription_tier = p_tier,
         status_changed_by = auth.uid(),
         status_changed_at = now(),
         status_change_reason = trim(p_reason)
   where id = p_school_id;

  insert into public.subscription_audit_log (school_id, admin_id, action, previous_value, new_value, reason)
  values (p_school_id, auth.uid(), 'tier_change', v_old, p_tier, trim(p_reason));
end;
$function$;

revoke execute on function public.set_school_tier(uuid, text, text) from public, anon;
grant execute on function public.set_school_tier(uuid, text, text) to authenticated, service_role;

-- 4. Early renewals: when a school pays while its current period is still
--    running, the new period starts after the old expiry, so no paid days are
--    lost. A late or first payment starts from the given start date as before.
create or replace function public.record_manual_payment(p_school_id uuid, p_amount numeric, p_tier text, p_payment_cycle text, p_period_start date, p_period_end date, p_payment_method text, p_reference text default null::text, p_notes text default null::text)
returns uuid
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_payment_id uuid;
  v_old_expiry date;
  v_start date := p_period_start;
  v_end date := p_period_end;
begin
  if not public.is_super_admin() then
    raise exception 'Only a super admin can record manual payments.';
  end if;

  select subscription_expiry_date into v_old_expiry from public.schools where id = p_school_id for update;
  if v_old_expiry is not null and v_old_expiry >= p_period_start then
    v_start := v_old_expiry + 1;
    v_end := v_start + (p_period_end - p_period_start);
  end if;

  insert into public.school_subscription_payments
    (school_id, amount_paid, payment_cycle, tier_paid_for, provider, status,
     subscription_period_start, subscription_period_end, payment_method,
     recorded_by, notes, reference)
  values
    (p_school_id, p_amount, p_payment_cycle, p_tier, 'manual', 'success',
     v_start, v_end, p_payment_method,
     auth.uid(), p_notes, p_reference)
  returning id into v_payment_id;

  update public.schools
  set subscription_status = 'active',
      subscription_tier = p_tier,
      subscription_expiry_date = v_end,
      status_changed_by = auth.uid(),
      status_changed_at = now(),
      status_change_reason = coalesce(p_notes, 'Manual payment recorded')
  where id = p_school_id;

  insert into public.subscription_audit_log (school_id, admin_id, action, new_value, reason)
  values (p_school_id, auth.uid(), 'manual_payment', p_tier || ' / ' || p_amount::text, p_notes);

  return v_payment_id;
end;
$function$;

-- The Paystack check and the Paystack webhook can both apply the same
-- payment, so it is applied once only: the second call changes nothing.
create or replace function public.apply_verified_payment(p_reference text, p_school_id uuid, p_amount numeric, p_tier text, p_period_start date, p_period_end date)
returns void
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_rows int;
  v_old_expiry date;
  v_start date := p_period_start;
  v_end date := p_period_end;
begin
  perform set_config('app.bypass_subscription_protection', 'true', true);

  select subscription_expiry_date into v_old_expiry from public.schools where id = p_school_id for update;

  update public.school_subscription_payments
  set status = 'success', updated_at = now()
  where reference = p_reference and status is distinct from 'success';
  get diagnostics v_rows = row_count;
  if v_rows = 0 then
    return;
  end if;

  if v_old_expiry is not null and v_old_expiry >= p_period_start then
    v_start := v_old_expiry + 1;
    v_end := v_start + (p_period_end - p_period_start);
    update public.school_subscription_payments
       set subscription_period_start = v_start, subscription_period_end = v_end
     where reference = p_reference;
  end if;

  update public.schools
  set subscription_status = 'active',
      subscription_tier = p_tier,
      subscription_expiry_date = v_end,
      status_changed_at = now(),
      status_change_reason = 'Paystack payment verified'
  where id = p_school_id;

  insert into public.subscription_audit_log (school_id, action, new_value, reason)
  values (p_school_id, 'paystack_payment_verified', p_tier || ' / ' || p_amount::text, 'reference: ' || p_reference);
end;
$function$;
