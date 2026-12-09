-- Phase 8, batch 3: drop a duplicated rule + indexes on columns used to join.
-- APPLIED 2026-12-09 (owner gave standing approval for Phase 8).
--
-- 1. schools had two parent read rules with the same condition (only the
--    table alias differed): "Parents can view their children's school" and
--    "...schools". Postgres ran both for every query. The first one stays.
-- 2. Indexes on foreign-key columns the app filters by (class lists, fee
--    payments, adjustment history, staff check-ins).
--
-- Simulated on live data 2026-12-09 (rolled back): 14 accounts (admin, teacher,
-- bursar, super admin, 10 parents from different schools) x 38 tables = 532
-- checks, all saw exactly the same rows; every parent still sees their school.
-- No data is touched.

drop policy if exists "Parents can view their children's schools" on public.schools;

create index if not exists exam_scores_class_idx              on public.exam_scores (class_id);
create index if not exists term_results_class_idx             on public.term_results (class_id);
create index if not exists staff_assignments_class_idx        on public.staff_assignments (class_id);
create index if not exists class_subjects_class_idx           on public.class_subjects (class_id);
create index if not exists affective_traits_class_idx         on public.affective_traits (class_id);
create index if not exists transactions_fee_idx               on public.transactions (fee_id);
create index if not exists finance_adjustment_log_student_idx on public.finance_adjustment_log (student_id);
create index if not exists staff_attendance_staff_idx         on public.staff_attendance (staff_id);

analyze public.exam_scores, public.term_results, public.staff_assignments, public.class_subjects,
        public.affective_traits, public.transactions, public.finance_adjustment_log, public.staff_attendance;
