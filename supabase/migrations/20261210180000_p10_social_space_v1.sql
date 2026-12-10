-- Phase 10: Social Space v1 (likes only).
--
-- * schools.social_enabled: Social Space is OFF for every school until
--   Trideta (super admin) switches it on. It only works while the school's
--   subscription is paid and active (school_can_write), so an unpaid school
--   loses it automatically and comes back when it pays.
-- * posts: approval status (alumni posts will need an admin's approval; school
--   posts publish straight away), "show to students", small preview images
--   for the collage, and a stored like count (so a feed never counts likes).
-- * post_likes: one like per person, or per child profile on a parent's phone.
--   Written only through toggle_post_like(), which checks the post is visible
--   to the caller and the child belongs to them.
--
-- Existing data: the one existing post becomes status 'approved' with 0 likes
-- (the new columns' defaults). Nothing is deleted or rewritten.

-- 1. The per-school switch -------------------------------------------------
alter table public.schools
  add column if not exists social_enabled boolean not null default false;

create or replace function public.guard_social_switch()
returns trigger language plpgsql security definer set search_path to 'public' as $$
begin
  if auth.uid() is null or public.is_super_admin() then
    return new;
  end if;
  if new.social_enabled is distinct from old.social_enabled then
    raise exception 'Only Trideta can switch Social Space on or off for a school.';
  end if;
  return new;
end;
$$;
revoke execute on function public.guard_social_switch() from public, anon, authenticated;

drop trigger if exists trg_guard_social_switch on public.schools;
create trigger trg_guard_social_switch
  before update on public.schools
  for each row execute function public.guard_social_switch();

-- Switched on by Trideta AND the subscription is paid and active.
create or replace function public.social_active(p_school_id uuid)
returns boolean language sql stable security definer set search_path to 'public' as $$
  select coalesce((select s.social_enabled from public.schools s where s.id = p_school_id), false)
     and public.school_can_write(p_school_id);
$$;
grant execute on function public.social_active(uuid) to authenticated;

-- The schools whose Social Space the caller can use: staff -> their school,
-- parents -> their children's schools.
create or replace function public.my_social_schools()
returns setof uuid language sql stable security definer set search_path to 'public' as $$
  select x.school_id from (
    select public.get_my_school_id() as school_id
    union
    select st.school_id from public.students st
     where st.deleted_at is null
       and st.parent_email is not null
       and lower(st.parent_email) = lower(coalesce(auth.jwt() ->> 'email', ''))
  ) x
  where x.school_id is not null and public.social_active(x.school_id);
$$;
revoke execute on function public.my_social_schools() from public, anon;
grant execute on function public.my_social_schools() to authenticated;

-- 2. Posts -------------------------------------------------------------------
alter table public.posts
  add column if not exists status       text not null default 'approved',
  add column if not exists for_students boolean not null default false,
  add column if not exists media_thumbs text[] not null default '{}',
  add column if not exists like_count   integer not null default 0,
  add column if not exists reviewed_by  uuid references auth.users(id) on delete set null,
  add column if not exists reviewed_at  timestamptz,
  add column if not exists review_note  text;

alter table public.posts drop constraint if exists posts_status_check;
alter table public.posts add constraint posts_status_check
  check (status in ('pending', 'approved', 'rejected'));
alter table public.posts drop constraint if exists posts_media_thumbs_check;
alter table public.posts add constraint posts_media_thumbs_check
  check (coalesce(array_length(media_thumbs, 1), 0) <= 6);
alter table public.posts drop constraint if exists posts_like_count_check;
alter table public.posts add constraint posts_like_count_check check (like_count >= 0);
alter table public.posts drop constraint if exists posts_review_note_check;
alter table public.posts add constraint posts_review_note_check
  check (review_note is null or char_length(review_note) <= 300);

drop index if exists public.posts_public_feed_idx;
create index posts_public_feed_idx
  on public.posts (created_at desc)
  where deleted_at is null and visibility = 'public' and status = 'approved';
create index if not exists posts_pending_idx
  on public.posts (school_id, created_at)
  where deleted_at is null and status = 'pending';

-- Reads: only approved posts, except for the school's admins (and Trideta),
-- who also see pending and rejected ones.
drop policy if exists "Anyone reads public school posts" on public.posts;
create policy "Anyone reads public school posts" on public.posts
  for select to anon, authenticated
  using (
    deleted_at is null
    and status = 'approved'
    and visibility = 'public'
    and exists (select 1 from public.school_directory d
                 where d.school_id = posts.school_id and d.listed)
    and public.school_is_public(school_id)
  );

drop policy if exists "Members read their school's posts" on public.posts;
create policy "Members read their school's posts" on public.posts
  for select to authenticated
  using (deleted_at is null and status = 'approved' and public.is_school_member(school_id));

-- School admins publish school posts directly (approved, no likes yet).
drop policy if exists "School admin writes school posts" on public.posts;
create policy "School admin writes school posts" on public.posts
  for insert to authenticated
  with check (
    author_type = 'school'
    and alumni_id is null
    and author_id = (select auth.uid())
    and school_id = (select public.get_my_admin_school_id())
    and status = 'approved'
    and like_count = 0
    and reviewed_by is null
    and public.school_can_write(school_id)
  );

-- Keep updated_at honest; the author, school and like count can't be edited
-- by hand (the like count only changes through toggle_post_like).
create or replace function public.touch_public_rows()
 returns trigger
 language plpgsql
 set search_path to 'public'
as $function$
begin
  if tg_table_name = 'posts' and tg_op = 'UPDATE' then
    new.author_id := old.author_id;
    new.author_type := old.author_type;
    new.school_id := old.school_id;
    new.created_at := old.created_at;
    if coalesce(current_setting('trideta.like_count', true), '') = 'on' then
      -- A like or unlike: nothing else about the post changed.
      new.updated_at := old.updated_at;
      return new;
    end if;
    new.like_count := old.like_count;
  end if;
  new.updated_at := now();
  return new;
end;
$function$;

-- 3. Likes --------------------------------------------------------------------
create table if not exists public.post_likes (
  post_id    uuid not null references public.posts(id) on delete cascade,
  user_id    uuid not null references auth.users(id) on delete cascade,
  student_id uuid references public.students(id) on delete cascade,
  created_at timestamptz not null default now(),
  constraint post_likes_one unique nulls not distinct (post_id, user_id, student_id)
);
alter table public.post_likes enable row level security;

-- People see only their own likes (to colour the heart). Counts come from
-- posts.like_count. No insert/update/delete rules: toggle_post_like() writes.
drop policy if exists "People read their own likes" on public.post_likes;
create policy "People read their own likes" on public.post_likes
  for select to authenticated
  using (user_id = (select auth.uid()));

revoke all on public.post_likes from anon, authenticated;
grant select on public.post_likes to authenticated;

-- Like or unlike a post. p_student_id: the child profile liking on a parent's
-- phone (null = the signed-in person themself). Returns {liked, like_count}.
create or replace function public.toggle_post_like(p_post_id uuid, p_student_id uuid default null)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $$
declare
  uid uuid := auth.uid();
  p   public.posts%rowtype;
  removed int;
  n int;
begin
  if uid is null then
    raise exception 'Please sign in to like posts.';
  end if;

  select * into p from public.posts
   where id = p_post_id and deleted_at is null and status = 'approved';
  if not found then
    raise exception 'This post is no longer available.';
  end if;

  -- The caller must be able to see the post.
  if not coalesce(
       public.is_super_admin()
    or public.is_school_member(p.school_id)
    or (p.visibility = 'public'
        and exists (select 1 from public.school_directory d where d.school_id = p.school_id and d.listed)
        and public.school_is_public(p.school_id)),
    false
  ) then
    raise exception 'This post is no longer available.';
  end if;

  -- A child profile must be the caller's own child.
  if p_student_id is not null and not exists (
    select 1 from public.students st
     where st.id = p_student_id
       and st.deleted_at is null
       and st.parent_email is not null
       and lower(st.parent_email) = lower(coalesce(auth.jwt() ->> 'email', ''))
  ) then
    raise exception 'Not allowed.';
  end if;

  delete from public.post_likes
   where post_id = p_post_id and user_id = uid
     and student_id is not distinct from p_student_id;
  get diagnostics removed = row_count;

  if removed = 0 then
    insert into public.post_likes (post_id, user_id, student_id)
    values (p_post_id, uid, p_student_id)
    on conflict on constraint post_likes_one do nothing;
  end if;

  perform set_config('trideta.like_count', 'on', true);
  update public.posts
     set like_count = greatest(like_count + case when removed = 0 then 1 else -1 end, 0)
   where id = p_post_id
  returning like_count into n;
  perform set_config('trideta.like_count', 'off', true);

  return jsonb_build_object('liked', removed = 0, 'like_count', n);
end;
$$;
revoke execute on function public.toggle_post_like(uuid, uuid) from public, anon;
grant execute on function public.toggle_post_like(uuid, uuid) to authenticated;
