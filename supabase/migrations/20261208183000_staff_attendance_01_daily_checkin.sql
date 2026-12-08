-- APPLIED to live 2026-12-08 (after a rolled-back simulation on live data: all 17 checks passed). Every school starts switched off.
-- STAFF ATTENDANCE 01: daily check-in and check-out for staff (Premium).
-- Built switched OFF: a school can use it only after (1) it is on Premium or
-- Enterprise and (2) a Trideta super admin presses Activate for that school.
-- Design: docs/teacher-attendance-proposal.md. Lesson attendance is not part
-- of this file.
--
-- Three ways to check in, the school admin picks which are allowed:
--   gate   : an admin, principal or bursar scans the staff ID card QR.
--   screen : a spare device shows a QR that changes every 20 seconds; the
--            staff member scans it with their own phone.
--   self   : the staff member taps Check in; every such record is flagged.
-- Everywhere: the time is the server's, closed days (off days, holidays) are
-- refused, one phone per staff member (a new phone needs the admin), and
-- staff can't write their own records directly; admin corrections need a
-- reason and keep the original time.
-- No existing row is changed, except adding the 'staff_attendance' flag to the
-- Premium and Enterprise plan definitions.

-- 1. Switches and settings ------------------------------------------------------
alter table public.schools
  add column if not exists staff_attendance_enabled boolean not null default false,
  add column if not exists staff_attendance_settings jsonb;

update public.subscription_tiers
   set features = coalesce(features, '{}'::jsonb) || '{"staff_attendance": true}'::jsonb
 where tier in ('tier_3', 'tier_4');

-- Settings: {"modes": ["gate","screen","self"], "start_time": "08:00"}
create or replace function public.valid_staff_attendance_settings(p jsonb)
returns boolean language sql immutable set search_path to 'public' as $$
  select p is null or (
    jsonb_typeof(p) = 'object'
    and jsonb_typeof(p -> 'modes') = 'array'
    and jsonb_array_length(p -> 'modes') between 1 and 3
    and not exists (select 1 from jsonb_array_elements_text(p -> 'modes') m
                     where m not in ('gate', 'screen', 'self'))
    and coalesce(p ->> 'start_time', '08:00') ~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'
  );
$$;

create or replace function public.guard_staff_attendance_switch()
returns trigger language plpgsql security definer set search_path to 'public' as $$
begin
  if not public.valid_staff_attendance_settings(new.staff_attendance_settings) then
    raise exception 'The staff attendance settings are not valid.';
  end if;
  if auth.uid() is null or public.is_super_admin() then
    return new;
  end if;
  if new.staff_attendance_enabled is distinct from old.staff_attendance_enabled then
    raise exception 'Only Trideta can activate staff attendance for a school.';
  end if;
  if new.staff_attendance_settings is distinct from old.staff_attendance_settings
     and not public.school_has_feature(new.id, 'staff_attendance') then
    raise exception 'PREMIUM_REQUIRED: Staff attendance is available on the Premium and Enterprise plans.';
  end if;
  return new;
end;
$$;
revoke execute on function public.guard_staff_attendance_switch() from public, anon, authenticated;

create trigger trg_guard_staff_attendance_switch
  before update on public.schools
  for each row execute function public.guard_staff_attendance_switch();

-- 2. Tables ----------------------------------------------------------------------
create table public.staff_attendance (
  id                uuid primary key default gen_random_uuid(),
  school_id         uuid not null references public.schools(id) on delete cascade,
  staff_id          uuid not null references public.profiles(id) on delete cascade,
  day               date not null,
  check_in_at       timestamptz,
  check_in_method   text check (check_in_method in ('gate', 'screen', 'self', 'admin')),
  check_in_by       uuid,
  check_out_at      timestamptz,
  check_out_method  text check (check_out_method in ('gate', 'screen', 'self', 'admin')),
  check_out_by      uuid,
  flags             text[] not null default '{}',
  review_status     text check (review_status in ('accepted', 'rejected')),
  reviewed_by       uuid,
  reviewed_at       timestamptz,
  original_check_in_at  timestamptz,
  original_check_out_at timestamptz,
  corrected_by      uuid,
  corrected_at      timestamptz,
  correction_reason text,
  created_at        timestamptz not null default now(),
  unique (school_id, staff_id, day)
);
create index staff_attendance_school_day on public.staff_attendance (school_id, day);

-- The phone each staff member checks in with.
create table public.staff_devices (
  staff_id    uuid not null references public.profiles(id) on delete cascade,
  device_id   text not null check (length(device_id) between 16 and 100),
  school_id   uuid not null references public.schools(id) on delete cascade,
  status      text not null check (status in ('approved', 'pending', 'rejected', 'replaced')),
  created_at  timestamptz not null default now(),
  decided_by  uuid,
  decided_at  timestamptz,
  primary key (staff_id, device_id)
);
create unique index staff_devices_one_approved on public.staff_devices (staff_id) where status = 'approved';

-- The random code on each staff ID card (not the name: it can't be guessed).
create table public.staff_cards (
  staff_id   uuid primary key references public.profiles(id) on delete cascade,
  school_id  uuid not null references public.schools(id) on delete cascade,
  code       text not null unique,
  created_at timestamptz not null default now()
);

-- The secret behind each school's check-in screen. Nobody reads this table;
-- only the functions below use it.
create table public.staff_checkin_screens (
  school_id  uuid primary key references public.schools(id) on delete cascade,
  key_hash   text not null unique,
  secret     bytea not null,
  created_by uuid,
  created_at timestamptz not null default now()
);

alter table public.staff_attendance      enable row level security;
alter table public.staff_devices         enable row level security;
alter table public.staff_cards           enable row level security;
alter table public.staff_checkin_screens enable row level security;

-- Read only; every write goes through the functions below.
create policy "Managers and the staff member see attendance" on public.staff_attendance
  for select to authenticated
  using (public.is_super_admin()
         or staff_id = auth.uid()
         or (school_id = public.get_my_school_id() and public.my_role() in ('admin', 'principal')));
create policy "Managers and the staff member see devices" on public.staff_devices
  for select to authenticated
  using (public.is_super_admin()
         or staff_id = auth.uid()
         or (school_id = public.get_my_school_id() and public.my_role() in ('admin', 'principal')));
create policy "Managers and the staff member see card codes" on public.staff_cards
  for select to authenticated
  using (public.is_super_admin()
         or staff_id = auth.uid()
         or (school_id = public.get_my_school_id() and public.my_role() in ('admin', 'principal')));

-- 3. Helpers -----------------------------------------------------------------------
create or replace function public.staff_attendance_active(p_school_id uuid)
returns boolean language sql stable security definer set search_path to 'public' as $$
  select coalesce((select s.staff_attendance_enabled from public.schools s where s.id = p_school_id), false)
     and public.school_has_feature(p_school_id, 'staff_attendance')
     and public.school_can_write(p_school_id);
$$;

create or replace function public.staff_attendance_modes(p_school_id uuid)
returns text[] language sql stable security definer set search_path to 'public' as $$
  select coalesce(
    (select array_agg(m) from public.schools s,
            jsonb_array_elements_text(s.staff_attendance_settings -> 'modes') m
      where s.id = p_school_id),
    array['gate', 'screen']);
$$;

-- The school's date and time (Nigeria).
create or replace function public.school_local_now()
returns timestamp language sql stable as $$
  select now() at time zone 'Africa/Lagos';
$$;

-- Why the school is closed today, or null when it is open.
create or replace function public.school_closed_reason(p_school_id uuid)
returns text language sql stable security definer set search_path to 'public' as $$
  select case
    when coalesce(s.is_on_holiday, false) then 'The school is on holiday.'
    when coalesce(s.off_days, '[]'::jsonb) ? trim(to_char(public.school_local_now(), 'FMDay'))
      then 'Today is not a school day.'
  end
  from public.schools s where s.id = p_school_id;
$$;

create or replace function public.staff_attendance_roles()
returns text[] language sql immutable as $$
  select array['teacher', 'bursar', 'finance', 'principal'];
$$;

-- Records a check-in or check-out (internal).
create or replace function public.staff_attendance_record(
  p_school_id uuid, p_staff_id uuid, p_action text, p_method text, p_by uuid, p_flags text[])
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare
  v_day date := public.school_local_now()::date;
  r public.staff_attendance;
begin
  perform pg_advisory_xact_lock(hashtext('staffatt|' || p_staff_id || '|' || v_day));
  select * into r from public.staff_attendance
   where school_id = p_school_id and staff_id = p_staff_id and day = v_day;

  if p_action = 'in' then
    if found and r.check_in_at is not null then
      return jsonb_build_object('status', 'already_in', 'check_in_at', r.check_in_at);
    end if;
    insert into public.staff_attendance (school_id, staff_id, day, check_in_at, check_in_method, check_in_by, flags)
    values (p_school_id, p_staff_id, v_day, now(), p_method, p_by, coalesce(p_flags, '{}'))
    on conflict (school_id, staff_id, day) do update
      set check_in_at = excluded.check_in_at, check_in_method = excluded.check_in_method,
          check_in_by = excluded.check_in_by,
          flags = (select array(select distinct unnest(staff_attendance.flags || excluded.flags)))
    returning * into r;
    return jsonb_build_object('status', 'checked_in', 'check_in_at', r.check_in_at);
  elsif p_action = 'out' then
    if not found or r.check_in_at is null then
      raise exception 'NOT_CHECKED_IN: You have not checked in today, so you can''t check out.';
    end if;
    if r.check_out_at is not null then
      return jsonb_build_object('status', 'already_out', 'check_out_at', r.check_out_at);
    end if;
    update public.staff_attendance
       set check_out_at = now(), check_out_method = p_method, check_out_by = p_by,
           flags = (select array(select distinct unnest(flags || coalesce(p_flags, '{}'))))
     where id = r.id
    returning * into r;
    return jsonb_build_object('status', 'checked_out', 'check_out_at', r.check_out_at);
  end if;
  raise exception 'Unknown action';
end;
$$;
revoke execute on function public.staff_attendance_record(uuid, uuid, text, text, uuid, text[]) from public, anon, authenticated;

-- 4. Check-in screen -------------------------------------------------------------------
-- The admin sets up a screen: returns a pairing key shown once as a QR. Setting
-- up again replaces the key, so any old screen stops working.
create or replace function public.create_checkin_screen_key()
returns text language plpgsql security definer set search_path to 'public' as $$
declare
  v_school uuid;
  v_key text := encode(extensions.gen_random_bytes(24), 'hex');
begin
  select school_id into v_school from public.profiles
   where id = auth.uid() and lower(role) = 'admin';
  if v_school is null then raise exception 'Only the school admin can set up a check-in screen.'; end if;
  if not public.staff_attendance_active(v_school) then
    raise exception 'STAFF_ATTENDANCE_OFF: Staff attendance is not active for your school.';
  end if;
  insert into public.staff_checkin_screens (school_id, key_hash, secret, created_by)
  values (v_school, encode(extensions.digest(v_key, 'sha256'), 'hex'), extensions.gen_random_bytes(32), auth.uid())
  on conflict (school_id) do update
    set key_hash = excluded.key_hash, secret = excluded.secret,
        created_by = excluded.created_by, created_at = now();
  return 'TRDKIOSK:' || v_key;
end;
$$;
revoke execute on function public.create_checkin_screen_key() from public, anon;
grant execute on function public.create_checkin_screen_key() to authenticated;

create or replace function public.revoke_checkin_screens()
returns void language plpgsql security definer set search_path to 'public' as $$
declare v_school uuid;
begin
  select school_id into v_school from public.profiles where id = auth.uid() and lower(role) = 'admin';
  if v_school is null then raise exception 'Only the school admin can do this.'; end if;
  delete from public.staff_checkin_screens where school_id = v_school;
end;
$$;
revoke execute on function public.revoke_checkin_screens() from public, anon;
grant execute on function public.revoke_checkin_screens() to authenticated;

create or replace function public.checkin_code_for(p_school_id uuid, p_secret bytea, p_window bigint)
returns text language sql immutable set search_path to 'public' as $$
  select 'TRDCHK:' || p_school_id || ':' || p_window || ':'
         || left(encode(extensions.hmac(convert_to(p_school_id || ':' || p_window, 'UTF8'), p_secret, 'sha256'), 'hex'), 16);
$$;
revoke execute on function public.checkin_code_for(uuid, bytea, bigint) from public, anon, authenticated;

-- Called by the check-in screen (no login; the pairing key is the proof).
create or replace function public.checkin_screen_code(p_key text)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $$
declare
  s public.staff_checkin_screens;
  v_window bigint := floor(extract(epoch from now()) / 20);
  v_name text;
  v_closed text;
begin
  select * into s from public.staff_checkin_screens
   where key_hash = encode(extensions.digest(replace(coalesce(p_key, ''), 'TRDKIOSK:', ''), 'sha256'), 'hex');
  if not found then return jsonb_build_object('status', 'revoked'); end if;
  select name into v_name from public.schools where id = s.school_id;
  if not public.staff_attendance_active(s.school_id) then
    return jsonb_build_object('status', 'inactive', 'school_name', v_name);
  end if;
  v_closed := public.school_closed_reason(s.school_id);
  if v_closed is not null then
    return jsonb_build_object('status', 'closed', 'reason', v_closed, 'school_name', v_name);
  end if;
  return jsonb_build_object(
    'status', 'ok',
    'school_name', v_name,
    'code', public.checkin_code_for(s.school_id, s.secret, v_window),
    'seconds_left', 20 - (floor(extract(epoch from now()))::bigint % 20));
end;
$$;
revoke execute on function public.checkin_screen_code(text) from public;
grant execute on function public.checkin_screen_code(text) to anon, authenticated;

-- 5. Staff check in / out with their own phone (screen or self) -------------------------
create or replace function public.staff_check(p_action text, p_method text, p_code text, p_device_id text)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare
  me public.profiles;
  v_closed text;
  v_parts text[];
  v_window bigint := floor(extract(epoch from now()) / 20);
  v_secret bytea;
  v_ok boolean := false;
  v_flags text[] := '{}';
  v_has_device boolean;
begin
  select * into me from public.profiles where id = auth.uid();
  if me.id is null or lower(coalesce(me.role, '')) <> all (public.staff_attendance_roles())
     or coalesce(me.is_suspended, false) then
    raise exception 'Only school staff can check in.';
  end if;
  if not public.staff_attendance_active(me.school_id) then
    raise exception 'STAFF_ATTENDANCE_OFF: Staff attendance is not active for your school.';
  end if;
  v_closed := public.school_closed_reason(me.school_id);
  if v_closed is not null then raise exception 'SCHOOL_CLOSED: %', v_closed; end if;
  if p_method not in ('screen', 'self') or not (p_method = any (public.staff_attendance_modes(me.school_id))) then
    raise exception 'METHOD_NOT_ALLOWED: Your school does not allow this way of checking in.';
  end if;

  if p_method = 'screen' then
    v_parts := string_to_array(coalesce(p_code, ''), ':');
    if array_length(v_parts, 1) <> 4 or v_parts[1] <> 'TRDCHK' or v_parts[2] <> me.school_id::text
       or v_parts[3] !~ '^[0-9]{1,12}$' then
      raise exception 'BAD_CODE: This is not your school''s check-in code.';
    end if;
    select secret into v_secret from public.staff_checkin_screens where school_id = me.school_id;
    if v_secret is not null and v_parts[3]::bigint between v_window - 2 and v_window then
      v_ok := public.checkin_code_for(me.school_id, v_secret, v_parts[3]::bigint) = p_code;
    end if;
    if not v_ok then
      raise exception 'CODE_EXPIRED: This code has expired. Scan the code on the check-in screen again.';
    end if;
  else
    v_flags := array['self_check'];
  end if;

  -- One phone per staff member.
  if p_device_id is null or length(p_device_id) not between 16 and 100 then
    raise exception 'This phone could not be identified.';
  end if;
  select exists (select 1 from public.staff_devices where staff_id = me.id and status = 'approved')
    into v_has_device;
  if not v_has_device then
    insert into public.staff_devices (staff_id, device_id, school_id, status)
    values (me.id, p_device_id, me.school_id, 'approved')
    on conflict (staff_id, device_id) do update set status = 'approved';
  elsif not exists (select 1 from public.staff_devices
                     where staff_id = me.id and device_id = p_device_id and status = 'approved') then
    insert into public.staff_devices (staff_id, device_id, school_id, status)
    values (me.id, p_device_id, me.school_id, 'pending')
    on conflict (staff_id, device_id) do nothing;
    -- Returned, not raised: an error would undo the approval request above.
    return jsonb_build_object('status', 'device_not_approved',
      'message', 'This is not the phone you check in with. Your admin has been asked to approve it.');
  end if;

  return public.staff_attendance_record(me.school_id, me.id, p_action, p_method, me.id, v_flags);
end;
$$;
revoke execute on function public.staff_check(text, text, text, text) from public, anon;
grant execute on function public.staff_check(text, text, text, text) to authenticated;

-- 6. Gate scan: a manager scans a staff ID card --------------------------------------
create or replace function public.staff_gate_scan(p_card_code text, p_action text)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare
  me public.profiles;
  v_staff public.profiles;
  v_closed text;
  v_res jsonb;
begin
  select * into me from public.profiles where id = auth.uid();
  if me.id is null or lower(coalesce(me.role, '')) not in ('admin', 'principal', 'bursar', 'finance')
     or coalesce(me.is_suspended, false) then
    raise exception 'Only the admin, principal or bursar can scan staff cards.';
  end if;
  if not public.staff_attendance_active(me.school_id) then
    raise exception 'STAFF_ATTENDANCE_OFF: Staff attendance is not active for your school.';
  end if;
  if not ('gate' = any (public.staff_attendance_modes(me.school_id))) then
    raise exception 'METHOD_NOT_ALLOWED: Your school does not use gate scanning.';
  end if;
  v_closed := public.school_closed_reason(me.school_id);
  if v_closed is not null then raise exception 'SCHOOL_CLOSED: %', v_closed; end if;

  select p.* into v_staff from public.staff_cards c join public.profiles p on p.id = c.staff_id
   where c.code = trim(coalesce(p_card_code, '')) and c.school_id = me.school_id;
  if v_staff.id is null then
    raise exception 'UNKNOWN_CARD: This is not a staff card of your school.';
  end if;
  if v_staff.id = me.id then
    raise exception 'OWN_CARD: You can''t record your own attendance. Ask another manager to scan your card.';
  end if;
  if lower(coalesce(v_staff.role, '')) <> all (public.staff_attendance_roles()) then
    raise exception 'UNKNOWN_CARD: This card''s owner is not on the staff register.';
  end if;

  v_res := public.staff_attendance_record(me.school_id, v_staff.id, p_action, 'gate', me.id, '{}');
  return v_res || jsonb_build_object('staff_name', v_staff.full_name, 'passport_url', v_staff.passport_url);
end;
$$;
revoke execute on function public.staff_gate_scan(text, text) from public, anon;
grant execute on function public.staff_gate_scan(text, text) to authenticated;

-- 7. Staff card codes (created on first request) ----------------------------------------
create or replace function public.staff_card_codes()
returns table (staff_id uuid, full_name text, role text, designation text, passport_url text, code text)
language plpgsql security definer set search_path to 'public' as $$
declare v_school uuid;
begin
  select p.school_id into v_school from public.profiles p
   where p.id = auth.uid() and lower(p.role) in ('admin', 'principal');
  if v_school is null then raise exception 'Only the admin or principal can print staff cards.'; end if;
  if not public.staff_attendance_active(v_school) then
    raise exception 'STAFF_ATTENDANCE_OFF: Staff attendance is not active for your school.';
  end if;
  insert into public.staff_cards (staff_id, school_id, code)
  select p.id, v_school, 'TRDSTF-' || upper(encode(extensions.gen_random_bytes(6), 'hex'))
    from public.profiles p
   where p.school_id = v_school and lower(p.role) = any (public.staff_attendance_roles())
     and not exists (select 1 from public.staff_cards c where c.staff_id = p.id)
  on conflict do nothing;
  return query
    select p.id, p.full_name, lower(p.role), p.designation, p.passport_url, c.code
      from public.profiles p join public.staff_cards c on c.staff_id = p.id
     where p.school_id = v_school and lower(p.role) = any (public.staff_attendance_roles())
     order by p.full_name;
end;
$$;
revoke execute on function public.staff_card_codes() from public, anon;
grant execute on function public.staff_card_codes() to authenticated;

-- 8. Admin tools ------------------------------------------------------------------------
create or replace function public.decide_staff_device(p_staff_id uuid, p_device_id text, p_approve boolean)
returns void language plpgsql security definer set search_path to 'public' as $$
declare v_school uuid;
begin
  select school_id into v_school from public.profiles where id = auth.uid() and lower(role) = 'admin';
  if v_school is null or not exists (select 1 from public.staff_devices
                                      where staff_id = p_staff_id and device_id = p_device_id and school_id = v_school) then
    raise exception 'Only the school admin can approve phones for staff attendance.';
  end if;
  if p_approve then
    update public.staff_devices set status = 'replaced', decided_by = auth.uid(), decided_at = now()
     where staff_id = p_staff_id and status = 'approved' and device_id <> p_device_id;
  end if;
  update public.staff_devices
     set status = case when p_approve then 'approved' else 'rejected' end,
         decided_by = auth.uid(), decided_at = now()
   where staff_id = p_staff_id and device_id = p_device_id;
end;
$$;
revoke execute on function public.decide_staff_device(uuid, text, boolean) from public, anon;
grant execute on function public.decide_staff_device(uuid, text, boolean) to authenticated;

-- Correct (or create) a day's record. The reason is kept, and so is the first
-- recorded time.
create or replace function public.correct_staff_attendance(
  p_staff_id uuid, p_day date, p_check_in_at timestamptz, p_check_out_at timestamptz, p_reason text)
returns void language plpgsql security definer set search_path to 'public' as $$
declare v_school uuid;
begin
  select school_id into v_school from public.profiles where id = auth.uid() and lower(role) = 'admin';
  if v_school is null or not exists (select 1 from public.profiles where id = p_staff_id and school_id = v_school) then
    raise exception 'Only the school admin can correct staff attendance.';
  end if;
  if length(trim(coalesce(p_reason, ''))) < 3 then
    raise exception 'Give a reason for the correction.';
  end if;
  if p_check_out_at is not null and (p_check_in_at is null or p_check_out_at < p_check_in_at) then
    raise exception 'The check-out time must be after the check-in time.';
  end if;
  insert into public.staff_attendance as a (school_id, staff_id, day, check_in_at, check_in_method, check_in_by,
                                            check_out_at, check_out_method, check_out_by,
                                            corrected_by, corrected_at, correction_reason)
  values (v_school, p_staff_id, p_day, p_check_in_at, case when p_check_in_at is not null then 'admin' end, auth.uid(),
          p_check_out_at, case when p_check_out_at is not null then 'admin' end, auth.uid(),
          auth.uid(), now(), trim(p_reason))
  on conflict (school_id, staff_id, day) do update
    set original_check_in_at  = coalesce(a.original_check_in_at, a.check_in_at),
        original_check_out_at = coalesce(a.original_check_out_at, a.check_out_at),
        check_in_at  = excluded.check_in_at,
        check_in_method = case when excluded.check_in_at is distinct from a.check_in_at then 'admin' else a.check_in_method end,
        check_out_at = excluded.check_out_at,
        check_out_method = case when excluded.check_out_at is distinct from a.check_out_at then 'admin' else a.check_out_method end,
        corrected_by = auth.uid(), corrected_at = now(), correction_reason = trim(p_reason);
end;
$$;
revoke execute on function public.correct_staff_attendance(uuid, date, timestamptz, timestamptz, text) from public, anon;
grant execute on function public.correct_staff_attendance(uuid, date, timestamptz, timestamptz, text) to authenticated;

create or replace function public.review_staff_attendance(p_id uuid, p_accept boolean)
returns void language plpgsql security definer set search_path to 'public' as $$
declare v_school uuid;
begin
  select school_id into v_school from public.profiles where id = auth.uid() and lower(role) = 'admin';
  update public.staff_attendance
     set review_status = case when p_accept then 'accepted' else 'rejected' end,
         reviewed_by = auth.uid(), reviewed_at = now()
   where id = p_id and school_id = v_school;
  if not found then raise exception 'Only the school admin can review staff attendance.'; end if;
end;
$$;
revoke execute on function public.review_staff_attendance(uuid, boolean) from public, anon;
grant execute on function public.review_staff_attendance(uuid, boolean) to authenticated;

-- 9. What the app needs to show the right buttons -------------------------------------
create or replace function public.staff_attendance_status()
returns jsonb language plpgsql stable security definer set search_path to 'public' as $$
declare
  me public.profiles;
  r public.staff_attendance;
  s public.schools;
begin
  select * into me from public.profiles where id = auth.uid();
  if me.id is null then return jsonb_build_object('active', false); end if;
  select * into s from public.schools where id = me.school_id;
  select * into r from public.staff_attendance
   where staff_id = me.id and day = public.school_local_now()::date;
  return jsonb_build_object(
    'active', public.staff_attendance_active(me.school_id),
    'enabled', coalesce(s.staff_attendance_enabled, false),
    'premium', public.school_has_feature(me.school_id, 'staff_attendance'),
    'modes', to_jsonb(public.staff_attendance_modes(me.school_id)),
    'start_time', coalesce(s.staff_attendance_settings ->> 'start_time', '08:00'),
    'closed_reason', public.school_closed_reason(me.school_id),
    'is_staff', lower(coalesce(me.role, '')) = any (public.staff_attendance_roles()),
    'today', jsonb_build_object('check_in_at', r.check_in_at, 'check_out_at', r.check_out_at),
    'school_today', public.school_local_now()::date);
end;
$$;
revoke execute on function public.staff_attendance_status() from public, anon;
grant execute on function public.staff_attendance_status() to authenticated;

-- Helpers are not called directly by the app.
revoke execute on function public.staff_attendance_modes(uuid) from public, anon;
revoke execute on function public.school_closed_reason(uuid) from public, anon;
revoke execute on function public.staff_attendance_active(uuid) from public, anon;
