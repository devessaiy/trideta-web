-- Phase 13: blocking with a reason, and appeals.
--
-- * Trideta (super admin) blocks a user with a written reason. Blocking still
--   sets profiles.is_suspended, so the existing trigger still stops the login
--   at the server (auth ban) exactly as today.
-- * A blocked user cannot log in, so they cannot use a session to read the
--   reason. Instead, after the login is refused as blocked, the app sends the
--   email + password they just typed to blocked_account_status(); the
--   database checks the password against the account itself and returns the
--   reason. This only ever works for accounts that are blocked right now, and
--   only 5 wrong passwords per email per hour are allowed, so it cannot be
--   used to guess passwords of normal accounts.
-- * With the same email + password the blocked user can send one appeal at a
--   time. Trideta reads it and unblocks (accept) or keeps the block (decline,
--   with a note the user sees).
-- * A school admin can no longer lift a block that Trideta made.
--
-- Existing data: nothing changed or deleted. Three new columns on profiles
-- (empty), two new tables, new functions, and the existing privilege trigger
-- is extended.

-- 1. Who blocked, when and why ---------------------------------------------------
alter table public.profiles
  add column if not exists suspension_reason text check (char_length(suspension_reason) <= 500),
  add column if not exists suspended_at timestamptz,
  add column if not exists suspended_by uuid references auth.users(id) on delete set null;

-- Users and school admins cannot write these three columns; only Trideta
-- (directly or through owner_set_user_block). A block made by Trideta can only
-- be lifted by Trideta.
create or replace function public.protect_profile_privilege_columns()
returns trigger
language plpgsql
security definer
set search_path to 'public'
as $function$
begin
  if auth.uid() = old.id and not public.is_super_admin() then
    if new.role is distinct from old.role
       or new.school_id is distinct from old.school_id
       or new.is_suspended is distinct from old.is_suspended
    then
      raise exception 'You cannot change your own role, school, or suspension status.';
    end if;
  end if;
  if not public.is_super_admin() and auth.uid() is not null then
    if new.suspension_reason is distinct from old.suspension_reason
       or new.suspended_at is distinct from old.suspended_at
       or new.suspended_by is distinct from old.suspended_by
    then
      raise exception 'Only Trideta can change the block details.';
    end if;
    if new.is_suspended is distinct from old.is_suspended
       and old.suspended_by is not null
       and exists (select 1 from public.super_admins sa where sa.id = old.suspended_by)
    then
      raise exception 'This account was blocked by Trideta. Only Trideta can unblock it.';
    end if;
  end if;
  return new;
end;
$function$;

-- 2. Appeals ------------------------------------------------------------------------
create table if not exists public.account_appeals (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null references auth.users(id) on delete cascade,
  message     text not null check (char_length(message) between 10 and 1000),
  status      text not null default 'pending' check (status in ('pending', 'accepted', 'declined')),
  created_at  timestamptz not null default now(),
  reviewed_by uuid references auth.users(id) on delete set null,
  reviewed_at timestamptz,
  review_note text check (char_length(review_note) <= 500)
);
create unique index if not exists account_appeals_one_pending
  on public.account_appeals (user_id) where status = 'pending';
create index if not exists account_appeals_user_idx on public.account_appeals (user_id, created_at desc);

-- Failed password checks from blocked_account_status / submit_account_appeal.
create table if not exists public.account_appeal_attempts (
  email     text not null,
  tried_at  timestamptz not null default now()
);
create index if not exists account_appeal_attempts_idx on public.account_appeal_attempts (email, tried_at desc);

alter table public.account_appeals enable row level security;
alter table public.account_appeal_attempts enable row level security;
revoke all on public.account_appeals, public.account_appeal_attempts from anon, authenticated;
grant select on public.account_appeals to authenticated;
drop policy if exists "Trideta reads appeals" on public.account_appeals;
create policy "Trideta reads appeals" on public.account_appeals
  for select to authenticated using (public.is_super_admin());

-- 3. Trideta: block / unblock ------------------------------------------------------
create or replace function public.owner_set_user_block(p_user uuid, p_block boolean, p_reason text default null)
returns void
language plpgsql security definer set search_path to 'public' as $$
begin
  if not public.is_super_admin() then
    raise exception 'Not allowed.';
  end if;
  if p_user = auth.uid() or exists (select 1 from public.super_admins where id = p_user) then
    raise exception 'Trideta accounts cannot be blocked here.';
  end if;
  if p_block and char_length(btrim(coalesce(p_reason, ''))) < 5 then
    raise exception 'Write the reason for blocking (the user will see it).';
  end if;
  update public.profiles
     set is_suspended = p_block,
         suspension_reason = case when p_block then left(btrim(p_reason), 500) end,
         suspended_at = case when p_block then now() end,
         suspended_by = case when p_block then auth.uid() end
   where id = p_user;
  if not found then
    raise exception 'User not found.';
  end if;
  if not p_block then
    -- Unblocking answers any waiting appeal.
    update public.account_appeals
       set status = 'accepted', reviewed_by = auth.uid(), reviewed_at = now()
     where user_id = p_user and status = 'pending';
  end if;
end;
$$;
revoke execute on function public.owner_set_user_block(uuid, boolean, text) from public, anon;
grant execute on function public.owner_set_user_block(uuid, boolean, text) to authenticated;

-- Trideta: answer an appeal. Accept = unblock.
create or replace function public.owner_review_appeal(p_id uuid, p_accept boolean, p_note text default null)
returns void
language plpgsql security definer set search_path to 'public' as $$
declare a public.account_appeals%rowtype;
begin
  if not public.is_super_admin() then
    raise exception 'Not allowed.';
  end if;
  select * into a from public.account_appeals where id = p_id for update;
  if not found or a.status <> 'pending' then
    raise exception 'This appeal has already been answered.';
  end if;
  if p_accept then
    perform public.owner_set_user_block(a.user_id, false, null);
  end if;
  update public.account_appeals
     set status = case when p_accept then 'accepted' else 'declined' end,
         reviewed_by = auth.uid(), reviewed_at = now(),
         review_note = nullif(left(btrim(coalesce(p_note, '')), 500), '')
   where id = a.id;
end;
$$;
revoke execute on function public.owner_review_appeal(uuid, boolean, text) from public, anon;
grant execute on function public.owner_review_appeal(uuid, boolean, text) to authenticated;

-- 4. The blocked user (signed out) ---------------------------------------------------
-- {ok, user_id} when the email + password are right AND the account is
-- blocked; otherwise {ok: false, message}, and a wrong password is counted.
-- (Returns instead of raising so the counted try is kept.)
create or replace function public.blocked_account_check(p_email text, p_password text)
returns jsonb
language plpgsql security definer set search_path to 'public', 'auth' as $$
declare
  v_email text := lower(btrim(coalesce(p_email, '')));
  u record;
begin
  if (select count(*) from public.account_appeal_attempts
       where email = v_email and tried_at > now() - interval '1 hour') >= 5 then
    return jsonb_build_object('ok', false, 'message', 'Too many tries. Please wait an hour and try again.');
  end if;
  select au.id, au.encrypted_password into u
    from auth.users au
    join public.profiles p on p.id = au.id
   where lower(au.email) = v_email and p.is_suspended;
  if u.id is null or u.encrypted_password is null
     or u.encrypted_password <> extensions.crypt(coalesce(p_password, ''), u.encrypted_password) then
    insert into public.account_appeal_attempts (email) values (v_email);
    return jsonb_build_object('ok', false, 'message', 'Email or password is not correct, or this account is not blocked.');
  end if;
  return jsonb_build_object('ok', true, 'user_id', u.id);
end;
$$;
revoke execute on function public.blocked_account_check(text, text) from public, anon, authenticated;

create or replace function public.blocked_account_status(p_email text, p_password text)
returns jsonb
language plpgsql security definer set search_path to 'public' as $$
declare
  v_check jsonb := public.blocked_account_check(p_email, p_password);
  v_user uuid := (v_check ->> 'user_id')::uuid;
  v_result jsonb;
begin
  if v_user is null then
    return v_check;
  end if;
  select jsonb_build_object(
           'ok', true,
           'name', p.full_name,
           'reason', coalesce(p.suspension_reason, 'Your account has been blocked. Contact Trideta support for the reason.'),
           'blocked_at', p.suspended_at,
           'appeal', (select jsonb_build_object('status', a.status, 'sent_at', a.created_at, 'note', a.review_note)
                        from public.account_appeals a where a.user_id = p.id
                       order by a.created_at desc limit 1))
    into v_result
    from public.profiles p where p.id = v_user;
  return v_result;
end;
$$;
revoke execute on function public.blocked_account_status(text, text) from public;
grant execute on function public.blocked_account_status(text, text) to anon, authenticated;

create or replace function public.submit_account_appeal(p_email text, p_password text, p_message text)
returns jsonb
language plpgsql security definer set search_path to 'public' as $$
declare
  v_check jsonb := public.blocked_account_check(p_email, p_password);
  v_user uuid := (v_check ->> 'user_id')::uuid;
begin
  if v_user is null then
    return v_check;
  end if;
  if char_length(btrim(coalesce(p_message, ''))) < 10 then
    return jsonb_build_object('ok', false, 'message', 'Please explain in a few sentences why the account should be unblocked.');
  end if;
  if exists (select 1 from public.account_appeals where user_id = v_user and status = 'pending') then
    return jsonb_build_object('ok', false, 'message', 'Your appeal is already with Trideta. Please wait for an answer.');
  end if;
  if exists (select 1 from public.account_appeals where user_id = v_user and created_at > now() - interval '1 day') then
    return jsonb_build_object('ok', false, 'message', 'You can send one appeal a day.');
  end if;
  insert into public.account_appeals (user_id, message) values (v_user, left(btrim(p_message), 1000));
  return jsonb_build_object('ok', true);
end;
$$;
revoke execute on function public.submit_account_appeal(text, text, text) from public;
grant execute on function public.submit_account_appeal(text, text, text) to anon, authenticated;

-- Old failed-attempt rows are only needed for an hour.
create or replace function public.prune_appeal_attempts()
returns trigger language plpgsql security definer set search_path to 'public' as $$
begin
  delete from public.account_appeal_attempts where tried_at < now() - interval '1 day';
  return null;
end;
$$;
revoke execute on function public.prune_appeal_attempts() from public, anon, authenticated;
drop trigger if exists trg_prune_appeal_attempts on public.account_appeal_attempts;
create trigger trg_prune_appeal_attempts after insert on public.account_appeal_attempts
  for each statement execute function public.prune_appeal_attempts();

-- ROLLBACK
-- drop function public.submit_account_appeal(text, text, text);
-- drop function public.blocked_account_status(text, text);
-- drop function public.blocked_account_check(text, text);
-- drop function public.owner_review_appeal(uuid, boolean, text);
-- drop function public.owner_set_user_block(uuid, boolean, text);
-- drop trigger trg_prune_appeal_attempts on public.account_appeal_attempts; drop function public.prune_appeal_attempts();
-- drop table public.account_appeal_attempts, public.account_appeals;
-- (restore protect_profile_privilege_columns to its earlier body)
-- alter table public.profiles drop column suspension_reason, drop column suspended_at, drop column suspended_by;
