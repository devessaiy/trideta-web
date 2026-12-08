-- Phase 3b: switch school verification ON.
-- NOT APPLIED. Apply only after the app version with the "waiting for
-- review" screen is released and the forced-update gate requires it.
-- From then on every new school starts as 'pending_review' and cannot add
-- students, fees, results or staff until Trideta approves it.
-- Undo: run the same statement with 'approved'.
create or replace function public.new_school_verification_status()
 returns text
 language sql
 immutable
 set search_path to 'public'
as $function$ select 'pending_review'::text $function$;
