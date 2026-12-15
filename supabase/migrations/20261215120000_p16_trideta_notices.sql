-- P16: Trideta notices from the super admin, shown to every signed-in user
-- (admins, teachers, bursars, parents and students on the parent app).
--
-- New tables only. Nothing existing is changed or deleted.
--   trideta_notices            the notices (only the super admin writes)
--   trideta_notice_dismissals  one row per user per notice they closed

create table if not exists public.trideta_notices (
  id             uuid primary key default gen_random_uuid(),
  title          text not null check (char_length(btrim(title)) between 1 and 120),
  body           text not null check (char_length(btrim(body)) between 1 and 2000),
  severity       text not null default 'minor' check (severity in ('major', 'minor')),
  action_needed  text check (action_needed is null or char_length(action_needed) <= 600),
  what_to_expect text check (what_to_expect is null or char_length(what_to_expect) <= 600),
  link_label     text check (link_label is null or char_length(link_label) between 1 and 40),
  link_url       text check (link_url is null or (link_url ~* '^https://[^ ]+$' and char_length(link_url) <= 500)),
  active_from    timestamptz not null default now(),
  active_to      timestamptz,
  created_by     uuid default auth.uid() references auth.users (id) on delete set null,
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now(),
  constraint trideta_notices_window check (active_to is null or active_to > active_from)
);

create index if not exists trideta_notices_active_idx
  on public.trideta_notices (active_from desc, active_to);

drop trigger if exists trg_touch_trideta_notices on public.trideta_notices;
create trigger trg_touch_trideta_notices
  before update on public.trideta_notices
  for each row execute function public.touch_public_rows();

alter table public.trideta_notices enable row level security;

revoke all on public.trideta_notices from anon;
grant select, insert, update, delete on public.trideta_notices to authenticated;

-- Every signed-in user reads notices inside their active window.
create policy "Signed-in users read active Trideta notices"
  on public.trideta_notices for select to authenticated
  using (active_from <= now() and (active_to is null or active_to > now()));

-- Only the Trideta super admin writes (and sees scheduled or ended ones).
create policy "Trideta manages notices"
  on public.trideta_notices for all to authenticated
  using ((select public.is_super_admin()))
  with check ((select public.is_super_admin()));


create table if not exists public.trideta_notice_dismissals (
  notice_id    uuid not null references public.trideta_notices (id) on delete cascade,
  user_id      uuid not null default auth.uid() references auth.users (id) on delete cascade,
  dismissed_at timestamptz not null default now(),
  primary key (notice_id, user_id)
);

create index if not exists trideta_notice_dismissals_user_idx
  on public.trideta_notice_dismissals (user_id);

alter table public.trideta_notice_dismissals enable row level security;

revoke all on public.trideta_notice_dismissals from anon;
grant select, insert, delete on public.trideta_notice_dismissals to authenticated;

create policy "Users read their own notice dismissals"
  on public.trideta_notice_dismissals for select to authenticated
  using (user_id = (select auth.uid()) or (select public.is_super_admin()));

create policy "Users dismiss notices for themselves"
  on public.trideta_notice_dismissals for insert to authenticated
  with check (user_id = (select auth.uid()));

create policy "Users undo their own notice dismissals"
  on public.trideta_notice_dismissals for delete to authenticated
  using (user_id = (select auth.uid()));
