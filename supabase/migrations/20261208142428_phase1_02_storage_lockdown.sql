-- PHASE 1 / 02: storage lockdown (C1, C2)
-- APPLIED to live 2026-12-08 (migration 20261208142428) with owner approval. Storage policy changes only. No file moved or deleted.
-- Needs 01 first (uses my_role() and get_my_school_id()).
--
-- Today: anyone on the internet (no login) can upload to student_passports and
-- school_logos, overwrite logos, and do anything (read, write, delete) in the
-- `passports` bucket (empty today). Anyone can also LIST every file, i.e. dump
-- the 2,049 student photos.
--
-- After:
--   * Uploads only by logged-in staff, into the paths the app already uses:
--       student_passports  <school_id>/...                 Admin
--       staff_passports    <school_id>/...                 Admin (adding/editing staff)
--                          staff_<own user id>_...         any staff, own photo (teacher app)
--                          bursar_<own user id>_...        any staff, own photo (bursar app)
--       school_logos       logos/logo_<school_id>_...      Admin
--                          <school_id>/...                 Admin
--   * Nobody can list or delete files except a Trideta super admin.
--   * Photos still DISPLAY exactly as now: the 4 buckets stay "public", and
--     public links (/object/public/...) are served without these policies.
--     Making photos private is the R2 phase (Phase 4).

begin;

drop policy "Public Access"                  on storage.objects; -- passports: ALL for anyone
drop policy "Authenticated Upload"           on storage.objects; -- student_passports insert, anyone
drop policy "Public View"                    on storage.objects; -- student_passports list, anyone
drop policy "Admin Upload Logos"             on storage.objects; -- school_logos insert, anyone
drop policy "Admin Update Logos"             on storage.objects; -- school_logos update, anyone
drop policy "Public View Logos"              on storage.objects; -- school_logos list, anyone
drop policy "Admins can upload staff photos" on storage.objects; -- staff_passports insert, any login
drop policy "Public can view staff photos"   on storage.objects; -- staff_passports list, anyone

-- One rule per bucket, used for insert, update and read. Read (select) is
-- needed because the app uploads some photos with upsert, which also reads.
create or replace function public.storage_write_allowed(p_bucket text, p_name text)
returns boolean
language sql
stable
security definer
set search_path to 'public'
as $$
  select case
    when auth.uid() is null then false
    when public.is_super_admin() then true
    when p_bucket = 'student_passports' then
      public.my_role() = 'admin'
      and split_part(p_name, '/', 1) = public.get_my_school_id()::text
    when p_bucket = 'staff_passports' then
      (public.my_role() = 'admin'
        and split_part(p_name, '/', 1) = public.get_my_school_id()::text)
      or (public.get_my_school_id() is not null
        and (p_name like 'staff\_'  || auth.uid()::text || '\_%'
          or p_name like 'bursar\_' || auth.uid()::text || '\_%'))
    when p_bucket = 'school_logos' then
      public.my_role() = 'admin'
      and (p_name like 'logos/logo\_' || public.get_my_school_id()::text || '\_%'
        or split_part(p_name, '/', 1) = public.get_my_school_id()::text)
    else false
  end;
$$;
revoke execute on function public.storage_write_allowed(text, text) from public, anon;
grant execute on function public.storage_write_allowed(text, text) to authenticated, service_role;

create policy "Trideta staff upload photos" on storage.objects
  as permissive for insert to authenticated
  with check (bucket_id in ('student_passports', 'staff_passports', 'school_logos')
              and public.storage_write_allowed(bucket_id, name));

create policy "Trideta staff replace photos" on storage.objects
  as permissive for update to authenticated
  using (bucket_id in ('student_passports', 'staff_passports', 'school_logos')
         and public.storage_write_allowed(bucket_id, name))
  with check (bucket_id in ('student_passports', 'staff_passports', 'school_logos')
              and public.storage_write_allowed(bucket_id, name));

create policy "Trideta staff read own photo paths" on storage.objects
  as permissive for select to authenticated
  using (bucket_id in ('student_passports', 'staff_passports', 'school_logos')
         and public.storage_write_allowed(bucket_id, name));

create policy "Super admins delete photos" on storage.objects
  as permissive for delete to authenticated
  using (bucket_id in ('passports', 'student_passports', 'staff_passports', 'school_logos')
         and public.is_super_admin());

commit;

-- ============================================================================
-- ROLLBACK (restores the exact live definitions from 2026-12-08)
-- ============================================================================
-- begin;
-- drop policy "Trideta staff upload photos" on storage.objects;
-- drop policy "Trideta staff replace photos" on storage.objects;
-- drop policy "Trideta staff read own photo paths" on storage.objects;
-- drop policy "Super admins delete photos" on storage.objects;
-- drop function public.storage_write_allowed(text, text);
-- create policy "Admin Update Logos" on storage.objects as permissive for update to public using ((bucket_id = 'school_logos'::text));
-- create policy "Admin Upload Logos" on storage.objects as permissive for insert to public with check ((bucket_id = 'school_logos'::text));
-- create policy "Admins can upload staff photos" on storage.objects as permissive for insert to authenticated with check ((bucket_id = 'staff_passports'::text));
-- create policy "Authenticated Upload" on storage.objects as permissive for insert to public with check ((bucket_id = 'student_passports'::text));
-- create policy "Public Access" on storage.objects as permissive for all to public using ((bucket_id = 'passports'::text));
-- create policy "Public View" on storage.objects as permissive for select to public using ((bucket_id = 'student_passports'::text));
-- create policy "Public View Logos" on storage.objects as permissive for select to public using ((bucket_id = 'school_logos'::text));
-- create policy "Public can view staff photos" on storage.objects as permissive for select to public using ((bucket_id = 'staff_passports'::text));
-- commit;
