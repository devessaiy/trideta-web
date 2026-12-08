-- APPLIED to live on 2026-12-08 (migration 20261208124708) with owner approval.
-- Adds one new table. Touches no existing table or data.

create table public.app_release (
  platform       text primary key
                 check (platform in ('android', 'ios', 'windows', 'macos', 'linux')),
  min_build      integer not null default 0 check (min_build >= 0),
  latest_build   integer not null default 0,
  latest_version text,
  update_url     text,
  message        text,
  updated_at     timestamptz not null default now(),
  constraint app_release_latest_ge_min check (latest_build >= min_build)
);

comment on table public.app_release is
  'Per-platform update rules. Builds below min_build are blocked; below latest_build get a skippable prompt. Build = number after + in pubspec version.';

alter table public.app_release enable row level security;

-- Everyone (including signed-out users on the splash screen) may read the rules.
create policy app_release_read_all
  on public.app_release
  for select
  to anon, authenticated
  using (true);

-- No insert/update/delete policies: only the Supabase dashboard
-- (service role / SQL editor) can change the rules.
revoke insert, update, delete, truncate on public.app_release from anon, authenticated;
grant select on public.app_release to anon, authenticated;

-- Starting row: 0/0 means "no prompt, nobody blocked".
insert into public.app_release (platform, min_build, latest_build)
values ('android', 0, 0);
