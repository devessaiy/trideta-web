-- PHASE 1 / 06: deleting a student keeps their records (C11)
-- APPLIED to live 2026-12-08 (migration 20261208145727) with owner approval. No existing row was changed.
-- Adds 2 columns, 1 trigger, 2 access rules, changes 1 function and 10 foreign-key rules.
--
-- Today (ON DELETE CASCADE):
--   * deleting a STUDENT deletes their payments, scores, term results,
--     traits, attendance and alumni record;
--   * deleting a CLASS deletes every student in it, with all of the above.
--
-- After:
--   * Deleting a student still works from the same button, but the student
--     row is kept and marked deleted (deleted_at, deleted_by). The student
--     disappears from every list in the app, for every role, and stops
--     counting toward the plan's student limit. Their payment receipts,
--     scores, term results, traits and attendance stay in the database,
--     still linked to them, for the school's records. Payments still count
--     in the school's income totals.
--   * Parents stop seeing a deleted child and stop getting alert pushes
--     for that child (is_active is set to false).
--   * A deleted student is taken out of their class (class_id cleared,
--     class name text kept), so an emptied class can still be deleted.
--   * Deleting a class is refused while it still has (non-deleted)
--     students or any scores/results; the app already shows a message.
--   * Foreign keys become RESTRICT, so no delete can ever wipe these
--     records, even one done outside the app.
--   * A real (permanent) delete is possible only from the server side
--     (SQL editor / service role) with trideta.hard_delete = 'on', and
--     even then only if the student has no records.
-- Unchanged: class_subjects and staff_assignments still follow their class;
-- deleting a whole school (super admin only) still removes its data.

begin;

-- 1. Mark instead of delete --------------------------------------------------
alter table public.students
  add column if not exists deleted_at timestamptz,
  add column if not exists deleted_by uuid;

create or replace function public.soft_delete_student()
returns trigger
language plpgsql
security definer
set search_path to 'public'
as $$
begin
  -- Permanent delete: server side only, on purpose. FKs below still refuse
  -- it while the student has any records.
  if auth.uid() is null and current_setting('trideta.hard_delete', true) = 'on' then
    return old;
  end if;

  update public.students
     set deleted_at = now(),
         deleted_by = auth.uid(),
         is_active  = false,
         class_id   = null
   where id = old.id;

  return null;  -- skip the real delete; the row is kept
end;
$$;
revoke execute on function public.soft_delete_student() from public, anon, authenticated;

create trigger trg_soft_delete_student
  before delete on public.students
  for each row execute function public.soft_delete_student();

-- 2. Hide deleted students from everyone in the app ---------------------------
create policy "Deleted students are hidden" on public.students
  as restrictive for select to authenticated
  using (deleted_at is null);

create policy "Deleted students cannot be edited" on public.students
  as restrictive for update to authenticated
  using (deleted_at is null);

-- 3. Deleted students don't count toward the plan's student limit ------------
create or replace function public.enforce_student_cap()
returns trigger
language plpgsql
security definer
set search_path to 'public'
as $$
declare
  v_cap integer;
  v_count integer;
  v_tier text;
  v_free boolean;
begin
  select subscription_tier, is_free_granted into v_tier, v_free
  from public.schools where id = new.school_id;

  if v_free then
    return new;
  end if;

  select student_cap into v_cap from public.subscription_tiers where tier = v_tier;
  if v_cap is null then
    return new;
  end if;

  select count(*) into v_count from public.students
   where school_id = new.school_id and deleted_at is null;

  if v_count > v_cap then
    perform set_config('app.bypass_subscription_protection', 'true', true);

    update public.schools
    set subscription_status = 'paused_payment',
        status_changed_at = now(),
        status_change_reason = format('Auto-paused: exceeded %s student cap (%s)', v_tier, v_cap)
    where id = new.school_id and subscription_status = 'active';

    insert into public.subscription_audit_log (school_id, action, previous_value, new_value, reason)
    values (
      new.school_id, 'auto_pause_cap_exceeded', 'active', 'paused_payment',
      format('Student count %s exceeded %s cap of %s', v_count, v_tier, v_cap)
    );
  end if;

  return new;
end;
$$;

-- 4. Records can never be wiped by a delete (CASCADE -> RESTRICT) -------------
-- NOT VALID + VALIDATE keeps the lock short; the tables are small (<15k rows).
alter table public.students drop constraint students_class_id_fkey,
  add constraint students_class_id_fkey foreign key (class_id)
  references public.classes(id) on delete restrict not valid;

alter table public.transactions drop constraint transactions_student_id_fkey,
  add constraint transactions_student_id_fkey foreign key (student_id)
  references public.students(id) on delete restrict not valid;

alter table public.exam_scores drop constraint exam_scores_student_id_fkey,
  add constraint exam_scores_student_id_fkey foreign key (student_id)
  references public.students(id) on delete restrict not valid;
alter table public.exam_scores drop constraint exam_scores_class_id_fkey,
  add constraint exam_scores_class_id_fkey foreign key (class_id)
  references public.classes(id) on delete restrict not valid;

alter table public.term_results drop constraint term_results_student_id_fkey,
  add constraint term_results_student_id_fkey foreign key (student_id)
  references public.students(id) on delete restrict not valid;
alter table public.term_results drop constraint term_results_class_id_fkey,
  add constraint term_results_class_id_fkey foreign key (class_id)
  references public.classes(id) on delete restrict not valid;

alter table public.affective_traits drop constraint affective_traits_student_id_fkey,
  add constraint affective_traits_student_id_fkey foreign key (student_id)
  references public.students(id) on delete restrict not valid;
alter table public.affective_traits drop constraint affective_traits_class_id_fkey,
  add constraint affective_traits_class_id_fkey foreign key (class_id)
  references public.classes(id) on delete restrict not valid;

alter table public.attendance drop constraint attendance_student_id_fkey,
  add constraint attendance_student_id_fkey foreign key (student_id)
  references public.students(id) on delete restrict not valid;

alter table public.alumni drop constraint alumni_student_id_fkey,
  add constraint alumni_student_id_fkey foreign key (student_id)
  references public.students(id) on delete restrict not valid;

alter table public.students         validate constraint students_class_id_fkey;
alter table public.transactions     validate constraint transactions_student_id_fkey;
alter table public.exam_scores      validate constraint exam_scores_student_id_fkey;
alter table public.exam_scores      validate constraint exam_scores_class_id_fkey;
alter table public.term_results     validate constraint term_results_student_id_fkey;
alter table public.term_results     validate constraint term_results_class_id_fkey;
alter table public.affective_traits validate constraint affective_traits_student_id_fkey;
alter table public.affective_traits validate constraint affective_traits_class_id_fkey;
alter table public.attendance       validate constraint attendance_student_id_fkey;
alter table public.alumni           validate constraint alumni_student_id_fkey;

commit;

-- To bring a deleted student back (SQL editor):
--   update public.students set deleted_at = null, deleted_by = null, is_active = true
--    where id = '<student id>';
--   then put them in a class from Student Management.

-- ============================================================================
-- ROLLBACK (as live on 2026-12-08). Run only while no student is marked
-- deleted, or first restore them with the update above; otherwise they would
-- reappear in every list.
-- ============================================================================
-- begin;
-- drop trigger trg_soft_delete_student on public.students;
-- drop function public.soft_delete_student();
-- drop policy "Deleted students are hidden" on public.students;
-- drop policy "Deleted students cannot be edited" on public.students;
-- (enforce_student_cap: re-create without "and deleted_at is null")
-- alter table public.students drop column deleted_at, drop column deleted_by;
-- alter table public.students drop constraint students_class_id_fkey, add constraint students_class_id_fkey foreign key (class_id) references public.classes(id) on delete cascade;
-- alter table public.transactions drop constraint transactions_student_id_fkey, add constraint transactions_student_id_fkey foreign key (student_id) references public.students(id) on delete cascade;
-- alter table public.exam_scores drop constraint exam_scores_student_id_fkey, add constraint exam_scores_student_id_fkey foreign key (student_id) references public.students(id) on delete cascade;
-- alter table public.exam_scores drop constraint exam_scores_class_id_fkey, add constraint exam_scores_class_id_fkey foreign key (class_id) references public.classes(id) on delete cascade;
-- alter table public.term_results drop constraint term_results_student_id_fkey, add constraint term_results_student_id_fkey foreign key (student_id) references public.students(id) on delete cascade;
-- alter table public.term_results drop constraint term_results_class_id_fkey, add constraint term_results_class_id_fkey foreign key (class_id) references public.classes(id) on delete cascade;
-- alter table public.affective_traits drop constraint affective_traits_student_id_fkey, add constraint affective_traits_student_id_fkey foreign key (student_id) references public.students(id) on delete cascade;
-- alter table public.affective_traits drop constraint affective_traits_class_id_fkey, add constraint affective_traits_class_id_fkey foreign key (class_id) references public.classes(id) on delete cascade;
-- alter table public.attendance drop constraint attendance_student_id_fkey, add constraint attendance_student_id_fkey foreign key (student_id) references public.students(id) on delete cascade;
-- alter table public.alumni drop constraint alumni_student_id_fkey, add constraint alumni_student_id_fkey foreign key (student_id) references public.students(id) on delete cascade;
-- commit;
