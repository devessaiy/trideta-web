-- Phase 4 step 3: point the photo columns at the R2 copies.
-- APPLIED 2026-12-15 (owner approved) as migration "p4_switch_photo_links": 1,588 students, 22 staff, 7 logos.
--
-- Only run when ALL of these are true:
--   1. App 2.2.0+11 (reads R2 photos) is released and the update gate forces it.
--   2. The copy has finished (owner dashboard > Settings > Copy photos to R2)
--      and photo_migration_todo(100) returns no rows.
--   3. The R2 copies were spot-checked in the app.
--
-- Only rows whose link is exactly an old link with a verified copy change.
-- The old Supabase files stay where they are, untouched, for at least 30 days.
--
-- UNDO (puts every link back, one statement per column):
--   update public.students s set passport_url = m.old_url
--     from public.storage_migration m where s.passport_url = m.new_key;
--   update public.profiles p set passport_url = m.old_url
--     from public.storage_migration m where p.passport_url = m.new_key;
--   update public.schools sc set logo_url = m.old_url
--     from public.storage_migration m where sc.logo_url = m.new_key;
--   update public.storage_migration set switched_at = null;

begin;

update public.students s
   set passport_url = m.new_key
  from public.storage_migration m
 where s.passport_url = m.old_url;

update public.profiles p
   set passport_url = m.new_key
  from public.storage_migration m
 where p.passport_url = m.old_url;

update public.schools sc
   set logo_url = m.new_key
  from public.storage_migration m
 where sc.logo_url = m.old_url;

update public.storage_migration
   set switched_at = now()
 where switched_at is null;

commit;
