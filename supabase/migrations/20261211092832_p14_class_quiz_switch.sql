-- P14: quizzes per class, and the admin's chosen number of questions.
-- APPLIED to the live database on 2026-12-11 (version 20261211092832). This file is the record.
--
-- * classes.quiz_enabled (default true): the admin can switch quizzes off per class.
--   A child whose class is off gets no child profile, no quizzes, and no Social Space.
-- * schools.quiz_question_count (5..50, null = the plan's maximum). The generate-quiz
--   function never goes above the plan's max_quiz_questions.
--
-- ROLLBACK (safe; drops only what this file adds):
--   drop trigger if exists trg_quiz_on_class_toggle on public.classes;
--   drop function if exists public.quiz_on_class_toggle();
--   drop function if exists public.my_quiz_children_ids();
--   then restore quiz_child_context, quiz_on_note_status, quiz_on_school_toggle,
--   toggle_post_like and my_family_profiles from their earlier migrations, and
--   drop public.student_quiz_active, public.class_quiz_on and the two columns.

alter table public.classes
  add column if not exists quiz_enabled boolean not null default true;

alter table public.schools
  add column if not exists quiz_question_count integer
    check (quiz_question_count between 5 and 50);

create or replace function public.class_quiz_on(p_school uuid, p_class_id uuid, p_class_name text)
returns boolean
language sql stable security definer set search_path to 'public' as $$
  select coalesce(
    (select c.quiz_enabled from public.classes c where c.id = p_class_id),
    (select bool_and(c.quiz_enabled) from public.classes c
      where c.school_id = p_school and c.name = p_class_name),
    true);
$$;
revoke execute on function public.class_quiz_on(uuid, uuid, text) from public, anon, authenticated;

create or replace function public.student_quiz_active(p_student uuid)
returns boolean
language sql stable security definer set search_path to 'public' as $$
  select exists (
    select 1 from public.students s
      join public.schools sc on sc.id = s.school_id
     where s.id = p_student
       and s.deleted_at is null
       and coalesce(sc.ai_quiz_enabled, false)
       and coalesce(sc.subscription_status, 'active') <> 'terminated'
       and public.class_quiz_on(s.school_id, s.class_id, s.class_level));
$$;
revoke execute on function public.student_quiz_active(uuid) from public, anon, authenticated;

create or replace function public.my_quiz_children_ids()
returns setof uuid
language sql stable security definer set search_path to 'public' as $$
  select c.id from public.my_children_ids() as c(id)
   where public.student_quiz_active(c.id);
$$;
revoke execute on function public.my_quiz_children_ids() from public, anon;
grant execute on function public.my_quiz_children_ids() to authenticated;

create or replace function public.quiz_child_context(p_student_id uuid, out o_school_id uuid, out o_class_name text)
returns record
language plpgsql stable security definer set search_path to 'public' as $function$
begin
  if not public.is_parent_of_student(p_student_id) then
    raise exception 'Not allowed' using errcode = '42501';
  end if;
  select s.school_id, coalesce(c.name, s.class_level)
    into o_school_id, o_class_name
    from public.students s
    left join public.classes c on c.id = s.class_id
    join public.schools sc on sc.id = s.school_id
   where s.id = p_student_id
     and s.deleted_at is null
     and sc.ai_quiz_enabled
     and coalesce(sc.subscription_status, 'active') <> 'terminated'
     and public.class_quiz_on(s.school_id, s.class_id, s.class_level);
  if o_school_id is null then
    raise exception 'Quizzes are not available for this child' using errcode = 'P0001';
  end if;
end;
$function$;

create or replace function public.quiz_on_note_status()
returns trigger
language plpgsql security definer set search_path to 'public' as $function$
declare v_enabled boolean;
begin
  if new.status = 'approved' and (tg_op = 'INSERT' or old.status is distinct from 'approved') then
    select ai_quiz_enabled into v_enabled from public.schools where id = new.school_id;
    delete from public.quiz_questions where lesson_note_id = new.id;
    if coalesce(v_enabled, false) and public.class_quiz_on(new.school_id, null, new.class_name) then
      insert into public.quiz_jobs (lesson_note_id, school_id) values (new.id, new.school_id)
      on conflict (lesson_note_id) do update
        set status = 'pending', attempts = 0, last_error = null, run_after = now(),
            claimed_at = null, finished_at = null, question_count = null, model = null;
    else
      delete from public.quiz_jobs where lesson_note_id = new.id;
    end if;
  elsif tg_op = 'UPDATE' and old.status = 'approved' and new.status is distinct from 'approved' then
    delete from public.quiz_questions where lesson_note_id = new.id;
    delete from public.quiz_jobs where lesson_note_id = new.id;
  end if;
  return null;
end;
$function$;

create or replace function public.quiz_on_school_toggle()
returns trigger
language plpgsql security definer set search_path to 'public' as $function$
begin
  if new.ai_quiz_enabled and not coalesce(old.ai_quiz_enabled, false) then
    insert into public.quiz_jobs (lesson_note_id, school_id)
    select n.id, n.school_id from public.lesson_notes n
     where n.school_id = new.id and n.status = 'approved' and n.deleted_at is null
       and n.session = new.current_session and n.term = new.current_term
       and public.class_quiz_on(n.school_id, null, n.class_name)
       and not exists (select 1 from public.quiz_questions q where q.lesson_note_id = n.id)
    on conflict (lesson_note_id) do nothing;
  end if;
  return null;
end;
$function$;

create or replace function public.quiz_on_class_toggle()
returns trigger
language plpgsql security definer set search_path to 'public' as $function$
begin
  if new.quiz_enabled and not old.quiz_enabled then
    insert into public.quiz_jobs (lesson_note_id, school_id)
    select n.id, n.school_id
      from public.lesson_notes n
      join public.schools sc on sc.id = n.school_id
     where n.school_id = new.school_id and n.class_name = new.name
       and sc.ai_quiz_enabled
       and n.status = 'approved' and n.deleted_at is null
       and n.session = sc.current_session and n.term = sc.current_term
       and not exists (select 1 from public.quiz_questions q where q.lesson_note_id = n.id)
    on conflict (lesson_note_id) do nothing;
  end if;
  return null;
end;
$function$;
revoke execute on function public.quiz_on_class_toggle() from public, anon, authenticated;
drop trigger if exists trg_quiz_on_class_toggle on public.classes;
create trigger trg_quiz_on_class_toggle
  after update of quiz_enabled on public.classes
  for each row execute function public.quiz_on_class_toggle();

-- A like "as a child" only counts for a child whose class has quizzes on.
create or replace function public.toggle_post_like(p_post_id uuid, p_student_id uuid default null)
returns jsonb
language plpgsql security definer set search_path to 'public' as $function$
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

  if p_student_id is not null and not (
    exists (
      select 1 from public.students st
       where st.id = p_student_id
         and st.deleted_at is null
         and st.parent_email is not null
         and lower(st.parent_email) = lower(coalesce(auth.jwt() ->> 'email', '')))
    and public.student_quiz_active(p_student_id)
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
$function$;

-- Child profiles list only children whose class has quizzes on.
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
    insert into public.family_profile_students (student_id, profile_id)
    values (st.id, v_profile)
    on conflict (student_id) do update set profile_id = excluded.profile_id;
  end loop;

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
                      and lower(s.parent_email) = v_email
                      and public.student_quiz_active(s.id)), '[]'::jsonb)
               ) as j
          from public.family_profiles f
         where f.owner_id = uid
      ) x
     where x.kind_order = 0 or jsonb_array_length(x.j -> 'student_ids') > 0
  ), '[]'::jsonb);
end;
$$;
