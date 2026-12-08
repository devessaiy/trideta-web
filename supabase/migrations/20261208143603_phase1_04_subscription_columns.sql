-- PHASE 1 / 04: subscription protection (C8)
-- APPLIED to live 2026-12-08 (migration 20261208143603) with owner approval. One function change. No data changes.
--
-- Today a school Admin can give their own school free access
-- (is_free_granted) or move their expiry date forward
-- (subscription_expiry_date) by editing the school row. After this, only a
-- Trideta super admin, or the payment functions that already set the bypass
-- flag (Paystack verification, nightly expiry job), can change them.
-- Checked: no school-admin screen writes these columns. The super-admin
-- screens use set_free_granted / record_manual_payment, which keep working.

create or replace function public.protect_school_subscription_columns()
returns trigger
language plpgsql
security definer
set search_path to 'public'
as $function$
begin
  if not public.is_super_admin()
     and coalesce(current_setting('app.bypass_subscription_protection', true), 'false') <> 'true'
  then
    if new.subscription_status is distinct from old.subscription_status
       or new.subscription_tier is distinct from old.subscription_tier
       or new.admin_notes is distinct from old.admin_notes
       or new.is_free_granted is distinct from old.is_free_granted
       or new.subscription_expiry_date is distinct from old.subscription_expiry_date
       or new.status_changed_by is distinct from old.status_changed_by
       or new.status_changed_at is distinct from old.status_changed_at
       or new.status_change_reason is distinct from old.status_change_reason
    then
      raise exception 'Only a Trideta super admin can change subscription status, tier, expiry, free access, or admin notes.';
    end if;
  end if;
  return new;
end;
$function$;

-- ============================================================================
-- ROLLBACK (restores the exact live definition from 2026-12-08)
-- ============================================================================
-- create or replace function public.protect_school_subscription_columns()
--  returns trigger language plpgsql security definer set search_path to 'public'
-- as $function$
-- begin
--   if not public.is_super_admin()
--      and coalesce(current_setting('app.bypass_subscription_protection', true), 'false') <> 'true'
--   then
--     if new.subscription_status is distinct from old.subscription_status
--        or new.subscription_tier is distinct from old.subscription_tier
--        or new.admin_notes is distinct from old.admin_notes
--     then
--       raise exception 'Only a Trideta super admin can change subscription status, tier, or admin notes.';
--     end if;
--   end if;
--   return new;
-- end;
-- $function$;
