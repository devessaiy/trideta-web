-- P15: weekly quiz leaderboard and "quiz stars of the week" posts, with the parent's permission.
--
-- * The leaderboard is worked out from quiz_attempts (nothing new is stored for it).
--   Week = Monday to Sunday, Lagos time. Points = the sum of each child's best mark (0-100)
--   on every quiz they took that week, so practising more and scoring well both count.
--   Ties: more quizzes, then whoever finished first.
-- * Only school admins see the leaderboard. A child's name can only go into a post once
--   their parent has said yes (topper_consents). The post is written on the server, so the
--   app cannot add a child whose parent said no. One toppers post per school per week.
-- * Posts show first name, last initial and class only. No photos.
--
-- ROLLBACK (drops only what this file adds; posts already made stay as normal posts):
--   drop function if exists public.quiz_week_board(uuid, date, int);
--   drop function if exists public.quiz_weekly_leaderboard(date);
--   drop function if exists public.ask_topper_consent(uuid);
--   drop function if exists public.set_topper_consent(uuid, boolean);
--   drop function if exists public.my_topper_consents();
--   drop function if exists public.post_quiz_toppers(date, uuid[], text, boolean);
--   drop table if exists public.quiz_topper_posts;
--   drop table if exists public.topper_consents;

create table if not exists public.topper_consents (
  student_id  uuid primary key references public.students(id) on delete cascade,
  school_id   uuid not null references public.schools(id) on delete cascade,
  status      text not null check (status in ('asked', 'allowed', 'declined')),
  asked_by    uuid references auth.users(id) on delete set null,
  asked_at    timestamptz,
  decided_by  uuid references auth.users(id) on delete set null,
  decided_at  timestamptz
);
create index if not exists topper_consents_school_idx on public.topper_consents (school_id);

create table if not exists public.quiz_topper_posts (
  school_id  uuid not null references public.schools(id) on delete cascade,
  week_start date not null,
  post_id    uuid references public.posts(id) on delete set null,
  created_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  primary key (school_id, week_start)
);

alter table public.topper_consents enable row level security;
alter table public.quiz_topper_posts enable row level security;
revoke all on public.topper_consents, public.quiz_topper_posts from anon, authenticated;

-- Monday of the week [p_day] falls in (Lagos time).
create or replace function public.quiz_week_start(p_day date default null)
returns date language sql stable set search_path to 'public' as $$
  select date_trunc('week', coalesce(p_day, (now() at time zone 'Africa/Lagos')::date))::date;
$$;

-- The ranked board for one school and week. Internal: callers check who is asking.
create or replace function public.quiz_week_board(p_school uuid, p_week date, p_limit int default 20)
returns table (rank int, student_id uuid, name text, class_name text, points int, quizzes int, consent text)
language sql stable security definer set search_path to 'public' as $$
  with wk as (
    select public.quiz_week_start(p_week) as d
  ),
  best as (
    select a.student_id, a.lesson_note_id,
           max(round(100.0 * a.score / nullif(a.total, 0)))::int as pct,
           max(a.created_at) as last_at
      from public.quiz_attempts a, wk
     where a.school_id = p_school
       and a.total > 0
       and a.created_at >= (wk.d::timestamp at time zone 'Africa/Lagos')
       and a.created_at <  ((wk.d + 7)::timestamp at time zone 'Africa/Lagos')
     group by a.student_id, a.lesson_note_id
  ),
  totals as (
    select b.student_id, sum(b.pct)::int as points, count(*)::int as quizzes, max(b.last_at) as last_at
      from best b group by b.student_id
  )
  select (row_number() over (order by t.points desc, t.quizzes desc, t.last_at asc))::int,
         s.id,
         btrim(case when s.first_name = lower(s.first_name) then initcap(btrim(s.first_name))
                    else btrim(coalesce(s.first_name, '')) end
               || ' ' || coalesce(upper(left(btrim(s.last_name), 1)) || '.', '')),
         coalesce(c.name, s.class_level),
         t.points, t.quizzes,
         coalesce(tc.status, 'none')
    from totals t
    join public.students s on s.id = t.student_id and s.deleted_at is null and s.school_id = p_school
    left join public.classes c on c.id = s.class_id
    left join public.topper_consents tc on tc.student_id = s.id
   order by t.points desc, t.quizzes desc, t.last_at asc
   limit greatest(1, least(coalesce(p_limit, 20), 50));
$$;
revoke execute on function public.quiz_week_board(uuid, date, int) from public, anon, authenticated;

-- For the school admin: this (or another) week's top 20, with each parent's answer.
create or replace function public.quiz_weekly_leaderboard(p_week date default null)
returns jsonb
language plpgsql stable security definer set search_path to 'public' as $$
declare
  v_school uuid := public.get_my_admin_school_id();
  v_week date := public.quiz_week_start(p_week);
begin
  if v_school is null then
    raise exception 'Only school admins can see the quiz leaderboard.';
  end if;
  return jsonb_build_object(
    'week_start', v_week,
    'posted', exists (select 1 from public.quiz_topper_posts p where p.school_id = v_school and p.week_start = v_week),
    'rows', coalesce((select jsonb_agg(to_jsonb(b) order by b.rank)
                        from public.quiz_week_board(v_school, v_week, 20) b), '[]'::jsonb));
end;
$$;
revoke execute on function public.quiz_weekly_leaderboard(date) from public, anon;
grant execute on function public.quiz_weekly_leaderboard(date) to authenticated;

-- The admin asks a parent whether their child may be named in a toppers post.
create or replace function public.ask_topper_consent(p_student uuid)
returns text
language plpgsql security definer set search_path to 'public' as $$
declare
  v_school uuid := public.get_my_admin_school_id();
  s record;
  c public.topper_consents%rowtype;
  v_parent uuid;
  v_school_name text;
begin
  select st.id, st.school_id, st.first_name, st.parent_email into s
    from public.students st where st.id = p_student and st.deleted_at is null;
  if v_school is null or s.id is null or s.school_id <> v_school then
    raise exception 'Not allowed.';
  end if;
  select * into c from public.topper_consents where student_id = p_student;
  if c.status = 'allowed' then
    return 'allowed';
  end if;
  if c.status = 'declined' and c.decided_at > now() - interval '30 days' then
    raise exception 'The parent said no recently. You can ask again 30 days after their answer.';
  end if;
  if c.status = 'asked' and c.asked_at > now() - interval '3 days' then
    raise exception 'You already asked. Please give the parent a few days to answer.';
  end if;
  insert into public.topper_consents (student_id, school_id, status, asked_by, asked_at)
  values (p_student, v_school, 'asked', auth.uid(), now())
  on conflict (student_id) do update
    set status = 'asked', asked_by = excluded.asked_by, asked_at = excluded.asked_at,
        decided_by = null, decided_at = null;

  select u.id into v_parent from auth.users u
   where s.parent_email is not null and lower(u.email) = lower(s.parent_email) limit 1;
  if v_parent is not null then
    select name into v_school_name from public.schools where id = v_school;
    perform public.queue_notification(
      array[v_parent],
      'Celebrate ' || coalesce(s.first_name, 'your child') || '?',
      coalesce(v_school_name, 'The school') || ' would like to name ' || coalesce(s.first_name, 'your child')
        || ' as a weekly quiz star. Open Trideta to say yes or no.',
      jsonb_build_object('type', 'topper_consent', 'id', p_student),
      'topper-consent-' || p_student::text || '-' || to_char(now(), 'YYYYMMDDHH24MI'));
  end if;
  return 'asked';
end;
$$;
revoke execute on function public.ask_topper_consent(uuid) from public, anon;
grant execute on function public.ask_topper_consent(uuid) to authenticated;

-- The parent answers (and can change their answer at any time).
create or replace function public.set_topper_consent(p_student uuid, p_allow boolean)
returns void
language plpgsql security definer set search_path to 'public' as $$
declare v_school uuid;
begin
  if not public.is_parent_of_student(p_student) then
    raise exception 'Not allowed.';
  end if;
  select school_id into v_school from public.students where id = p_student and deleted_at is null;
  if v_school is null then
    raise exception 'Not allowed.';
  end if;
  insert into public.topper_consents (student_id, school_id, status, decided_by, decided_at)
  values (p_student, v_school, case when p_allow then 'allowed' else 'declined' end, auth.uid(), now())
  on conflict (student_id) do update
    set status = excluded.status, decided_by = excluded.decided_by, decided_at = excluded.decided_at;
end;
$$;
revoke execute on function public.set_topper_consent(uuid, boolean) from public, anon;
grant execute on function public.set_topper_consent(uuid, boolean) to authenticated;

-- The parent's children with the school's question and their answer.
create or replace function public.my_topper_consents()
returns jsonb
language sql stable security definer set search_path to 'public' as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'student_id', s.id,
           'first_name', s.first_name,
           'school_name', sc.name,
           'status', coalesce(tc.status, 'none'),
           'asked_at', tc.asked_at) order by s.first_name), '[]'::jsonb)
    from public.students s
    join public.schools sc on sc.id = s.school_id
    left join public.topper_consents tc on tc.student_id = s.id
   where s.deleted_at is null
     and s.parent_email is not null
     and lower(s.parent_email) = lower(coalesce(auth.jwt() ->> 'email', ''));
$$;
revoke execute on function public.my_topper_consents() from public, anon;
grant execute on function public.my_topper_consents() to authenticated;

-- The admin posts this week's stars (1 to 3 children from the top 10, each with permission).
create or replace function public.post_quiz_toppers(p_week date, p_students uuid[], p_visibility text, p_for_students boolean)
returns uuid
language plpgsql security definer set search_path to 'public' as $$
declare
  v_school uuid := public.get_my_admin_school_id();
  v_week date := public.quiz_week_start(p_week);
  v_ids uuid[];
  v_body text;
  v_post uuid;
  r record;
  n int := 0;
  v_medal text[] := array['🥇', '🥈', '🥉'];
begin
  if v_school is null then
    raise exception 'Only school admins can post quiz stars.';
  end if;
  if not public.school_can_write(v_school) then
    raise exception 'Your school cannot post right now (check its subscription or verification).';
  end if;
  if coalesce(p_visibility, '') not in ('public', 'school') then
    raise exception 'Choose who can see the post.';
  end if;
  if v_week > public.quiz_week_start(null) then
    raise exception 'That week has not started yet.';
  end if;
  select array_agg(distinct x) into v_ids from unnest(p_students) x where x is not null;
  if coalesce(cardinality(v_ids), 0) not between 1 and 3 then
    raise exception 'Choose one to three children.';
  end if;
  if exists (select 1 from public.quiz_topper_posts where school_id = v_school and week_start = v_week) then
    raise exception 'Quiz stars for this week were already posted.';
  end if;

  for r in
    select b.* from public.quiz_week_board(v_school, v_week, 10) b
     where b.student_id = any (v_ids) order by b.rank
  loop
    if r.consent <> 'allowed' then
      raise exception '%''s parent has not allowed this yet.', r.name;
    end if;
    n := n + 1;
    v_body := coalesce(v_body || E'\n', '') || v_medal[n] || ' ' || r.name || ' (' || coalesce(r.class_name, '') || ') — '
              || r.points || ' points from ' || r.quizzes || case when r.quizzes = 1 then ' quiz' else ' quizzes' end;
  end loop;
  if n <> cardinality(v_ids) then
    raise exception 'Only children in this week''s top 10 can be posted.';
  end if;

  v_body := 'Congratulations to our quiz stars for the week of ' || to_char(v_week, 'FMDD Mon YYYY') || E'!\n\n'
            || v_body || E'\n\nWell done! Keep practising with Trideta quizzes.';
  insert into public.posts (school_id, author_type, author_id, visibility, title, body, media, media_thumbs, status, for_students)
  values (v_school, 'school', auth.uid(), p_visibility, 'Quiz stars of the week', v_body, '{}', '{}', 'approved',
          coalesce(p_for_students, true))
  returning id into v_post;
  insert into public.quiz_topper_posts (school_id, week_start, post_id, created_by)
  values (v_school, v_week, v_post, auth.uid());
  return v_post;
end;
$$;
revoke execute on function public.post_quiz_toppers(date, uuid[], text, boolean) from public, anon;
grant execute on function public.post_quiz_toppers(date, uuid[], text, boolean) to authenticated;
