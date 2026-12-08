-- APPLIED to live 2026-12-08 (simulated first: repeated number gets -2, -3; blank gets a generated number; a retried request returns the same receipt).
-- PHASE 2 / 07: every receipt number is unique within its school.
-- Owner approved all Phase 2 fixes on 2026-12-08.
--
-- Today: the app makes a receipt number from the last 8 digits of the clock
-- (REC-12345678), which repeat every ~28 hours, and nothing stops two
-- payments sharing a number. Live: 0 repeats among 1,383 payments.
-- After: when a new payment's number is blank or already used in that school,
-- the database adds a short suffix (REC-12345678-2). The receipt screen shows
-- the saved number, so the printed receipt always matches the record.
-- No existing row is changed.

create or replace function public.ensure_unique_receipt_no()
returns trigger language plpgsql security definer set search_path to 'public' as $$
declare
  v_base text;
  v_n    int := 1;
begin
  v_base := nullif(trim(coalesce(new.receipt_no, '')), '');
  if v_base is null then
    v_base := 'REC-' || to_char(now(), 'YYMMDD') || '-' || upper(substr(md5(gen_random_uuid()::text), 1, 6));
  end if;
  -- Two payments with the same number in the same school wait for each other.
  perform pg_advisory_xact_lock(hashtext(new.school_id::text || '|' || v_base));
  new.receipt_no := v_base;
  while exists (select 1 from public.transactions
                 where school_id = new.school_id and receipt_no = new.receipt_no) loop
    v_n := v_n + 1;
    new.receipt_no := v_base || '-' || v_n;
  end loop;
  return new;
end;
$$;
revoke execute on function public.ensure_unique_receipt_no() from public, anon, authenticated;

-- Named to run before the overpayment trigger, which records the receipt no.
create trigger trg_a_unique_receipt_no
  before insert on public.transactions
  for each row execute function public.ensure_unique_receipt_no();

create unique index if not exists transactions_school_receipt_no_key
  on public.transactions (school_id, receipt_no);
