-- Phase 6: guest mode (read-only for guests). APPLIED 2026-12-08 (simulated first).
--
-- school_directory: a school's PUBLIC profile, kept apart from `schools` so
-- private columns (subscription, notes, contacts) can never leak. A school
-- appears only when its admin switches `listed` on, and only while the school
-- is verified and not terminated. Guests (anon) can read listed rows only.
--
-- posts: built for Social Space from day one (author_type school|alumni,
-- visibility public|members), but only SCHOOL posts can be written now:
-- there is no write rule for alumni (Social Space stays off). Guests read
-- public school posts of listed schools; members (the school's staff and
-- parents) also read 'members' posts. Deleting is a soft delete.
--
-- Nothing existing changes.

-- Helpers ------------------------------------------------------------------
create or replace function public.school_is_public(p_school_id uuid)
 returns boolean
 language sql
 stable security definer
 set search_path to 'public'
as $function$
  select exists (
    select 1 from public.schools s
     where s.id = p_school_id
       and s.verification_status = 'approved'
       and coalesce(s.subscription_status, 'active') <> 'terminated'
  );
$function$;
grant execute on function public.school_is_public(uuid) to anon, authenticated, service_role;

create or replace function public.is_school_member(p_school_id uuid)
 returns boolean
 language sql
 stable security definer
 set search_path to 'public'
as $function$
  select coalesce(public.get_my_school_id() = p_school_id, false)
      or exists (
        select 1 from public.students st
         where st.school_id = p_school_id
           and st.parent_email is not null
           and lower(st.parent_email) = lower(coalesce(auth.jwt() ->> 'email', ''))
      );
$function$;
grant execute on function public.is_school_member(uuid) to authenticated;

-- Directory ----------------------------------------------------------------
create table if not exists public.school_directory (
  school_id     uuid primary key references public.schools(id) on delete cascade,
  listed        boolean not null default false,
  display_name  text not null check (char_length(btrim(display_name)) between 2 and 120),
  tagline       text check (char_length(tagline) <= 160),
  description   text check (char_length(description) <= 2000),
  town          text check (char_length(town) <= 80),
  state         text check (char_length(state) <= 80),
  address       text check (char_length(address) <= 200),
  contact_phone text check (char_length(contact_phone) <= 40),
  contact_email text check (char_length(contact_email) <= 120),
  website       text check (char_length(website) <= 200),
  logo_url      text check (char_length(logo_url) <= 400),
  photos        text[] not null default '{}' check (coalesce(array_length(photos, 1), 0) <= 6),
  levels        text[] not null default '{}' check (coalesce(array_length(levels, 1), 0) <= 20),
  subjects      text[] not null default '{}' check (coalesce(array_length(subjects, 1), 0) <= 60),
  updated_at    timestamptz not null default now()
);
alter table public.school_directory enable row level security;
create index if not exists school_directory_listed_idx
  on public.school_directory (state, town) where listed;

drop policy if exists "Anyone reads listed schools" on public.school_directory;
create policy "Anyone reads listed schools" on public.school_directory
  for select to anon, authenticated
  using (listed and public.school_is_public(school_id));

drop policy if exists "School admin reads own listing" on public.school_directory;
create policy "School admin reads own listing" on public.school_directory
  for select to authenticated
  using (school_id = (select public.get_my_admin_school_id()) or (select public.is_super_admin()));

drop policy if exists "School admin adds own listing" on public.school_directory;
create policy "School admin adds own listing" on public.school_directory
  for insert to authenticated
  with check ((school_id = (select public.get_my_admin_school_id()) and public.school_can_write(school_id))
              or (select public.is_super_admin()));

drop policy if exists "School admin edits own listing" on public.school_directory;
create policy "School admin edits own listing" on public.school_directory
  for update to authenticated
  using (school_id = (select public.get_my_admin_school_id()) or (select public.is_super_admin()))
  with check ((school_id = (select public.get_my_admin_school_id()) and public.school_can_write(school_id))
              or (select public.is_super_admin()));

drop policy if exists "Trideta removes listings" on public.school_directory;
create policy "Trideta removes listings" on public.school_directory
  for delete to authenticated
  using ((select public.is_super_admin()));

revoke all on public.school_directory from anon;
grant select on public.school_directory to anon;

-- Posts --------------------------------------------------------------------
create table if not exists public.posts (
  id          uuid primary key default gen_random_uuid(),
  school_id   uuid not null references public.schools(id) on delete cascade,
  author_type text not null default 'school' check (author_type in ('school', 'alumni')),
  author_id   uuid references auth.users(id) on delete set null,
  alumni_id   uuid,
  visibility  text not null default 'public' check (visibility in ('public', 'members')),
  title       text check (char_length(title) <= 150),
  body        text not null check (char_length(btrim(body)) between 1 and 5000),
  media       text[] not null default '{}' check (coalesce(array_length(media, 1), 0) <= 6),
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  deleted_at  timestamptz
);
alter table public.posts enable row level security;
create index if not exists posts_public_feed_idx
  on public.posts (created_at desc) where deleted_at is null and visibility = 'public';
create index if not exists posts_school_idx on public.posts (school_id, created_at desc);

drop policy if exists "Anyone reads public school posts" on public.posts;
create policy "Anyone reads public school posts" on public.posts
  for select to anon, authenticated
  using (
    deleted_at is null
    and visibility = 'public'
    and author_type = 'school'
    and exists (select 1 from public.school_directory d
                 where d.school_id = posts.school_id and d.listed)
    and public.school_is_public(school_id)
  );

drop policy if exists "Members read their school's posts" on public.posts;
create policy "Members read their school's posts" on public.posts
  for select to authenticated
  using (deleted_at is null and public.is_school_member(school_id));

drop policy if exists "School admin reads own posts" on public.posts;
create policy "School admin reads own posts" on public.posts
  for select to authenticated
  using (school_id = (select public.get_my_admin_school_id()) or (select public.is_super_admin()));

drop policy if exists "School admin writes school posts" on public.posts;
create policy "School admin writes school posts" on public.posts
  for insert to authenticated
  with check (
    author_type = 'school'
    and alumni_id is null
    and author_id = (select auth.uid())
    and school_id = (select public.get_my_admin_school_id())
    and public.school_can_write(school_id)
  );

drop policy if exists "School admin edits school posts" on public.posts;
create policy "School admin edits school posts" on public.posts
  for update to authenticated
  using (author_type = 'school' and school_id = (select public.get_my_admin_school_id()))
  with check (
    author_type = 'school'
    and alumni_id is null
    and school_id = (select public.get_my_admin_school_id())
    and public.school_can_write(school_id)
  );

drop policy if exists "Trideta moderates posts" on public.posts;
create policy "Trideta moderates posts" on public.posts
  for all to authenticated
  using ((select public.is_super_admin()))
  with check ((select public.is_super_admin()));

revoke all on public.posts from anon;
grant select on public.posts to anon;

-- Keep updated_at honest and the author fixed.
create or replace function public.touch_public_rows()
 returns trigger
 language plpgsql
 set search_path to 'public'
as $function$
begin
  new.updated_at := now();
  if tg_table_name = 'posts' and tg_op = 'UPDATE' then
    new.author_id := old.author_id;
    new.author_type := old.author_type;
    new.school_id := old.school_id;
    new.created_at := old.created_at;
  end if;
  return new;
end;
$function$;

drop trigger if exists trg_touch_school_directory on public.school_directory;
create trigger trg_touch_school_directory before update on public.school_directory
  for each row execute function public.touch_public_rows();
drop trigger if exists trg_touch_posts on public.posts;
create trigger trg_touch_posts before update on public.posts
  for each row execute function public.touch_public_rows();
