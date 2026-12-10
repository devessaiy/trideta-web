-- Phase 11: Alumni accounts and alumni posts (builds on Phase 10, Social Space).
--
-- How it works
-- * End of Year already writes every graduate into public.alumni.
-- * A graduate signs up in the app with any valid email, picks their school
--   and types their admission number. request_alumni_access() checks that the
--   number belongs to a graduate of that school and files a request.
-- * The school's admin approves or rejects it. Only approved alumni get in.
-- * Approved alumni read their school's feed and write posts; every alumni
--   post waits for the admin's approval (review_post) before anyone sees it.
-- * All of it only while Social Space is on for the school and its
--   subscription is paid (social_active from Phase 10).
--
-- Safety
-- * Alumni get NO profiles row, so none of the existing staff/parent rules
--   (which all key on profiles or students.parent_email) can apply to them.
-- * Alumni never write tables directly: only through the functions below.
-- * Existing data: nothing is changed or deleted. New table, new columns
--   (posts.author_name, empty for existing posts), new functions.

-- 1. Accounts -----------------------------------------------------------------
create table if not exists public.alumni_accounts (
  id           uuid primary key default gen_random_uuid(),
  user_id      uuid not null references auth.users(id) on delete cascade,
  alumni_id    uuid not null references public.alumni(id) on delete cascade,
  school_id    uuid not null references public.schools(id) on delete cascade,
  full_name    text not null check (char_length(btrim(full_name)) between 2 and 120),
  email        text,
  status       text not null default 'pending'
               check (status in ('pending', 'approved', 'rejected', 'suspended')),
  requested_at timestamptz not null default now(),
  reviewed_by  uuid references auth.users(id) on delete set null,
  reviewed_at  timestamptz,
  review_note  text check (char_length(review_note) <= 300)
);

-- One live account per person, and one per graduate record.
create unique index if not exists alumni_accounts_live_user
  on public.alumni_accounts (user_id) where status in ('pending', 'approved', 'suspended');
create unique index if not exists alumni_accounts_live_record
  on public.alumni_accounts (alumni_id) where status in ('pending', 'approved', 'suspended');
create index if not exists alumni_accounts_school_idx
  on public.alumni_accounts (school_id, status, requested_at);

alter table public.alumni_accounts enable row level security;

drop policy if exists "Alumni read their own account" on public.alumni_accounts;
create policy "Alumni read their own account" on public.alumni_accounts
  for select to authenticated
  using (user_id = (select auth.uid()));

drop policy if exists "Admins read their school's alumni accounts" on public.alumni_accounts;
create policy "Admins read their school's alumni accounts" on public.alumni_accounts
  for select to authenticated
  using (school_id = (select public.get_my_admin_school_id()) or (select public.is_super_admin()));

revoke all on public.alumni_accounts from anon, authenticated;
grant select on public.alumni_accounts to authenticated;

-- The caller's school as an approved alumnus (null otherwise).
create or replace function public.my_alumni_school()
returns uuid language sql stable security definer set search_path to 'public' as $$
  select a.school_id from public.alumni_accounts a
   where a.user_id = auth.uid() and a.status = 'approved'
   limit 1;
$$;
revoke execute on function public.my_alumni_school() from public, anon;
grant execute on function public.my_alumni_school() to authenticated;

-- Approved alumni of this school, and its Social Space is on and paid.
create or replace function public.is_my_alumni_school(p_school_id uuid)
returns boolean language sql stable security definer set search_path to 'public' as $$
  select coalesce(public.my_alumni_school() = p_school_id, false)
     and public.social_active(p_school_id);
$$;
revoke execute on function public.is_my_alumni_school(uuid) from public, anon;
grant execute on function public.is_my_alumni_school(uuid) to authenticated;

-- 2. Sign-up ------------------------------------------------------------------
-- Schools a graduate can join (Social Space on and paid). Names only.
create or replace function public.alumni_school_search(p_query text)
returns table (id uuid, name text)
language sql stable security definer set search_path to 'public' as $$
  select s.id, s.name from public.schools s
   where char_length(btrim(coalesce(p_query, ''))) >= 3
     and s.name ilike '%' || replace(replace(replace(btrim(p_query), '\', '\\'), '%', '\%'), '_', '\_') || '%'
     and public.social_active(s.id)
   order by s.name
   limit 10;
$$;
revoke execute on function public.alumni_school_search(text) from public, anon;
grant execute on function public.alumni_school_search(text) to authenticated;

create or replace function public.request_alumni_access(
  p_school_id uuid, p_admission_no text, p_full_name text)
returns jsonb
language plpgsql security definer set search_path to 'public' as $$
declare
  uid uuid := auth.uid();
  v_alumni uuid;
  v_live public.alumni_accounts%rowtype;
  v_id uuid;
begin
  if uid is null then
    raise exception 'Please sign in first.';
  end if;
  -- Staff (all have a profile) and parents (even ones who have not signed in
  -- yet, so have no profile) are refused.
  if exists (select 1 from public.profiles where id = uid)
     or public.is_super_admin()
     or exists (select 1 from public.students st
                 where st.parent_email is not null
                   and lower(st.parent_email) = lower(coalesce(auth.jwt() ->> 'email', ''))) then
    raise exception 'This email already has a Trideta staff or parent account. Please use a different email to join as alumni.';
  end if;

  select * into v_live from public.alumni_accounts
   where user_id = uid and status in ('pending', 'approved', 'suspended');
  if found then
    raise exception 'You have already asked to join. Please wait for your school to reply.';
  end if;
  if (select count(*) from public.alumni_accounts where user_id = uid and status = 'rejected') >= 3 then
    raise exception 'Too many attempts. Please contact your school.';
  end if;

  if char_length(btrim(coalesce(p_full_name, ''))) < 2 or char_length(btrim(p_full_name)) > 120 then
    raise exception 'Please enter your full name.';
  end if;
  if char_length(btrim(coalesce(p_admission_no, ''))) < 1 or char_length(btrim(p_admission_no)) > 60 then
    raise exception 'Please enter your admission number.';
  end if;
  if not public.social_active(p_school_id) then
    raise exception 'This school''s alumni space is not open yet.';
  end if;

  select a.id into v_alumni
    from public.alumni a
    join public.students s on s.id = a.student_id
   where a.school_id = p_school_id
     and s.school_id = p_school_id
     and lower(btrim(s.admission_no)) = lower(btrim(p_admission_no))
   order by a.created_at desc
   limit 1;
  if v_alumni is null then
    raise exception 'We could not find a graduate with that admission number at this school. Check the number, or contact your school.';
  end if;

  if exists (select 1 from public.alumni_accounts
              where alumni_id = v_alumni and status in ('pending', 'approved', 'suspended')) then
    raise exception 'Someone has already asked to join with this admission number. Please contact your school.';
  end if;

  insert into public.alumni_accounts (user_id, alumni_id, school_id, full_name, email)
  values (uid, v_alumni, p_school_id, btrim(p_full_name), lower(auth.jwt() ->> 'email'))
  returning id into v_id;

  return jsonb_build_object('id', v_id, 'status', 'pending');
end;
$$;
revoke execute on function public.request_alumni_access(uuid, text, text) from public, anon;
grant execute on function public.request_alumni_access(uuid, text, text) to authenticated;

-- The caller's alumni account (live one first, else the latest rejected one).
create or replace function public.my_alumni_account()
returns jsonb
language sql stable security definer set search_path to 'public' as $$
  select jsonb_build_object(
           'id', a.id,
           'status', a.status,
           'school_id', a.school_id,
           'school_name', s.name,
           'school_logo', s.logo_url,
           'full_name', a.full_name,
           'review_note', a.review_note,
           'graduation_session', al.graduation_session,
           'social_active', public.social_active(a.school_id))
    from public.alumni_accounts a
    join public.schools s on s.id = a.school_id
    left join public.alumni al on al.id = a.alumni_id
   where a.user_id = auth.uid()
   order by (a.status <> 'rejected') desc, a.requested_at desc
   limit 1;
$$;
revoke execute on function public.my_alumni_account() from public, anon;
grant execute on function public.my_alumni_account() to authenticated;

-- Admin: approve or reject a request; later suspend (approve=false) or
-- restore (approve=true) an approved account.
create or replace function public.review_alumni_account(
  p_id uuid, p_approve boolean, p_note text default null)
returns text
language plpgsql security definer set search_path to 'public' as $$
declare
  a public.alumni_accounts%rowtype;
  v_new text;
begin
  select * into a from public.alumni_accounts where id = p_id for update;
  if not found then
    raise exception 'Request not found.';
  end if;
  if not (public.is_super_admin()
          or (coalesce(a.school_id = public.get_my_admin_school_id(), false)
              and public.school_can_write(a.school_id))) then
    raise exception 'Not allowed.';
  end if;
  if char_length(coalesce(p_note, '')) > 300 then
    raise exception 'The note is too long (300 characters at most).';
  end if;

  v_new := case
    when p_approve and a.status in ('pending', 'suspended') then 'approved'
    when not p_approve and a.status = 'pending' then 'rejected'
    when not p_approve and a.status = 'approved' then 'suspended'
    else null end;
  if v_new is null then
    raise exception 'This request has already been answered.';
  end if;

  update public.alumni_accounts
     set status = v_new, reviewed_by = auth.uid(), reviewed_at = now(),
         review_note = nullif(btrim(coalesce(p_note, '')), '')
   where id = p_id;
  return v_new;
end;
$$;
revoke execute on function public.review_alumni_account(uuid, boolean, text) from public, anon;
grant execute on function public.review_alumni_account(uuid, boolean, text) to authenticated;

-- 3. Alumni posts -------------------------------------------------------------
alter table public.posts
  add column if not exists author_name text check (char_length(author_name) <= 120);

-- Approved alumni read their school's approved posts, and their own posts in
-- any state (to see "waiting for approval" / the admin's note).
drop policy if exists "Alumni read their school's posts" on public.posts;
create policy "Alumni read their school's posts" on public.posts
  for select to authenticated
  using (deleted_at is null and status = 'approved' and public.is_my_alumni_school(school_id));

drop policy if exists "Alumni read their own posts" on public.posts;
create policy "Alumni read their own posts" on public.posts
  for select to authenticated
  using (deleted_at is null and author_type = 'alumni' and author_id = (select auth.uid()));

-- Write or edit an alumni post. Every save (new or edited) goes back to the
-- admin as 'pending'. Photos must be this school's post photos.
create or replace function public.alumni_save_post(
  p_post_id uuid, p_title text, p_body text, p_media text[], p_thumbs text[], p_visibility text)
returns uuid
language plpgsql security definer set search_path to 'public' as $$
declare
  uid uuid := auth.uid();
  a public.alumni_accounts%rowtype;
  v_id uuid;
  k text;
  v_media text[] := coalesce(p_media, '{}');
  v_thumbs text[] := coalesce(p_thumbs, '{}');
begin
  select * into a from public.alumni_accounts where user_id = uid and status = 'approved';
  if not found or not public.social_active(a.school_id) then
    raise exception 'Your alumni account cannot post right now.';
  end if;
  if p_visibility not in ('public', 'members') then
    raise exception 'Choose who can see the post.';
  end if;
  if coalesce(array_length(v_media, 1), 0) > 6 or coalesce(array_length(v_thumbs, 1), 0) > 6 then
    raise exception 'Up to 6 photos per post.';
  end if;
  foreach k in array v_media || v_thumbs loop
    if k <> '' and k !~* ('^r2:photos/public_media/' || a.school_id::text || '/[0-9a-f-]{36}\.(jpg|png)$') then
      raise exception 'One of the photos is not allowed.';
    end if;
  end loop;

  if p_post_id is null then
    if (select count(*) from public.posts
         where author_id = uid and created_at > now() - interval '1 day') >= 5 then
      raise exception 'You can share up to 5 posts a day.';
    end if;
    insert into public.posts (school_id, author_type, author_id, alumni_id, author_name, visibility,
                              title, body, media, media_thumbs, status, for_students)
    values (a.school_id, 'alumni', uid, a.alumni_id, a.full_name, p_visibility,
            nullif(btrim(coalesce(p_title, '')), ''), btrim(coalesce(p_body, '')), v_media, v_thumbs,
            'pending', false)
    returning id into v_id;
  else
    update public.posts
       set title = nullif(btrim(coalesce(p_title, '')), ''),
           body = btrim(coalesce(p_body, '')),
           media = v_media, media_thumbs = v_thumbs, visibility = p_visibility,
           status = 'pending', for_students = false,
           reviewed_by = null, reviewed_at = null, review_note = null
     where id = p_post_id and author_type = 'alumni' and author_id = uid and deleted_at is null
    returning id into v_id;
    if v_id is null then
      raise exception 'Post not found.';
    end if;
  end if;
  return v_id;
end;
$$;
revoke execute on function public.alumni_save_post(uuid, text, text, text[], text[], text) from public, anon;
grant execute on function public.alumni_save_post(uuid, text, text, text[], text[], text) to authenticated;

create or replace function public.alumni_delete_post(p_post_id uuid)
returns void
language plpgsql security definer set search_path to 'public' as $$
begin
  update public.posts set deleted_at = now()
   where id = p_post_id and author_type = 'alumni' and author_id = auth.uid() and deleted_at is null;
  if not found then
    raise exception 'Post not found.';
  end if;
end;
$$;
revoke execute on function public.alumni_delete_post(uuid) from public, anon;
grant execute on function public.alumni_delete_post(uuid) to authenticated;

-- Admin: approve or reject an alumni post (or take an approved one down).
-- On approval the admin also decides who sees it.
create or replace function public.review_post(
  p_post_id uuid, p_approve boolean, p_note text default null,
  p_visibility text default null, p_for_students boolean default null)
returns text
language plpgsql security definer set search_path to 'public' as $$
declare
  p public.posts%rowtype;
begin
  select * into p from public.posts where id = p_post_id and deleted_at is null for update;
  if not found then
    raise exception 'Post not found.';
  end if;
  if not (public.is_super_admin()
          or (coalesce(p.school_id = public.get_my_admin_school_id(), false)
              and public.school_can_write(p.school_id))) then
    raise exception 'Not allowed.';
  end if;
  if p.author_type <> 'alumni' then
    raise exception 'Only alumni posts need approval.';
  end if;
  if p_visibility is not null and p_visibility not in ('public', 'members') then
    raise exception 'Choose who can see the post.';
  end if;
  if char_length(coalesce(p_note, '')) > 300 then
    raise exception 'The note is too long (300 characters at most).';
  end if;

  update public.posts
     set status = case when p_approve then 'approved' else 'rejected' end,
         visibility = coalesce(p_visibility, visibility),
         for_students = case when p_approve then coalesce(p_for_students, for_students) else for_students end,
         reviewed_by = auth.uid(), reviewed_at = now(),
         review_note = nullif(btrim(coalesce(p_note, '')), '')
   where id = p_post_id;
  return case when p_approve then 'approved' else 'rejected' end;
end;
$$;
revoke execute on function public.review_post(uuid, boolean, text, text, boolean) from public, anon;
grant execute on function public.review_post(uuid, boolean, text, text, boolean) to authenticated;

-- 4. Likes and feed access include alumni --------------------------------------
create or replace function public.my_social_schools()
returns setof uuid language sql stable security definer set search_path to 'public' as $$
  select x.school_id from (
    select public.get_my_school_id() as school_id
    union
    select st.school_id from public.students st
     where st.deleted_at is null
       and st.parent_email is not null
       and lower(st.parent_email) = lower(coalesce(auth.jwt() ->> 'email', ''))
    union
    select public.my_alumni_school()
  ) x
  where x.school_id is not null and public.social_active(x.school_id);
$$;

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
    or public.is_my_alumni_school(p.school_id)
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

-- ROLLBACK (only if no alumni have joined yet)
-- drop function public.review_post(uuid, boolean, text, text, boolean);
-- drop function public.alumni_delete_post(uuid);
-- drop function public.alumni_save_post(uuid, text, text, text[], text[], text);
-- drop policy "Alumni read their own posts" on public.posts;
-- drop policy "Alumni read their school's posts" on public.posts;
-- alter table public.posts drop column author_name;
-- drop function public.review_alumni_account(uuid, boolean, text);
-- drop function public.my_alumni_account();
-- drop function public.request_alumni_access(uuid, text, text);
-- drop function public.alumni_school_search(text);
-- then re-run Phase 10's my_social_schools() and toggle_post_like();
-- drop function public.is_my_alumni_school(uuid); drop function public.my_alumni_school();
-- drop table public.alumni_accounts;
