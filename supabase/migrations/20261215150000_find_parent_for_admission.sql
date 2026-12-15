-- Admission: find an existing parent by login ID across ALL schools, so a
-- child at a new school links to the same parent account as their siblings.
--
-- Called by student_admission_screen.dart. School admins and the Trideta owner
-- only. Returns as little as possible about other schools:
--   staff          true when the email belongs to an admin, principal, teacher,
--                  bursar or the owner (the app shows the staff-email message)
--   found          a parent with this login ID has a child somewhere on Trideta
--   parent_name    to fill the form (read-only)
--   login_id       the exact parent_email to save on the new student row
--   account_exists a Trideta login already exists for that ID (no password needed)
--   sibling_name   first name of a sibling ONLY when that sibling is in the
--                  caller's own school; null otherwise (never which school)
--
-- Phone logins are stored as '<E.164>@trideta.com'; the phone is normalised the
-- same way the app does (spaces removed, leading 0 -> +234, no + -> +234).
--
-- Undo: drop function public.find_parent_for_admission(text, text);

create or replace function public.find_parent_for_admission(p_email text, p_phone text)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'public', 'auth'
as $function$
declare
  v_my_school uuid;
  v_login     text;
  v_phone     text := regexp_replace(coalesce(p_phone, ''), '\s+', '', 'g');
  v_staff     boolean := false;
  v_row       record;
  v_sibling   text;
  v_account   boolean;
begin
  if auth.uid() is null then
    raise exception 'not allowed' using errcode = '42501';
  end if;

  select pr.school_id into v_my_school
  from public.profiles pr
  where pr.id = auth.uid() and lower(pr.role) = 'admin' and pr.school_id is not null;

  if v_my_school is null and not public.is_super_admin() then
    raise exception 'not allowed' using errcode = '42501';
  end if;

  if v_phone <> '' then
    if left(v_phone, 1) = '0' then
      v_phone := '+234' || substr(v_phone, 2);
    elsif left(v_phone, 1) <> '+' then
      v_phone := '+234' || v_phone;
    end if;
    if length(v_phone) < 13 then
      return jsonb_build_object('staff', false, 'found', false);
    end if;
    v_login := v_phone || '@trideta.com';
  else
    v_login := lower(btrim(coalesce(p_email, '')));
    if v_login = '' or position('@' in v_login) = 0 then
      return jsonb_build_object('staff', false, 'found', false);
    end if;

    v_staff := exists (
                 select 1 from auth.users u
                 join public.profiles p on p.id = u.id
                 where lower(u.email) = v_login
                   and lower(btrim(p.role)) in ('admin', 'principal', 'teacher', 'bursar', 'finance')
               )
            or exists (
                 select 1 from auth.users u
                 join public.super_admins s on s.id = u.id
                 where lower(u.email) = v_login
               );
    if v_staff then
      return jsonb_build_object('staff', true, 'found', false);
    end if;
  end if;

  -- Prefer a sibling in the caller's own school, then the newest anywhere.
  select s.parent_name, s.parent_email, s.first_name, s.school_id
    into v_row
  from public.students s
  where lower(s.parent_email) = v_login
    and s.deleted_at is null
  order by (s.school_id = v_my_school) desc nulls last, s.created_at desc nulls last
  limit 1;

  if not found then
    return jsonb_build_object('staff', false, 'found', false);
  end if;

  if v_row.school_id = v_my_school then
    v_sibling := v_row.first_name;
  end if;

  v_account := exists (select 1 from auth.users u where lower(u.email) = v_login);

  return jsonb_build_object(
    'staff', false,
    'found', true,
    'parent_name', coalesce(v_row.parent_name, ''),
    'login_id', v_row.parent_email,
    'account_exists', v_account,
    'sibling_name', v_sibling
  );
end;
$function$;

revoke all on function public.find_parent_for_admission(text, text) from public, anon;
grant execute on function public.find_parent_for_admission(text, text) to authenticated;
