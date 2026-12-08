-- Phase 3a: school onboarding with verification (machinery only).
-- Simulated 2026-12-08 (all checks passed).
--
-- Applying this changes NOTHING for anyone yet: every existing school is
-- 'approved', and new schools are still approved automatically, because
-- new_school_verification_status() returns 'approved'. That keeps the app
-- now in users' hands working (it has no "waiting for review" screen).
-- Phase 3b (20261209090100_p3b_verification_on.sql) switches it on once the
-- new app version is released.
--
-- What it does:
-- * schools gets verification_status (pending_review | approved | rejected),
--   rejection_reason, verified_by, verified_at, verification_photo_path and
--   verification_submitted_at. Every existing school is set to 'approved'
--   (the column is added with that default, so no row is rewritten and no
--   current school is affected). After 3b, new schools start as 'pending_review'.
-- * school_can_write() also needs 'approved', so a school waiting for review
--   cannot add students, fees, results, alerts, etc.
-- * Only a Trideta super admin can change the verification columns, except
--   through submit_school_verification() (the school's own photo).
-- * A private storage bucket for the live photo. The school admin can upload
--   only into their own school's folder, only while not approved. Only super
--   admins can read it (short-lived signed links).
-- * submit_school_verification(path) and review_school_verification(...)
--   RPCs; approval/rejection sends the school's admins an in-app push.

-- 1. Columns ---------------------------------------------------------------
alter table public.schools
  add column if not exists verification_status text not null default 'approved',
  add column if not exists rejection_reason text,
  add column if not exists verified_by uuid,
  add column if not exists verified_at timestamptz,
  add column if not exists verification_photo_path text,
  add column if not exists verification_submitted_at timestamptz;

alter table public.schools
  drop constraint if exists schools_verification_status_check;
alter table public.schools
  add constraint schools_verification_status_check
  check (verification_status in ('pending_review', 'approved', 'rejected'));

-- The status a new school starts with. 'approved' until Phase 3b.
create or replace function public.new_school_verification_status()
 returns text
 language sql
 immutable
 set search_path to 'public'
as $function$ select 'approved'::text $function$;

create index if not exists schools_pending_review_idx
  on public.schools (verification_submitted_at)
  where verification_status <> 'approved';

-- 2. Writes need an approved school --------------------------------------
create or replace function public.school_can_write(target_school_id uuid)
 returns boolean
 language sql
 stable security definer
 set search_path to 'public'
as $function$
  select public.is_super_admin() or exists (
    select 1 from public.schools s
    where s.id = target_school_id
      and s.subscription_status = 'active'
      and s.verification_status = 'approved'
      and (
        s.subscription_tier = 'tier_1'
        or s.is_free_granted
        or s.subscription_expiry_date is null
        or s.subscription_expiry_date >= current_date
      )
  );
$function$;

create or replace function public.school_is_verified(p_school_id uuid)
 returns boolean
 language sql
 stable security definer
 set search_path to 'public'
as $function$
  select coalesce(
    (select verification_status = 'approved' from public.schools where id = p_school_id),
    false);
$function$;
grant execute on function public.school_is_verified(uuid) to authenticated, service_role;

-- 3. Only Trideta changes the verification columns -----------------------
create or replace function public.guard_school_verification()
 returns trigger
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
begin
  if public.is_super_admin()
     or coalesce(current_setting('trideta.verification_write', true), '') = 'on' then
    return new;
  end if;
  if tg_op = 'INSERT' then
    -- A new school starts with the same status, whoever creates it.
    new.verification_status := public.new_school_verification_status();
    new.rejection_reason := null;
    new.verified_by := null;
    new.verified_at := null;
    new.verification_photo_path := null;
    new.verification_submitted_at := null;
    return new;
  end if;
  if new.verification_status is distinct from old.verification_status
     or new.rejection_reason is distinct from old.rejection_reason
     or new.verified_by is distinct from old.verified_by
     or new.verified_at is distinct from old.verified_at
     or new.verification_photo_path is distinct from old.verification_photo_path
     or new.verification_submitted_at is distinct from old.verification_submitted_at then
    raise exception 'Only Trideta can change a school''s verification.';
  end if;
  return new;
end;
$function$;

drop trigger if exists trg_guard_school_verification on public.schools;
create trigger trg_guard_school_verification
  before insert or update on public.schools
  for each row execute function public.guard_school_verification();

-- 4. Private bucket for the live photo -----------------------------------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('school_verification', 'school_verification', false, 1048576, array['image/jpeg'])
on conflict (id) do nothing;

drop policy if exists "School admin uploads own verification photo" on storage.objects;
create policy "School admin uploads own verification photo"
  on storage.objects as permissive for insert to authenticated
  with check (
    bucket_id = 'school_verification'
    and (storage.foldername(name))[1] = (select public.get_my_admin_school_id())::text
    and not public.school_is_verified((select public.get_my_admin_school_id()))
  );

drop policy if exists "Trideta reads verification photos" on storage.objects;
create policy "Trideta reads verification photos"
  on storage.objects as permissive for select to authenticated
  using (bucket_id = 'school_verification' and (select public.is_super_admin()));

-- 5. The school sends its photo ------------------------------------------
create or replace function public.submit_school_verification(p_photo_path text)
 returns void
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
declare
  v_school uuid := public.get_my_admin_school_id();
  v_status text;
  v_name text;
begin
  if v_school is null then
    raise exception 'Only the school admin can send the verification photo.';
  end if;
  select verification_status, name into v_status, v_name
    from public.schools where id = v_school for update;
  if v_status = 'approved' then
    raise exception 'This school is already verified.';
  end if;
  if p_photo_path is null or split_part(p_photo_path, '/', 1) <> v_school::text then
    raise exception 'The photo is not in this school''s folder.';
  end if;
  if not exists (select 1 from storage.objects
                 where bucket_id = 'school_verification' and name = p_photo_path) then
    raise exception 'The photo was not uploaded. Please try again.';
  end if;

  perform set_config('trideta.verification_write', 'on', true);
  update public.schools
     set verification_photo_path = p_photo_path,
         verification_submitted_at = now(),
         verification_status = 'pending_review',
         rejection_reason = null
   where id = v_school;
  perform set_config('trideta.verification_write', '', true);

  insert into public.admin_notifications (type, school_id, title, body)
  values ('new_school', v_school, 'School waiting for verification',
          coalesce(v_name, 'A school') || ' sent its verification photo.');
end;
$function$;
revoke all on function public.submit_school_verification(text) from public, anon;
grant execute on function public.submit_school_verification(text) to authenticated;

-- 6. Trideta approves or rejects -----------------------------------------
create or replace function public.review_school_verification(
  p_school_id uuid, p_approve boolean, p_reason text default null)
 returns void
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
declare
  v_admins uuid[];
  v_name text;
begin
  if not coalesce(public.is_super_admin(), false) then
    raise exception 'Only Trideta can verify schools.';
  end if;
  if not p_approve and coalesce(btrim(p_reason), '') = '' then
    raise exception 'Please give the reason for rejecting the school.';
  end if;

  update public.schools
     set verification_status = case when p_approve then 'approved' else 'rejected' end,
         rejection_reason = case when p_approve then null else left(btrim(p_reason), 500) end,
         verified_by = auth.uid(),
         verified_at = now()
   where id = p_school_id
  returning name into v_name;
  if not found then
    raise exception 'School not found.';
  end if;

  select array_agg(id) into v_admins
    from public.profiles
   where school_id = p_school_id and lower(role) in ('admin', 'principal');

  perform public.queue_notification(
    v_admins,
    case when p_approve then 'Your school is verified' else 'School verification needs attention' end,
    case when p_approve
      then coalesce(v_name, 'Your school') || ' has been approved. You can now set up your school.'
      else 'Trideta could not verify ' || coalesce(v_name, 'your school') || ': '
           || left(btrim(p_reason), 200) || ' Open Trideta to send a new photo.'
    end,
    jsonb_build_object('type', 'school_verification',
                       'status', case when p_approve then 'approved' else 'rejected' end),
    null);
end;
$function$;
revoke all on function public.review_school_verification(uuid, boolean, text) from public, anon;
grant execute on function public.review_school_verification(uuid, boolean, text) to authenticated;
