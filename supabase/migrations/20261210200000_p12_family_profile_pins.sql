-- Phase 12: Family profiles with PINs (Netflix-style) on the parent app.
--
-- After a parent logs in they pick a profile: the parent, or one per child.
-- Each profile has a 4-digit PIN and a security question. A child at more
-- than one school (same first + last name under the same parent) is ONE
-- profile that sees quizzes and news from all those schools.
--
-- * PINs and answers are stored only as bcrypt hashes, only on the server,
--   and checked only here. Nobody can read these tables directly; the app
--   uses the functions below, which only work on the caller's own profiles.
-- * 5 wrong PINs lock the profile for 15 minutes; 5 wrong answers to the
--   security question lock it for 30 minutes.
-- * Right answer -> a one-time ticket (10 minutes) to set a new PIN.
-- * Forgot the answer too -> "Ask my school": the school admin approves, the
--   PIN and question are cleared, and the next opening asks for new ones.
-- * app_release.profile_pins: the app shows the picker only when this is on,
--   so Trideta can switch the whole feature on (or back off) without an update.
--
-- Existing data: nothing changed or deleted. New tables, one new column
-- (app_release.profile_pins, default OFF), new functions.

-- 0. The switch -----------------------------------------------------------------
alter table public.app_release
  add column if not exists profile_pins boolean not null default false;

-- 1. Tables ---------------------------------------------------------------------
create table if not exists public.family_profiles (
  id                  uuid primary key default gen_random_uuid(),
  owner_id            uuid not null references auth.users(id) on delete cascade,
  kind                text not null check (kind in ('parent', 'child')),
  name_key            text not null,
  display_name        text not null check (char_length(display_name) <= 120),
  pin_hash            text,
  question            text check (char_length(question) <= 150),
  answer_hash         text,
  failed_pins         int not null default 0,
  failed_answers      int not null default 0,
  locked_until        timestamptz,
  reset_ticket_hash   text,
  reset_ticket_expires timestamptz,
  created_at          timestamptz not null default now(),
  updated_at          timestamptz not null default now(),
  constraint family_profiles_one unique (owner_id, kind, name_key)
);

create table if not exists public.family_profile_students (
  student_id uuid primary key references public.students(id) on delete cascade,
  profile_id uuid not null references public.family_profiles(id) on delete cascade
);
create index if not exists family_profile_students_profile_idx
  on public.family_profile_students (profile_id);

create table if not exists public.family_reset_requests (
  id           uuid primary key default gen_random_uuid(),
  profile_id   uuid not null references public.family_profiles(id) on delete cascade,
  owner_id     uuid not null references auth.users(id) on delete cascade,
  school_ids   uuid[] not null,
  status       text not null default 'pending' check (status in ('pending', 'approved', 'declined')),
  requested_at timestamptz not null default now(),
  reviewed_by  uuid references auth.users(id) on delete set null,
  reviewed_at  timestamptz
);
create unique index if not exists family_reset_requests_one_pending
  on public.family_reset_requests (profile_id) where status = 'pending';
create index if not exists family_reset_requests_schools_idx
  on public.family_reset_requests using gin (school_ids) where status = 'pending';

-- No direct access for anyone: RLS on, no rules, no grants.
alter table public.family_profiles enable row level security;
alter table public.family_profile_students enable row level security;
alter table public.family_reset_requests enable row level security;
revoke all on public.family_profiles, public.family_profile_students, public.family_reset_requests
  from anon, authenticated;

-- 2. Helpers --------------------------------------------------------------------
create or replace function public.family_name_key(p_first text, p_last text)
returns text language sql immutable set search_path to 'public' as $$
  select lower(regexp_replace(btrim(coalesce(p_first, '') || ' ' || coalesce(p_last, '')), '\s+', ' ', 'g'));
$$;

-- The answer is compared ignoring case and extra spaces.
create or replace function public.family_norm_answer(p text)
returns text language sql immutable set search_path to 'public' as $$
  select lower(regexp_replace(btrim(coalesce(p, '')), '\s+', ' ', 'g'));
$$;

-- The caller's profile p_id, locked for update; raises if it is not theirs.
create or replace function public.family_my_profile(p_id uuid)
returns public.family_profiles
language plpgsql security definer set search_path to 'public' as $$
declare f public.family_profiles%rowtype;
begin
  select * into f from public.family_profiles where id = p_id and owner_id = auth.uid() for update;
  if not found then
    raise exception 'Profile not found.';
  end if;
  return f;
end;
$$;
revoke execute on function public.family_my_profile(uuid) from public, anon, authenticated;

-- 3. Profiles -------------------------------------------------------------------
-- Creates missing profiles (parent + one per child name) and links new
-- children, then lists the profiles with their current children.
create or replace function public.my_family_profiles()
returns jsonb
language plpgsql security definer set search_path to 'public' as $$
declare
  uid uuid := auth.uid();
  v_email text := lower(coalesce(auth.jwt() ->> 'email', ''));
  st record;
  v_profile uuid;
  v_parent_name text;
begin
  if uid is null or v_email = '' then
    raise exception 'Please sign in first.';
  end if;
  if not exists (select 1 from public.students s
                  where s.deleted_at is null and lower(s.parent_email) = v_email) then
    return '[]'::jsonb;
  end if;

  select coalesce(nullif(btrim(p.full_name), ''), 'Parent') into v_parent_name
    from public.profiles p where p.id = uid;
  insert into public.family_profiles (owner_id, kind, name_key, display_name)
  values (uid, 'parent', 'parent', coalesce(v_parent_name, 'Parent'))
  on conflict on constraint family_profiles_one do nothing;

  for st in
    select s.id, s.first_name, s.last_name
      from public.students s
     where s.deleted_at is null and lower(s.parent_email) = v_email
       and not exists (select 1 from public.family_profile_students l
                        join public.family_profiles f on f.id = l.profile_id
                       where l.student_id = s.id and f.owner_id = uid)
  loop
    insert into public.family_profiles (owner_id, kind, name_key, display_name)
    values (uid, 'child', public.family_name_key(st.first_name, st.last_name),
            left(case when st.first_name = lower(st.first_name)
                      then initcap(btrim(st.first_name))
                      else btrim(coalesce(st.first_name, 'Child')) end, 120))
    on conflict on constraint family_profiles_one do nothing;
    select id into v_profile from public.family_profiles
     where owner_id = uid and kind = 'child'
       and name_key = public.family_name_key(st.first_name, st.last_name);
    -- A child moved to a new parent email: relink it to this parent.
    insert into public.family_profile_students (student_id, profile_id)
    values (st.id, v_profile)
    on conflict (student_id) do update set profile_id = excluded.profile_id;
  end loop;

  -- The parent first, then children by name; children no longer linked to
  -- this parent (moved to another email) are left out.
  return coalesce((
    select jsonb_agg(x.j order by x.kind_order, x.display_name)
      from (
        select f.display_name,
               case when f.kind = 'parent' then 0 else 1 end as kind_order,
               jsonb_build_object(
                 'id', f.id,
                 'kind', f.kind,
                 'name', f.display_name,
                 'has_pin', f.pin_hash is not null,
                 'locked_until', case when f.locked_until > now() then f.locked_until end,
                 'reset_pending', exists (select 1 from public.family_reset_requests r
                                           where r.profile_id = f.id and r.status = 'pending'),
                 'student_ids', coalesce((
                   select jsonb_agg(s.id order by s.created_at)
                     from public.family_profile_students l
                     join public.students s on s.id = l.student_id
                    where l.profile_id = f.id and s.deleted_at is null
                      and lower(s.parent_email) = v_email), '[]'::jsonb)
               ) as j
          from public.family_profiles f
         where f.owner_id = uid
      ) x
     where x.kind_order = 0 or jsonb_array_length(x.j -> 'student_ids') > 0
  ), '[]'::jsonb);
end;
$$;
revoke execute on function public.my_family_profiles() from public, anon;
grant execute on function public.my_family_profiles() to authenticated;

-- Check a PIN. Returns {ok} or {ok:false, needs_setup} / {ok:false, attempts_left}.
create or replace function public.unlock_family_profile(p_id uuid, p_pin text)
returns jsonb
language plpgsql security definer set search_path to 'public' as $$
declare f public.family_profiles%rowtype;
begin
  f := public.family_my_profile(p_id);
  if f.pin_hash is null then
    return jsonb_build_object('ok', false, 'needs_setup', true);
  end if;
  if f.locked_until > now() then
    raise exception 'Too many wrong tries. Try again in % minute(s).',
      greatest(1, ceil(extract(epoch from (f.locked_until - now())) / 60)::int);
  end if;
  if f.pin_hash = extensions.crypt(coalesce(p_pin, ''), f.pin_hash) then
    update public.family_profiles set failed_pins = 0, locked_until = null where id = f.id;
    return jsonb_build_object('ok', true);
  end if;
  if f.failed_pins + 1 >= 5 then
    update public.family_profiles
       set failed_pins = 0, locked_until = now() + interval '15 minutes', updated_at = now()
     where id = f.id;
    return jsonb_build_object('ok', false, 'attempts_left', 0, 'locked_minutes', 15);
  end if;
  update public.family_profiles set failed_pins = failed_pins + 1 where id = f.id;
  return jsonb_build_object('ok', false, 'attempts_left', 5 - (f.failed_pins + 1));
end;
$$;
revoke execute on function public.unlock_family_profile(uuid, text) from public, anon;
grant execute on function public.unlock_family_profile(uuid, text) to authenticated;

-- Set the PIN and security question. Returns {ok}, or for a wrong current
-- PIN the same answer as unlock_family_profile. Allowed when the profile has no PIN yet
-- (first time, or after the school reset it), with the current PIN, or with
-- the ticket from answering the security question.
create or replace function public.set_family_profile_pin(
  p_id uuid, p_pin text, p_question text, p_answer text,
  p_current_pin text default null, p_ticket text default null)
returns jsonb
language plpgsql security definer set search_path to 'public' as $$
declare
  f public.family_profiles%rowtype;
  v_check jsonb;
begin
  f := public.family_my_profile(p_id);
  if f.pin_hash is not null then
    if p_ticket is not null then
      if f.reset_ticket_hash is null or f.reset_ticket_expires < now()
         or f.reset_ticket_hash <> extensions.crypt(p_ticket, f.reset_ticket_hash) then
        raise exception 'This reset has expired. Answer your security question again.';
      end if;
    else
      -- Same counting and lockout as the unlock screen. A wrong PIN returns
      -- (not raises), so the failed try is kept.
      v_check := public.unlock_family_profile(f.id, coalesce(p_current_pin, ''));
      if not coalesce((v_check ->> 'ok')::boolean, false) then
        return v_check;
      end if;
    end if;
  end if;
  if coalesce(p_pin, '') !~ '^[0-9]{4}$' then
    raise exception 'The PIN must be 4 digits.';
  end if;
  if char_length(btrim(coalesce(p_question, ''))) < 5 or char_length(btrim(p_question)) > 150 then
    raise exception 'Please choose a security question.';
  end if;
  if char_length(public.family_norm_answer(p_answer)) < 2 then
    raise exception 'Please give an answer to your security question.';
  end if;
  update public.family_profiles
     set pin_hash = extensions.crypt(p_pin, extensions.gen_salt('bf', 8)),
         question = btrim(p_question),
         answer_hash = extensions.crypt(public.family_norm_answer(p_answer), extensions.gen_salt('bf', 8)),
         failed_pins = 0, failed_answers = 0, locked_until = null,
         reset_ticket_hash = null, reset_ticket_expires = null,
         updated_at = now()
   where id = f.id;
  -- A new PIN closes any open request to the school.
  update public.family_reset_requests set status = 'declined', reviewed_at = now()
   where profile_id = f.id and status = 'pending';
  return jsonb_build_object('ok', true);
end;
$$;
revoke execute on function public.set_family_profile_pin(uuid, text, text, text, text, text) from public, anon;
grant execute on function public.set_family_profile_pin(uuid, text, text, text, text, text) to authenticated;

create or replace function public.family_profile_question(p_id uuid)
returns text
language plpgsql security definer set search_path to 'public' as $$
declare f public.family_profiles%rowtype;
begin
  f := public.family_my_profile(p_id);
  return f.question;
end;
$$;
revoke execute on function public.family_profile_question(uuid) from public, anon;
grant execute on function public.family_profile_question(uuid) to authenticated;

-- Right answer -> {ok, ticket} (use it within 10 minutes to set a new PIN).
create or replace function public.answer_family_question(p_id uuid, p_answer text)
returns jsonb
language plpgsql security definer set search_path to 'public' as $$
declare
  f public.family_profiles%rowtype;
  v_ticket text;
begin
  f := public.family_my_profile(p_id);
  if f.answer_hash is null then
    raise exception 'This profile has no security question yet.';
  end if;
  if f.locked_until > now() then
    raise exception 'Too many wrong tries. Try again in % minute(s).',
      greatest(1, ceil(extract(epoch from (f.locked_until - now())) / 60)::int);
  end if;
  if f.answer_hash = extensions.crypt(public.family_norm_answer(p_answer), f.answer_hash) then
    v_ticket := encode(extensions.gen_random_bytes(24), 'hex');
    update public.family_profiles
       set failed_answers = 0,
           reset_ticket_hash = extensions.crypt(v_ticket, extensions.gen_salt('bf', 8)),
           reset_ticket_expires = now() + interval '10 minutes'
     where id = f.id;
    return jsonb_build_object('ok', true, 'ticket', v_ticket);
  end if;
  if f.failed_answers + 1 >= 5 then
    update public.family_profiles
       set failed_answers = 0, locked_until = now() + interval '30 minutes'
     where id = f.id;
    return jsonb_build_object('ok', false, 'attempts_left', 0, 'locked_minutes', 30);
  end if;
  update public.family_profiles set failed_answers = failed_answers + 1 where id = f.id;
  return jsonb_build_object('ok', false, 'attempts_left', 5 - (f.failed_answers + 1));
end;
$$;
revoke execute on function public.answer_family_question(uuid, text) from public, anon;
grant execute on function public.answer_family_question(uuid, text) to authenticated;

-- 4. Asking the school ------------------------------------------------------------
-- Goes to the school(s) of the profile's children (for the parent profile:
-- all their children's schools). One open request per profile.
create or replace function public.request_family_reset(p_id uuid)
returns void
language plpgsql security definer set search_path to 'public' as $$
declare
  f public.family_profiles%rowtype;
  v_email text := lower(coalesce(auth.jwt() ->> 'email', ''));
  v_schools uuid[];
begin
  f := public.family_my_profile(p_id);
  if f.pin_hash is null then
    raise exception 'This profile has no PIN yet. Open it to create one.';
  end if;
  if exists (select 1 from public.family_reset_requests where profile_id = f.id and status = 'pending') then
    raise exception 'You have already asked your school. Please wait for the admin.';
  end if;
  select array_agg(distinct s.school_id) into v_schools
    from public.students s
   where s.deleted_at is null and lower(s.parent_email) = v_email
     and (f.kind = 'parent'
          or s.id in (select l.student_id from public.family_profile_students l where l.profile_id = f.id));
  if v_schools is null then
    raise exception 'No school found for this profile.';
  end if;
  insert into public.family_reset_requests (profile_id, owner_id, school_ids)
  values (f.id, auth.uid(), v_schools);
end;
$$;
revoke execute on function public.request_family_reset(uuid) from public, anon;
grant execute on function public.request_family_reset(uuid) to authenticated;

-- Admin: open requests for their school, with who is asking.
create or replace function public.school_family_reset_requests()
returns jsonb
language sql stable security definer set search_path to 'public' as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', r.id,
           'kind', f.kind,
           'profile_name', f.display_name,
           'parent_name', coalesce(p.full_name, ''),
           'parent_email', u.email,
           'requested_at', r.requested_at,
           'students', coalesce((
             select jsonb_agg(jsonb_build_object(
                      'name', btrim(coalesce(s.first_name, '') || ' ' || coalesce(s.last_name, '')),
                      'admission_no', s.admission_no,
                      'class_level', s.class_level,
                      'passport_url', s.passport_url) order by s.first_name)
               from public.students s
              where s.school_id = public.get_my_admin_school_id()
                and s.deleted_at is null
                and lower(s.parent_email) = lower(u.email)
                and (f.kind = 'parent'
                     or s.id in (select l.student_id from public.family_profile_students l
                                  where l.profile_id = f.id))), '[]'::jsonb)
         ) order by r.requested_at), '[]'::jsonb)
    from public.family_reset_requests r
    join public.family_profiles f on f.id = r.profile_id
    join auth.users u on u.id = r.owner_id
    left join public.profiles p on p.id = r.owner_id
   where r.status = 'pending'
     and public.get_my_admin_school_id() is not null
     and public.get_my_admin_school_id() = any (r.school_ids);
$$;
revoke execute on function public.school_family_reset_requests() from public, anon;
grant execute on function public.school_family_reset_requests() to authenticated;

-- Admin: approve (clears the PIN and question; the next opening asks for new
-- ones) or decline.
create or replace function public.decide_family_reset(p_request uuid, p_approve boolean)
returns text
language plpgsql security definer set search_path to 'public' as $$
declare r public.family_reset_requests%rowtype;
begin
  select * into r from public.family_reset_requests where id = p_request for update;
  if not found or r.status <> 'pending' then
    raise exception 'This request has already been answered.';
  end if;
  if not (public.is_super_admin()
          or coalesce(public.get_my_admin_school_id() = any (r.school_ids), false)) then
    raise exception 'Not allowed.';
  end if;
  update public.family_reset_requests
     set status = case when p_approve then 'approved' else 'declined' end,
         reviewed_by = auth.uid(), reviewed_at = now()
   where id = r.id;
  if p_approve then
    update public.family_profiles
       set pin_hash = null, question = null, answer_hash = null,
           failed_pins = 0, failed_answers = 0, locked_until = null,
           reset_ticket_hash = null, reset_ticket_expires = null, updated_at = now()
     where id = r.profile_id;
  end if;
  return case when p_approve then 'approved' else 'declined' end;
end;
$$;
revoke execute on function public.decide_family_reset(uuid, boolean) from public, anon;
grant execute on function public.decide_family_reset(uuid, boolean) to authenticated;

-- ROLLBACK
-- drop function public.decide_family_reset(uuid, boolean);
-- drop function public.school_family_reset_requests();
-- drop function public.request_family_reset(uuid);
-- drop function public.answer_family_question(uuid, text);
-- drop function public.family_profile_question(uuid);
-- drop function public.set_family_profile_pin(uuid, text, text, text, text, text);
-- drop function public.unlock_family_profile(uuid, text);
-- drop function public.my_family_profiles();
-- drop function public.family_my_profile(uuid);
-- drop function public.family_norm_answer(text); drop function public.family_name_key(text, text);
-- drop table public.family_reset_requests, public.family_profile_students, public.family_profiles;
-- alter table public.app_release drop column profile_pins;
