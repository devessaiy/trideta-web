-- Phase 4 step 2: copying photos to R2 (copy only, nothing existing changes).
--
-- storage_migration records every photo copied to R2: the old public link,
-- the new R2 key, its size and SHA-256 (checked against the original). It is
-- also the undo list for step 3: any photo column can be put back from it.
-- Only the service role can read or write it.
--
-- photo_migration_todo(n) lists the next photos still to copy: only files a
-- student, staff profile or school logo actually uses (unused files stay in
-- Supabase), with the school each belongs to.

create table if not exists public.storage_migration (
  old_url     text primary key,
  kind        text not null check (kind in ('student_passports', 'staff_passports', 'school_logos')),
  school_id   uuid not null,
  bucket      text not null,
  object_name text not null,
  new_key     text not null unique,
  size_bytes  bigint not null,
  sha256      text not null,
  copied_at   timestamptz not null default now(),
  switched_at timestamptz
);
alter table public.storage_migration enable row level security;
revoke all on public.storage_migration from anon, authenticated;

create or replace function public.photo_migration_todo(p_limit integer default 25)
 returns table (old_url text, kind text, school_id uuid, bucket text, object_name text)
 language sql
 stable security definer
 set search_path to 'public'
as $function$
  with refs as (
    select passport_url as u, 'student_passports' as k, s.school_id as sid
      from public.students s where passport_url like 'http%'
    union all
    select passport_url, 'staff_passports', p.school_id
      from public.profiles p where passport_url like 'http%' and p.school_id is not null
    union all
    select logo_url, 'school_logos', sc.id
      from public.schools sc where logo_url like 'http%'
  ), parsed as (
    select distinct on (u) u, k, sid,
           substring(u from '/storage/v1/object/public/([^/]+)/') as b,
           substring(u from '/storage/v1/object/public/[^/]+/([^?]+)') as n
      from refs
     order by u, k
  )
  select p.u, p.k, p.sid, p.b, p.n
    from parsed p
   where p.b is not null and p.sid is not null
     and not exists (select 1 from public.storage_migration m where m.old_url = p.u)
     and exists (select 1 from storage.objects o where o.bucket_id = p.b and o.name = p.n)
   limit greatest(1, least(coalesce(p_limit, 25), 100));
$function$;
revoke all on function public.photo_migration_todo(integer) from public, anon, authenticated;
grant execute on function public.photo_migration_todo(integer) to service_role;
