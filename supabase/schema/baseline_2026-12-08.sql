-- ============================================================================
-- Trideta: live database snapshot, public schema (+ storage policies)
-- Project: tkuupmyrodazfrrembsc   Taken: 2026-12-08   Postgres 17
--
-- READ THIS FIRST
-- * This is a REFERENCE SNAPSHOT of what is live, not a migration. It lives
--   outside supabase/migrations on purpose so `supabase db push` never runs it.
-- * It was generated from the database catalog (the Supabase CLI / pg_dump is
--   blocked on this machine by Windows Application Control). Each section was
--   checked against an md5 computed on the server (ignoring CR and trailing
--   spaces): tables, indexes/RLS/policies/triggers, and functions all match.
-- * Not included: data, auth/storage internals, Supabase-managed schemas.
-- * Extensions in use: plpgsql, pg_stat_statements, uuid-ossp, pgcrypto,
--   supabase_vault, pg_net, pg_cron.
-- * The anon key that appears in a few trigger/function bodies is the PUBLIC
--   anon key (it already ships inside the app). No secret keys are in here.
-- * Order to rebuild: tables -> functions -> indexes/RLS/policies/triggers.
-- ============================================================================

-- ============================================================================
-- 1. Tables (columns, defaults, primary/unique/check/foreign keys)
-- ============================================================================
create table if not exists public.activity_logs (
  id uuid default gen_random_uuid() not null,
  school_id uuid not null,
  user_id uuid,
  module text not null,
  action text not null,
  created_at timestamp with time zone default now() not null,
  constraint activity_logs_pkey PRIMARY KEY (id),
  constraint activity_logs_school_id_fkey FOREIGN KEY (school_id) REFERENCES schools(id) ON DELETE CASCADE,
  constraint activity_logs_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE SET NULL
);

create table if not exists public.admin_notifications (
  id uuid default gen_random_uuid() not null,
  type text not null,
  school_id uuid,
  title text not null,
  body text not null,
  is_read boolean default false not null,
  created_at timestamp with time zone default now() not null,
  constraint admin_notifications_pkey PRIMARY KEY (id),
  constraint admin_notifications_school_id_fkey FOREIGN KEY (school_id) REFERENCES schools(id),
  constraint admin_notifications_type_check CHECK ((type = ANY (ARRAY['new_school'::text, 'new_student'::text, 'new_parent'::text, 'subscription_expired'::text, 'subscription_expiring_soon'::text])))
);

create table if not exists public.affective_traits (
  id uuid default gen_random_uuid() not null,
  school_id uuid,
  student_id uuid,
  academic_session text not null,
  term text not null,
  class_level text not null,
  punctuality integer default 5,
  neatness integer default 5,
  honesty integer default 5,
  peer_relationship integer default 5,
  manual_dexterity integer default 5,
  class_teacher_remark text,
  created_at timestamp with time zone default now(),
  updated_at timestamp with time zone default now(),
  class_id uuid,
  constraint affective_traits_student_id_academic_session_term_key UNIQUE (student_id, academic_session, term),
  constraint affective_traits_pkey PRIMARY KEY (id),
  constraint affective_traits_class_id_fkey FOREIGN KEY (class_id) REFERENCES classes(id) ON DELETE CASCADE,
  constraint affective_traits_school_id_fkey FOREIGN KEY (school_id) REFERENCES schools(id) ON DELETE CASCADE,
  constraint affective_traits_student_id_fkey FOREIGN KEY (student_id) REFERENCES students(id) ON DELETE CASCADE
);

create table if not exists public.alert_reads (
  id uuid default uuid_generate_v4() not null,
  alert_id uuid not null,
  user_id uuid not null,
  read_at timestamp with time zone default now(),
  constraint alert_reads_alert_id_user_id_key UNIQUE (alert_id, user_id),
  constraint alert_reads_pkey PRIMARY KEY (id),
  constraint alert_reads_alert_id_fkey FOREIGN KEY (alert_id) REFERENCES alerts(id) ON DELETE CASCADE,
  constraint alert_reads_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE
);

create table if not exists public.alerts (
  id uuid default gen_random_uuid() not null,
  school_id uuid,
  title text not null,
  message text not null,
  type text not null,
  created_at timestamp with time zone default now(),
  student_id uuid,
  constraint alerts_pkey PRIMARY KEY (id),
  constraint alerts_school_id_fkey FOREIGN KEY (school_id) REFERENCES schools(id) ON DELETE CASCADE
);

create table if not exists public.alumni (
  id uuid default uuid_generate_v4() not null,
  school_id uuid,
  student_id uuid,
  graduation_session text not null,
  status text default 'Graduating soon'::text,
  created_at timestamp with time zone default now(),
  constraint alumni_pkey PRIMARY KEY (id),
  constraint alumni_school_id_fkey FOREIGN KEY (school_id) REFERENCES schools(id) ON DELETE CASCADE,
  constraint alumni_student_id_fkey FOREIGN KEY (student_id) REFERENCES students(id) ON DELETE CASCADE
);

create table if not exists public.attendance (
  id uuid default gen_random_uuid() not null,
  school_id uuid,
  student_id uuid,
  class_level text not null,
  date date not null,
  status text not null,
  recorded_by uuid,
  created_at timestamp with time zone default now(),
  academic_session text,
  term text,
  constraint attendance_student_id_date_key UNIQUE (student_id, date),
  constraint attendance_pkey PRIMARY KEY (id),
  constraint attendance_recorded_by_fkey FOREIGN KEY (recorded_by) REFERENCES profiles(id) ON DELETE SET NULL,
  constraint attendance_school_id_fkey FOREIGN KEY (school_id) REFERENCES schools(id) ON DELETE CASCADE,
  constraint attendance_student_id_fkey FOREIGN KEY (student_id) REFERENCES students(id) ON DELETE CASCADE,
  constraint attendance_status_check CHECK ((status = ANY (ARRAY['Punctual'::text, 'Late'::text, 'Absent'::text, 'Sick'::text])))
);

create table if not exists public.class_subjects (
  id uuid default gen_random_uuid() not null,
  is_compulsory boolean default false,
  created_at timestamp with time zone default timezone('utc'::text, now()) not null,
  type text,
  school_id uuid,
  class_name text,
  subject_name text,
  class_id uuid,
  constraint unique_school_class_subject UNIQUE (school_id, class_name, subject_name),
  constraint class_subjects_pkey PRIMARY KEY (id),
  constraint class_subjects_class_id_fkey FOREIGN KEY (class_id) REFERENCES classes(id) ON DELETE CASCADE,
  constraint class_subjects_school_id_fkey FOREIGN KEY (school_id) REFERENCES schools(id)
);

create table if not exists public.classes (
  id uuid default gen_random_uuid() not null,
  school_id uuid not null,
  name text not null,
  created_at timestamp with time zone default timezone('utc'::text, now()) not null,
  list_order integer default 0,
  current_session text,
  current_term text,
  promotion_criteria jsonb default '{"pass_mark": 40, "core_subjects": []}'::jsonb,
  constraint unique_school_class UNIQUE (school_id, name),
  constraint classes_pkey PRIMARY KEY (id),
  constraint classes_school_id_fkey FOREIGN KEY (school_id) REFERENCES schools(id)
);

create table if not exists public.curriculum_docs (
  id uuid default gen_random_uuid() not null,
  school_id uuid not null,
  class_name text not null,
  subject_name text not null,
  kind text not null,
  session text not null,
  term text,
  title text not null,
  file_key text not null,
  file_size integer not null,
  uploaded_by uuid default auth.uid() not null,
  created_at timestamp with time zone default now() not null,
  deleted_at timestamp with time zone,
  constraint curriculum_docs_pkey PRIMARY KEY (id),
  constraint curriculum_docs_school_id_fkey FOREIGN KEY (school_id) REFERENCES schools(id) ON DELETE CASCADE,
  constraint curriculum_docs_file_size_check CHECK (((file_size > 0) AND (file_size <= 5242880))),
  constraint curriculum_docs_kind_check CHECK ((kind = ANY (ARRAY['syllabus'::text, 'scheme'::text]))),
  constraint curriculum_docs_title_check CHECK (((char_length(title) >= 1) AND (char_length(title) <= 200)))
);

create table if not exists public.exam_scores (
  id uuid default gen_random_uuid() not null,
  school_id uuid,
  student_id uuid,
  academic_session text not null,
  term text not null,
  class_level text not null,
  subject_name text not null,
  ca_attendance numeric default 0,
  ca_assignment numeric default 0,
  ca_midterm numeric default 0,
  exam_score numeric default 0,
  total_score numeric default 0,
  grade text,
  remark text,
  last_edited_by uuid,
  created_at timestamp with time zone default now(),
  updated_at timestamp with time zone default now(),
  class_id uuid,
  subject_id uuid,
  recorded_by text,
  constraint exam_scores_student_id_subject_name_academic_session_term_key UNIQUE (student_id, subject_name, academic_session, term),
  constraint exam_scores_pkey PRIMARY KEY (id),
  constraint exam_scores_class_id_fkey FOREIGN KEY (class_id) REFERENCES classes(id) ON DELETE CASCADE,
  constraint exam_scores_last_edited_by_fkey FOREIGN KEY (last_edited_by) REFERENCES profiles(id) ON DELETE SET NULL,
  constraint exam_scores_school_id_fkey FOREIGN KEY (school_id) REFERENCES schools(id) ON DELETE CASCADE,
  constraint exam_scores_student_id_fkey FOREIGN KEY (student_id) REFERENCES students(id) ON DELETE CASCADE,
  constraint exam_scores_subject_id_fkey FOREIGN KEY (subject_id) REFERENCES class_subjects(id)
);

create table if not exists public.fee_deletion_log (
  id uuid default gen_random_uuid() not null,
  school_id uuid not null,
  fee_id uuid not null,
  fee_name text,
  fee_amount numeric,
  academic_session text,
  academic_term text,
  refunded boolean not null,
  payments_count integer default 0 not null,
  total_amount numeric default 0 not null,
  students_affected integer default 0 not null,
  deleted_by uuid default auth.uid(),
  deleted_at timestamp with time zone default now() not null,
  constraint fee_deletion_log_pkey PRIMARY KEY (id),
  constraint fee_deletion_log_school_id_fkey FOREIGN KEY (school_id) REFERENCES schools(id) ON DELETE CASCADE
);

create table if not exists public.fee_structures (
  id uuid default gen_random_uuid() not null,
  school_id uuid not null,
  fee_name text not null,
  amount numeric not null,
  academic_session text not null,
  class_level text not null,
  created_at timestamp with time zone default now(),
  applicable_classes text[] default '{}'::text[],
  applicable_categories text[] default '{}'::text[],
  applicable_class_ids jsonb default '[]'::jsonb,
  academic_term text default 'All Terms'::text,
  constraint fee_structures_pkey PRIMARY KEY (id),
  constraint fee_structures_school_id_fkey FOREIGN KEY (school_id) REFERENCES schools(id) ON DELETE CASCADE
);

create table if not exists public.finance_adjustment_log (
  id uuid default gen_random_uuid() not null,
  batch text not null,
  school_id uuid not null,
  student_id uuid,
  student_name text,
  kind text not null,
  wallet_change numeric default 0 not null,
  wallet_before numeric,
  wallet_after numeric,
  reason text,
  details jsonb,
  created_at timestamp with time zone default now() not null,
  constraint finance_adjustment_log_pkey PRIMARY KEY (id),
  constraint finance_adjustment_log_school_id_fkey FOREIGN KEY (school_id) REFERENCES schools(id) ON DELETE CASCADE,
  constraint finance_adjustment_log_student_id_fkey FOREIGN KEY (student_id) REFERENCES students(id) ON DELETE SET NULL
);

create table if not exists public.lesson_notes (
  id uuid default gen_random_uuid() not null,
  school_id uuid not null,
  class_name text not null,
  subject_name text not null,
  session text not null,
  term text not null,
  week_no integer not null,
  topic text not null,
  teacher_id uuid default auth.uid() not null,
  file_key text not null,
  file_size integer not null,
  status text default 'draft'::text not null,
  review_comment text,
  reviewer_id uuid,
  submitted_at timestamp with time zone,
  reviewed_at timestamp with time zone,
  created_at timestamp with time zone default now() not null,
  updated_at timestamp with time zone default now() not null,
  deleted_at timestamp with time zone,
  constraint lesson_notes_pkey PRIMARY KEY (id),
  constraint lesson_notes_school_id_fkey FOREIGN KEY (school_id) REFERENCES schools(id) ON DELETE CASCADE,
  constraint lesson_notes_file_size_check CHECK (((file_size > 0) AND (file_size <= 2097152))),
  constraint lesson_notes_review_comment_check CHECK (((review_comment IS NULL) OR (char_length(review_comment) <= 1000))),
  constraint lesson_notes_status_check CHECK ((status = ANY (ARRAY['draft'::text, 'submitted'::text, 'approved'::text, 'returned'::text]))),
  constraint lesson_notes_topic_check CHECK (((char_length(topic) >= 1) AND (char_length(topic) <= 200))),
  constraint lesson_notes_week_no_check CHECK (((week_no >= 1) AND (week_no <= 20)))
);

create table if not exists public.notification_outbox (
  id uuid default gen_random_uuid() not null,
  user_id uuid not null,
  school_id uuid,
  title text not null,
  body text not null,
  data jsonb default '{}'::jsonb not null,
  status text default 'pending'::text not null,
  attempts integer default 0 not null,
  last_error text,
  dedupe_key text,
  claimed_at timestamp with time zone,
  created_at timestamp with time zone default now() not null,
  sent_at timestamp with time zone,
  constraint notification_outbox_pkey PRIMARY KEY (id),
  constraint notification_outbox_body_check CHECK ((char_length(body) <= 300)),
  constraint notification_outbox_status_check CHECK ((status = ANY (ARRAY['pending'::text, 'sending'::text, 'sent'::text, 'no_device'::text, 'failed'::text]))),
  constraint notification_outbox_title_check CHECK ((char_length(title) <= 100))
);

create table if not exists public.profiles (
  id uuid not null,
  school_id uuid,
  full_name text,
  role text,
  email text,
  phone text,
  created_at timestamp with time zone default timezone('utc'::text, now()) not null,
  designation text default 'Educator'::text,
  passport_url text,
  phone_number text,
  fcm_tokens text[] default '{}'::text[],
  is_suspended boolean default false,
  constraint profiles_pkey PRIMARY KEY (id),
  constraint profiles_id_fkey FOREIGN KEY (id) REFERENCES auth.users(id) ON DELETE CASCADE,
  constraint profiles_school_id_fkey FOREIGN KEY (school_id) REFERENCES schools(id),
  constraint profiles_role_check CHECK ((role = ANY (ARRAY['Admin'::text, 'teacher'::text, 'student'::text, 'parent'::text, 'bursar'::text, 'staff'::text, 'principal'::text])))
);

create table if not exists public.quiz_jobs (
  lesson_note_id uuid not null,
  school_id uuid not null,
  status text default 'pending'::text not null,
  attempts integer default 0 not null,
  regenerations integer default 0 not null,
  last_error text,
  model text,
  question_count integer,
  run_after timestamp with time zone default now() not null,
  claimed_at timestamp with time zone,
  created_at timestamp with time zone default now() not null,
  finished_at timestamp with time zone,
  constraint quiz_jobs_pkey PRIMARY KEY (lesson_note_id),
  constraint quiz_jobs_lesson_note_id_fkey FOREIGN KEY (lesson_note_id) REFERENCES lesson_notes(id) ON DELETE CASCADE,
  constraint quiz_jobs_status_check CHECK ((status = ANY (ARRAY['pending'::text, 'processing'::text, 'done'::text, 'failed'::text])))
);

create table if not exists public.quiz_questions (
  id uuid default gen_random_uuid() not null,
  lesson_note_id uuid not null,
  school_id uuid not null,
  class_name text not null,
  subject_name text not null,
  session text not null,
  term text not null,
  week_no integer not null,
  question text not null,
  options jsonb not null,
  correct_index integer not null,
  explanation text not null,
  status text default 'pending'::text not null,
  created_at timestamp with time zone default clock_timestamp() not null,
  constraint quiz_questions_pkey PRIMARY KEY (id),
  constraint quiz_questions_lesson_note_id_fkey FOREIGN KEY (lesson_note_id) REFERENCES lesson_notes(id) ON DELETE CASCADE,
  constraint quiz_questions_correct_index_check CHECK (((correct_index >= 0) AND (correct_index <= 3))),
  constraint quiz_questions_explanation_check CHECK ((char_length(explanation) <= 600)),
  constraint quiz_questions_options_check CHECK (((jsonb_typeof(options) = 'array'::text) AND (jsonb_array_length(options) = 4))),
  constraint quiz_questions_question_check CHECK (((char_length(question) >= 5) AND (char_length(question) <= 500))),
  constraint quiz_questions_status_check CHECK ((status = ANY (ARRAY['pending'::text, 'active'::text, 'removed'::text])))
);

create table if not exists public.school_feedbacks (
  id uuid default uuid_generate_v4() not null,
  school_id uuid,
  sender_name text,
  sender_role text,
  subject text,
  message text,
  status text default 'pending'::text,
  created_at timestamp with time zone default now(),
  constraint school_feedbacks_pkey PRIMARY KEY (id),
  constraint school_feedbacks_school_id_fkey FOREIGN KEY (school_id) REFERENCES schools(id) ON DELETE CASCADE
);

create table if not exists public.school_subscription_payments (
  id uuid default gen_random_uuid() not null,
  school_id uuid not null,
  amount_paid numeric(10,2) not null,
  payment_cycle text not null,
  tier_paid_for text not null,
  created_at timestamp with time zone default now() not null,
  reference text,
  provider text default 'manual'::text not null,
  status text default 'success'::text not null,
  subscription_period_start date,
  subscription_period_end date,
  payment_method text,
  recorded_by uuid,
  notes text,
  updated_at timestamp with time zone default now() not null,
  constraint school_subscription_payments_reference_key UNIQUE (reference),
  constraint school_subscription_payments_pkey PRIMARY KEY (id),
  constraint school_subscription_payments_recorded_by_fkey FOREIGN KEY (recorded_by) REFERENCES auth.users(id),
  constraint school_subscription_payments_school_id_fkey FOREIGN KEY (school_id) REFERENCES schools(id) ON DELETE CASCADE,
  constraint school_subscription_payments_provider_check CHECK ((provider = ANY (ARRAY['paystack'::text, 'manual'::text]))),
  constraint school_subscription_payments_status_check CHECK ((status = ANY (ARRAY['pending'::text, 'success'::text, 'failed'::text])))
);

create table if not exists public.schools (
  id uuid default gen_random_uuid() not null,
  name text not null,
  acronym text not null,
  address text,
  logo_url text,
  created_at timestamp with time zone default timezone('utc'::text, now()) not null,
  current_session text,
  current_term text,
  is_configured boolean default false,
  contact_phone text,
  contact_email text,
  active_classes text[] default '{}'::text[],
  compulsory_subjects text[] default '{}'::text[],
  optional_subjects text[] default '{}'::text[],
  class_subjects jsonb default '{}'::jsonb,
  setup_completed boolean default false,
  brand_color character varying(7) default '#1E3A8A'::character varying,
  subscription_status text default 'active'::text,
  admin_notes text default ''::text,
  off_days jsonb default '["Saturday", "Sunday"]'::jsonb,
  subscription_tier text default 'tier_1'::text,
  is_free_granted boolean default false not null,
  subscription_expiry_date date,
  status_changed_by uuid,
  status_changed_at timestamp with time zone,
  status_change_reason text,
  is_on_holiday boolean default false not null,
  holiday_started_at timestamp with time zone,
  holiday_resumes_on date,
  holiday_gate_enabled boolean default false not null,
  holiday_last_reminder_on date,
  ai_quiz_enabled boolean default false not null,
  constraint schools_pkey PRIMARY KEY (id),
  constraint schools_status_changed_by_fkey FOREIGN KEY (status_changed_by) REFERENCES auth.users(id)
);

create table if not exists public.staff_assignments (
  id uuid default gen_random_uuid() not null,
  school_id uuid not null,
  staff_id uuid not null,
  class_assigned text,
  subject_assigned text,
  created_at timestamp with time zone default now(),
  class_id uuid,
  subject_id uuid,
  constraint staff_assignments_pkey PRIMARY KEY (id),
  constraint staff_assignments_class_id_fkey FOREIGN KEY (class_id) REFERENCES classes(id) ON DELETE CASCADE,
  constraint staff_assignments_school_id_fkey FOREIGN KEY (school_id) REFERENCES schools(id),
  constraint staff_assignments_staff_id_fkey FOREIGN KEY (staff_id) REFERENCES profiles(id) ON DELETE CASCADE,
  constraint staff_assignments_subject_id_fkey FOREIGN KEY (subject_id) REFERENCES class_subjects(id)
);

create table if not exists public.students (
  id uuid default gen_random_uuid() not null,
  school_id uuid not null,
  admission_no text not null,
  first_name text not null,
  last_name text not null,
  middle_name text,
  gender text,
  dob text,
  class_level text,
  department text,
  category text default 'Regular'::text,
  parent_name text,
  parent_phone text,
  parent_email text,
  passport_url text,
  is_active boolean default true,
  created_at timestamp with time zone default timezone('utc'::text, now()) not null,
  address text,
  session_admitted text,
  parent_account_created boolean default false,
  class_id uuid,
  wallet_balance numeric default 0,
  constraint students_pkey PRIMARY KEY (id),
  constraint students_class_id_fkey FOREIGN KEY (class_id) REFERENCES classes(id) ON DELETE CASCADE,
  constraint students_school_id_fkey FOREIGN KEY (school_id) REFERENCES schools(id)
);

create table if not exists public.subscription_audit_log (
  id uuid default gen_random_uuid() not null,
  school_id uuid not null,
  admin_id uuid,
  action text not null,
  previous_value text,
  new_value text,
  reason text,
  created_at timestamp with time zone default now() not null,
  constraint subscription_audit_log_pkey PRIMARY KEY (id),
  constraint subscription_audit_log_admin_id_fkey FOREIGN KEY (admin_id) REFERENCES auth.users(id),
  constraint subscription_audit_log_school_id_fkey FOREIGN KEY (school_id) REFERENCES schools(id)
);

create table if not exists public.subscription_tiers (
  tier text not null,
  label text not null,
  price_per_term numeric default 0 not null,
  student_cap integer,
  has_website boolean default false not null,
  sort_order integer not null,
  constraint subscription_tiers_pkey PRIMARY KEY (tier)
);

create table if not exists public.super_admins (
  id uuid not null,
  email text,
  constraint super_admins_pkey PRIMARY KEY (id),
  constraint super_admins_id_fkey FOREIGN KEY (id) REFERENCES auth.users(id) ON DELETE CASCADE
);

create table if not exists public.term_results (
  id uuid default gen_random_uuid() not null,
  school_id uuid,
  student_id uuid,
  academic_session text not null,
  term text not null,
  class_level text not null,
  total_score numeric default 0,
  average_score numeric default 0,
  "position" integer,
  position_suffix text,
  principal_remark text,
  updated_at timestamp with time zone default now(),
  class_id uuid,
  constraint term_results_student_id_academic_session_term_key UNIQUE (student_id, academic_session, term),
  constraint term_results_pkey PRIMARY KEY (id),
  constraint term_results_class_id_fkey FOREIGN KEY (class_id) REFERENCES classes(id) ON DELETE CASCADE,
  constraint term_results_school_id_fkey FOREIGN KEY (school_id) REFERENCES schools(id) ON DELETE CASCADE,
  constraint term_results_student_id_fkey FOREIGN KEY (student_id) REFERENCES students(id) ON DELETE CASCADE
);

create table if not exists public.transactions (
  id uuid default gen_random_uuid() not null,
  school_id uuid not null,
  student_id uuid not null,
  receipt_no text not null,
  title text not null,
  amount numeric not null,
  balance_owed numeric default 0,
  payment_method text,
  recorded_by uuid default auth.uid(),
  created_at timestamp with time zone default timezone('utc'::text, now()) not null,
  student_name text,
  category text,
  reference_id text,
  academic_session text,
  fee_id uuid,
  academic_term text,
  request_id uuid,
  wallet_credit numeric default 0 not null,
  constraint transactions_pkey PRIMARY KEY (id),
  constraint transactions_fee_id_fkey FOREIGN KEY (fee_id) REFERENCES fee_structures(id),
  constraint transactions_recorded_by_fkey FOREIGN KEY (recorded_by) REFERENCES profiles(id),
  constraint transactions_school_id_fkey FOREIGN KEY (school_id) REFERENCES schools(id),
  constraint transactions_student_id_fkey FOREIGN KEY (student_id) REFERENCES students(id) ON DELETE CASCADE,
  constraint transactions_amount_positive CHECK ((amount > (0)::numeric))
);

-- ============================================================================
-- 2. Functions
-- ============================================================================
CREATE OR REPLACE FUNCTION public.alert_parents_on_holiday_change()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_name text;
  v_title text;
  v_msg text;
begin
  select name into v_name from public.schools where id = new.id;
  v_name := coalesce(v_name, 'Your school');

  if new.is_on_holiday and not coalesce(old.is_on_holiday, false) then
    v_title := 'School on holiday';
    v_msg := v_name || ' is now on holiday.'
      || case when new.holiday_resumes_on is not null
              then ' School resumes on ' || to_char(new.holiday_resumes_on, 'FMDay, DD Mon YYYY') || '.'
              else '' end;
  elsif new.is_on_holiday and coalesce(old.is_on_holiday, false)
        and new.holiday_resumes_on is not null
        and new.holiday_resumes_on is distinct from old.holiday_resumes_on then
    v_title := 'Resumption date updated';
    v_msg := v_name || ' will now resume on ' || to_char(new.holiday_resumes_on, 'FMDay, DD Mon YYYY') || '.';
  elsif not new.is_on_holiday and coalesce(old.is_on_holiday, false)
        and new.current_term is not distinct from old.current_term
        and new.current_session is not distinct from old.current_session then
    v_title := 'Holiday cancelled';
    v_msg := 'The holiday at ' || v_name || ' has been cancelled. School is open as usual.';
  else
    return null;
  end if;

  insert into public.alerts (school_id, title, message, type)
  values (new.id, v_title, v_msg, 'general');
  return null;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.apply_term_rollover(p_school_id uuid, p_session text, p_from_term text, p_next_term text, p_debits jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
declare
  v_term text;
  v_session text;
  v_expected int;
  v_updated int := 0;
  v_rows int;
begin
  -- Lock the school row so two runs cannot overlap. Access rules (RLS) still
  -- apply: someone who may not change this school gets nothing back.
  select current_term, current_session into v_term, v_session
    from public.schools where id = p_school_id for update;
  if not found then
    raise exception 'School not found or access denied';
  end if;

  -- Already advanced (for example a retry after a dropped connection): do
  -- nothing, so nobody is charged twice.
  if v_term is distinct from p_from_term or v_session is distinct from p_session then
    return jsonb_build_object('status', 'already_advanced', 'current_term', v_term);
  end if;

  select count(*) into v_expected
    from jsonb_to_recordset(coalesce(p_debits, '[]'::jsonb)) as d(student_id uuid, amount numeric)
    where d.amount > 0;

  -- Take each unpaid amount off the wallet (a subtraction, not an overwrite).
  update public.students s
     set wallet_balance = coalesce(s.wallet_balance, 0) - d.amount
    from jsonb_to_recordset(coalesce(p_debits, '[]'::jsonb)) as d(student_id uuid, amount numeric)
   where s.id = d.student_id and s.school_id = p_school_id and d.amount > 0;
  get diagnostics v_updated = row_count;
  if v_updated <> v_expected then
    raise exception 'Wallet update mismatch (% of %)', v_updated, v_expected;
  end if;

  update public.schools set current_term = p_next_term where id = p_school_id;
  get diagnostics v_rows = row_count;
  if v_rows <> 1 then
    raise exception 'Could not advance the term';
  end if;

  return jsonb_build_object('status', 'advanced', 'students_updated', v_updated);
end;
$function$
;

CREATE OR REPLACE FUNCTION public.apply_verified_payment(p_reference text, p_school_id uuid, p_amount numeric, p_tier text, p_period_start date, p_period_end date)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  perform set_config('app.bypass_subscription_protection', 'true', true);

  update public.school_subscription_payments
  set status = 'success', updated_at = now()
  where reference = p_reference;

  update public.schools
  set subscription_status = 'active',
      subscription_tier = p_tier,
      subscription_expiry_date = p_period_end,
      status_changed_at = now(),
      status_change_reason = 'Paystack payment verified'
  where id = p_school_id;

  insert into public.subscription_audit_log (school_id, action, new_value, reason)
  values (p_school_id, 'paystack_payment_verified', p_tier || ' / ' || p_amount::text, 'reference: ' || p_reference);
end;
$function$
;

CREATE OR REPLACE FUNCTION public.auth_is_admin()
 RETURNS boolean
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  SELECT EXISTS (SELECT 1 FROM profiles WHERE id = auth.uid() AND LOWER(role) = 'admin');
$function$
;

CREATE OR REPLACE FUNCTION public.auth_user_school_id()
 RETURNS uuid
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  SELECT school_id FROM profiles WHERE id = auth.uid();
$function$
;

CREATE OR REPLACE FUNCTION public.broadcast_alert_to_all_schools(p_title text, p_message text, p_confirm boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_schools int;
  v_would   int;
  v_created int := 0;
begin
  if coalesce(trim(p_title), '') = '' or coalesce(trim(p_message), '') = '' then
    raise exception 'Title and message are required';
  end if;

  select count(*) into v_schools
  from public.schools
  where coalesce(subscription_status, 'active') <> 'terminated';

  -- how many alert rows would really be added (skips exact duplicates)
  select count(*) into v_would
  from public.schools s
  cross join (values ('parent_alert'), ('teacher_alert')) as t(type)
  where coalesce(s.subscription_status, 'active') <> 'terminated'
    and not exists (
      select 1 from public.alerts a
      where a.school_id = s.id and a.type = t.type
        and a.title = p_title and a.message = p_message
    );

  if not p_confirm then
    return jsonb_build_object(
      'mode', 'PREVIEW ONLY - nothing was added',
      'active_schools', v_schools,
      'alert_rows_that_would_be_added', v_would
    );
  end if;

  insert into public.alerts (school_id, title, message, type)
  select s.id, p_title, p_message, t.type
  from public.schools s
  cross join (values ('parent_alert'), ('teacher_alert')) as t(type)
  where coalesce(s.subscription_status, 'active') <> 'terminated'
    and not exists (
      select 1 from public.alerts a
      where a.school_id = s.id and a.type = t.type
        and a.title = p_title and a.message = p_message
    );
  get diagnostics v_created = row_count;

  return jsonb_build_object('mode', 'SENT', 'alert_rows_added', v_created);
end;
$function$
;

CREATE OR REPLACE FUNCTION public.bulk_advance_financials(p_school_id uuid, p_wallet_payload jsonb, p_class_ids uuid[], p_new_session text, p_new_term text)
 RETURNS void
 LANGUAGE plpgsql
AS $function$
DECLARE
  v_record jsonb;
BEGIN
  -- 1. Loop through the exact debt calculations passed from the app
  --    This safely subtracts the unpaid amount, pushing the wallet into debt.
  FOR v_record IN SELECT * FROM jsonb_array_elements(p_wallet_payload)
  LOOP
    UPDATE students
    SET wallet_balance = wallet_balance - (v_record->>'unpaid_amount')::numeric
    WHERE id = (v_record->>'student_id')::uuid
      AND school_id = p_school_id;
  END LOOP;

  -- 2. Bulk advance all selected classes asynchronously in one instant sweep
  UPDATE classes
  SET override_session = p_new_session,
      override_term = p_new_term
  WHERE id = ANY(p_class_ids)
    AND school_id = p_school_id;
END;
$function$
;

CREATE OR REPLACE FUNCTION public.can_self_register_profile(p_role text, p_school_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  -- A person may create their own profile only as a parent, and only for a
  -- school where a student record carries their email address.
  select lower(coalesce(p_role, '')) = 'parent'
    and exists (
      select 1 from public.students s
      where lower(s.parent_email) = lower(auth.jwt() ->> 'email')
        and s.school_id = p_school_id
    );
$function$
;

CREATE OR REPLACE FUNCTION public.check_is_tenant_admin(target_school_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
  RETURN EXISTS (
    SELECT 1 FROM profiles
    WHERE id = auth.uid()
    AND TRIM(LOWER(role)) = 'admin'
    AND school_id = target_school_id
  );
END;
$function$
;

CREATE OR REPLACE FUNCTION public.check_staff_email(p_email text)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'auth'
AS $function$
declare
  v_email text := lower(btrim(coalesce(p_email, '')));
begin
  if auth.uid() is null then
    raise exception 'not allowed' using errcode = '42501';
  end if;

  if not (
    public.is_super_admin()
    or exists (
      select 1 from public.profiles pr
      where pr.id = auth.uid() and lower(pr.role) = 'admin' and pr.school_id is not null
    )
  ) then
    raise exception 'not allowed' using errcode = '42501';
  end if;

  if v_email = '' or position('@' in v_email) = 0 then
    return false;
  end if;

  return exists (
           select 1
           from auth.users u
           join public.profiles p on p.id = u.id
           where lower(u.email) = v_email
             and lower(p.role) in ('admin', 'principal', 'teacher', 'bursar')
         )
      or exists (
           select 1
           from auth.users u
           join public.super_admins s on s.id = u.id
           where lower(u.email) = v_email
         );
end;
$function$
;

CREATE OR REPLACE FUNCTION public.claim_notifications(p_limit integer DEFAULT 50)
 RETURNS SETOF notification_outbox
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  update public.notification_outbox o
     set status = 'sending', attempts = o.attempts + 1, claimed_at = now()
   where o.id in (
     select id from public.notification_outbox
      where status = 'pending' or (status = 'sending' and claimed_at < now() - interval '5 minutes')
      order by created_at
      limit p_limit
      for update skip locked)
  returning o.*;
$function$
;

CREATE OR REPLACE FUNCTION public.claim_quiz_jobs(p_limit integer DEFAULT 2)
 RETURNS SETOF quiz_jobs
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  update public.quiz_jobs j
     set status = 'processing', attempts = j.attempts + 1, claimed_at = now()
   where j.lesson_note_id in (
     select lesson_note_id from public.quiz_jobs
      where (status = 'pending' and run_after <= now())
         or (status = 'processing' and claimed_at < now() - interval '10 minutes')
      order by created_at
      limit p_limit
      for update skip locked)
  returning j.*;
$function$
;

CREATE OR REPLACE FUNCTION public.create_admin_profile(new_id uuid, new_school_id uuid, new_full_name text, new_email text, new_phone text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
AS $function$
BEGIN
  -- 🚨 THE SECURITY LOCK: Ensure the user can only create a profile for their own authenticated account!
  IF auth.uid() != new_id THEN
    RAISE EXCEPTION 'Security Alert: Unauthorized profile creation attempt detected.';
  END IF;

  -- If the ID matches the secure token, proceed with profile creation
  INSERT INTO public.profiles (id, school_id, full_name, role, email, phone, is_suspended)
  VALUES (new_id, new_school_id, new_full_name, 'Admin', new_email, new_phone, false)
  ON CONFLICT (id) DO UPDATE
  SET school_id = EXCLUDED.school_id,
      role = 'Admin',
      phone = EXCLUDED.phone;
END;
$function$
;

CREATE OR REPLACE FUNCTION public.credit_wallet_on_fee_overpayment()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_fee_amount numeric;
  v_prior      numeric;
  v_room       numeric;
  v_excess     numeric;
  v_rows       int;
begin
  new.wallet_credit := 0;

  if new.fee_id is null or new.amount is null or new.amount <= 0 then
    return new;
  end if;

  select amount into v_fee_amount from public.fee_structures where id = new.fee_id;
  if not found or v_fee_amount is null then
    return new;
  end if;

  -- One payment at a time per student, so two cannot count the same room.
  perform 1 from public.students where id = new.student_id for update;

  select coalesce(sum(amount), 0) into v_prior
    from public.transactions
   where student_id = new.student_id and fee_id = new.fee_id;

  v_room   := greatest(v_fee_amount - v_prior, 0);
  v_excess := greatest(new.amount - v_room, 0);

  if v_excess > 0 then
    update public.students
       set wallet_balance = coalesce(wallet_balance, 0) + v_excess
     where id = new.student_id and school_id = new.school_id;
    get diagnostics v_rows = row_count;
    if v_rows <> 1 then
      raise exception 'Could not credit the extra amount to the student wallet';
    end if;
    new.wallet_credit := v_excess;
  end if;

  return new;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.delete_fee(p_fee_id uuid, p_refund boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
declare
  f          public.fee_structures;
  v_payments int     := 0;
  v_students int     := 0;
  v_total    numeric := 0;
  v_updated  int     := 0;
begin
  select * into f from public.fee_structures where id = p_fee_id;
  if not found then
    return jsonb_build_object('status', 'not_found');
  end if;

  if not exists (
    select 1 from public.profiles p
    where p.id = auth.uid()
      and p.school_id = f.school_id
      and lower(p.role) = 'admin'
  ) then
    raise exception 'Only the school admin can delete a fee';
  end if;

  perform 1 from public.fee_structures where id = p_fee_id for update;
  if not found then
    return jsonb_build_object('status', 'not_found');
  end if;

  select count(*), coalesce(sum(amount), 0), count(distinct student_id)
    into v_payments, v_total, v_students
    from public.transactions
   where fee_id = p_fee_id and school_id = f.school_id;

  -- Refund only what has not already been credited to the wallet as an
  -- overpayment, so nobody is credited twice.
  if p_refund and v_payments > 0 then
    update public.students s
       set wallet_balance = coalesce(s.wallet_balance, 0) + x.total
      from (select student_id, sum(amount - wallet_credit) as total
              from public.transactions
             where fee_id = p_fee_id and school_id = f.school_id
             group by student_id) x
     where s.id = x.student_id and s.school_id = f.school_id;
    get diagnostics v_updated = row_count;
    if v_updated <> v_students then
      raise exception 'Wallet update mismatch (% of %)', v_updated, v_students;
    end if;
  end if;

  insert into public.fee_deletion_log (
    school_id, fee_id, fee_name, fee_amount, academic_session, academic_term,
    refunded, payments_count, total_amount, students_affected
  ) values (
    f.school_id, f.id, f.fee_name, f.amount, f.academic_session, f.academic_term,
    p_refund, v_payments, v_total, v_students
  );

  delete from public.transactions where fee_id = p_fee_id;
  delete from public.fee_structures where id = p_fee_id;

  return jsonb_build_object(
    'status',   'deleted',
    'refunded', p_refund,
    'payments', v_payments,
    'students', v_students,
    'total',    v_total
  );
end;
$function$
;

CREATE OR REPLACE FUNCTION public.enforce_holiday_before_calendar_change()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
begin
  -- Server-side work (service role or the SQL console) is not restricted.
  if auth.uid() is null then
    return new;
  end if;

  -- For schools with the holiday rule switched on: the term or session can
  -- change only while the school is on holiday AND on or after the
  -- resumption date. This covers End of Term and End of Year.
  if (new.current_term is distinct from old.current_term
      or new.current_session is distinct from old.current_session)
     and coalesce(old.holiday_gate_enabled, false)
     and coalesce(old.setup_completed, false) then
    if not coalesce(old.is_on_holiday, false) then
      raise exception 'HOLIDAY_REQUIRED: Declare the school holiday in the Master Broadsheet before running End of Term or End of Year.';
    end if;
    if old.holiday_resumes_on is null
       or (now() at time zone 'Africa/Lagos')::date < old.holiday_resumes_on then
      raise exception 'HOLIDAY_NOT_OVER: End of Term or End of Year can only be run from the resumption date (%).', coalesce(old.holiday_resumes_on::text, 'not set');
    end if;
  end if;
  return new;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.enforce_student_cap()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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

  select count(*) into v_count from public.students where school_id = new.school_id;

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
$function$
;

CREATE OR REPLACE FUNCTION public.execute_end_of_year_proceedings(p_school_id uuid, p_new_session text, p_new_term text, p_new_classes jsonb, p_promotions jsonb, p_graduations jsonb, p_debts jsonb)
 RETURNS void
 LANGUAGE plpgsql
AS $function$
declare
  v_class jsonb;
  v_promo jsonb;
  v_grad text;
  v_debt jsonb;
  v_current_session text;
begin
  select current_session into v_current_session
    from public.schools where id = p_school_id for update;
  if not found then
    raise exception 'School not found or access denied';
  end if;

  if v_current_session is not distinct from p_new_session then
    return;
  end if;

  if jsonb_typeof(p_new_classes) = 'array' then
    for v_class in select * from jsonb_array_elements(p_new_classes)
    loop
      insert into classes (school_id, name, list_order, promotion_criteria)
      values (p_school_id, v_class->>'name', (v_class->>'list_order')::int, v_class->'promotion_criteria');
    end loop;
  end if;

  if jsonb_typeof(p_debts) = 'array' then
    for v_debt in select * from jsonb_array_elements(p_debts)
    loop
      update students
         set wallet_balance = wallet_balance - (v_debt->>'unpaid_amount')::numeric
       where id = (v_debt->>'student_id')::uuid
         and school_id = p_school_id;
    end loop;
  end if;

  if jsonb_typeof(p_promotions) = 'array' then
    for v_promo in select * from jsonb_array_elements(p_promotions)
    loop
      update students
         set class_id = (select id from classes where school_id = p_school_id and name = v_promo->>'new_class_level' limit 1),
             class_level = v_promo->>'new_class_level'
       where id = (v_promo->>'student_id')::uuid
         and school_id = p_school_id;
    end loop;
  end if;

  if jsonb_typeof(p_graduations) = 'array' then
    for v_grad in select * from jsonb_array_elements_text(p_graduations)
    loop
      update students
         set class_level = 'Graduating',
             class_id = null
       where id = v_grad::uuid and school_id = p_school_id;

      insert into alumni (school_id, student_id, graduation_session, status)
      values (p_school_id, v_grad::uuid, p_new_session, 'Graduating soon');
    end loop;
  end if;

  update schools
     set current_session = p_new_session,
         current_term = p_new_term
   where id = p_school_id;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.execute_end_of_year_proceedings(p_school_id uuid, p_source_class_id uuid, p_new_session text, p_new_term text, p_promotions jsonb, p_debts jsonb)
 RETURNS void
 LANGUAGE plpgsql
AS $function$
DECLARE
  v_promo jsonb;
  v_debt jsonb;
BEGIN
  -- 1. THE DEBT COLLECTOR: Safely subtract unpaid 3rd term fees
  FOR v_debt IN SELECT * FROM jsonb_array_elements(p_debts)
  LOOP
    UPDATE students
    SET wallet_balance = wallet_balance - (v_debt->>'unpaid_amount')::numeric
    WHERE id = (v_debt->>'student_id')::uuid
      AND school_id = p_school_id;
  END LOOP;

  -- 2. THE GREAT MIGRATION: Promote passing students to the Destination Class
  FOR v_promo IN SELECT * FROM jsonb_array_elements(p_promotions)
  LOOP
    UPDATE students
    SET class_id = (v_promo->>'new_class_id')::uuid,
        class_level = v_promo->>'new_class_level'
    WHERE id = (v_promo->>'student_id')::uuid
      AND school_id = p_school_id;
  END LOOP;

  -- 3. THE CALENDAR RESET: Prepare the Source Class for the incoming batch
  UPDATE classes
  SET override_session = p_new_session,
      override_term = p_new_term
  WHERE id = p_source_class_id
    AND school_id = p_school_id;
END;
$function$
;

CREATE OR REPLACE FUNCTION public.expire_overdue_subscriptions()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  r record;
begin
  perform set_config('app.bypass_subscription_protection', 'true', true);

  for r in
    select id, name from public.schools
    where subscription_status = 'active'
      and is_free_granted = false
      and subscription_tier <> 'tier_1'
      and subscription_expiry_date is not null
      and subscription_expiry_date < current_date
  loop
    update public.schools
    set subscription_status = 'paused_payment',
        status_changed_at = now(),
        status_change_reason = 'Auto-paused: subscription expired on ' || subscription_expiry_date::text
    where id = r.id;

    insert into public.subscription_audit_log (school_id, action, previous_value, new_value, reason)
    values (r.id, 'auto_pause_expired', 'active', 'paused_payment', 'Subscription expiry date passed');

    insert into public.admin_notifications (type, school_id, title, body)
    values (
      'subscription_expired', r.id, 'Subscription Expired',
      coalesce(r.name, 'A school') || '''s subscription has expired and they have been paused.'
    );
  end loop;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.get_my_admin_school_id()
 RETURNS uuid
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select school_id from public.profiles
  where id = auth.uid() and lower(role) in ('admin', 'principal');
$function$
;

CREATE OR REPLACE FUNCTION public.get_my_school_id()
 RETURNS uuid
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  SELECT school_id FROM profiles WHERE id = auth.uid();
$function$
;

CREATE OR REPLACE FUNCTION public.get_user_id_by_email(user_email text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  found_id uuid;
BEGIN
  -- Searches the hidden auth table directly in 1 millisecond
  SELECT id INTO found_id FROM auth.users WHERE email = user_email LIMIT 1;
  RETURN found_id;
END;
$function$
;

CREATE OR REPLACE FUNCTION public.is_parent_of_student(p_student_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select exists (
    select 1 from public.students s
    where s.id = p_student_id and s.parent_email is not null
      and lower(s.parent_email) = lower(coalesce(auth.jwt() ->> 'email', ''))
  );
$function$
;

CREATE OR REPLACE FUNCTION public.is_super_admin()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select exists (select 1 from public.super_admins where id = auth.uid());
$function$
;

CREATE OR REPLACE FUNCTION public.lesson_note_guard()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
declare
  v_admin boolean;
begin
  if auth.uid() is null then
    return new; -- server-side work is not restricted
  end if;

  if tg_op = 'INSERT' then
    new.teacher_id := auth.uid();
    new.reviewer_id := null;
    new.review_comment := null;
    new.reviewed_at := null;
    new.updated_at := now();
    if new.status = 'submitted' then new.submitted_at := now(); end if;
    return new;
  end if;

  new.updated_at := now();

  if new.school_id <> old.school_id or new.teacher_id <> old.teacher_id
     or new.class_name <> old.class_name or new.subject_name <> old.subject_name
     or new.session <> old.session or new.term <> old.term or new.week_no <> old.week_no then
    raise exception 'NOTE_LOCKED: The class, subject, term and week of a lesson note cannot be changed.';
  end if;

  v_admin := public.check_is_tenant_admin(old.school_id);

  if v_admin and old.teacher_id <> auth.uid() then
    -- the admin reviews; the admin never edits the teacher's note
    if new.topic is distinct from old.topic or new.file_key is distinct from old.file_key
       or new.file_size is distinct from old.file_size or new.deleted_at is distinct from old.deleted_at then
      raise exception 'NOTE_LOCKED: Only the teacher can change the note itself.';
    end if;
    if new.status is distinct from old.status then
      if not ((old.status = 'submitted' and new.status in ('approved', 'returned'))
              or (old.status = 'approved' and new.status = 'returned')) then
        raise exception 'NOTE_STATE: A note can only be approved or returned after it has been submitted.';
      end if;
      if new.status = 'returned' and coalesce(trim(new.review_comment), '') = '' then
        raise exception 'NOTE_COMMENT: Please add a comment when returning a note.';
      end if;
      new.reviewer_id := auth.uid();
      new.reviewed_at := now();
    end if;
  else
    -- the teacher who owns the note (nobody approves their own note)
    if new.teacher_id <> auth.uid() then
      raise exception 'NOTE_LOCKED: Only the owner can change this note.';
    end if;
    if new.review_comment is distinct from old.review_comment
       or new.reviewer_id is distinct from old.reviewer_id
       or new.reviewed_at is distinct from old.reviewed_at then
      raise exception 'NOTE_LOCKED: Only the reviewer can write the review.';
    end if;
    if old.status in ('submitted', 'approved') then
      if not (old.status = 'submitted' and new.status = 'draft'
              and new.topic = old.topic and new.file_key = old.file_key
              and new.file_size = old.file_size and new.deleted_at is not distinct from old.deleted_at) then
        raise exception 'NOTE_STATE: A submitted or approved note cannot be changed. Withdraw it first if it is still waiting for review.';
      end if;
    else
      if new.status not in (old.status, 'draft', 'submitted') then
        raise exception 'NOTE_STATE: A note can only be saved as a draft or submitted.';
      end if;
      if new.status = 'submitted' then new.submitted_at := now(); end if;
    end if;
  end if;
  return new;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.notify_admins_of_bursar_payment()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_role text;
  v_name text;
  v_admins uuid[];
begin
  if new.recorded_by is null then
    return null;
  end if;
  select trim(lower(role)), full_name into v_role, v_name from public.profiles where id = new.recorded_by;
  if v_role is null or v_role not in ('bursar', 'finance') then
    return null; -- an admin (or anyone else) recorded it: nobody is notified
  end if;
  select array_agg(id) into v_admins from public.profiles
    where school_id = new.school_id and trim(lower(role)) = 'admin';
  perform public.queue_notification(
    v_admins,
    'Payment recorded',
    coalesce(v_name, 'The bursar') || ' recorded N' || to_char(new.amount, 'FM999,999,999,990.00')
      || ' from ' || coalesce(new.student_name, 'a student') || ' (' || coalesce(new.category, 'fees') || ').',
    jsonb_build_object('type', 'payment_recorded', 'id', new.id),
    'payment-' || new.id::text
  );
  return null;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.notify_dispatch()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  perform net.http_post(
    url := 'https://tkuupmyrodazfrrembsc.supabase.co/functions/v1/notify-users',
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'Authorization', 'Bearer eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6InRrdXVwbXlyb2RhemZycmVtYnNjIiwicm9sZSI6ImFub24iLCJpYXQiOjE3NzA2MzE2MTAsImV4cCI6MjA4NjIwNzYxMH0.D46NbF3tu7Eaq2HreH4auh0flNNggubZZdKs9xgZQ4k'),
    body := '{}'::jsonb);
end;
$function$
;

CREATE OR REPLACE FUNCTION public.notify_dispatch_if_pending()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if exists (select 1 from public.notification_outbox
              where status = 'pending' or (status = 'sending' and claimed_at < now() - interval '5 minutes')) then
    perform public.notify_dispatch();
  end if;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.notify_dispatch_trigger()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  perform public.notify_dispatch();
  return null;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.notify_expiring_soon()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  r record;
begin
  for r in
    select id, name from public.schools
    where subscription_status = 'active'
      and is_free_granted = false
      and subscription_tier <> 'tier_1'
      and subscription_expiry_date = current_date + 3
  loop
    insert into public.admin_notifications (type, school_id, title, body)
    values (
      'subscription_expiring_soon', r.id, 'Subscription Expiring Soon',
      coalesce(r.name, 'A school') || '''s subscription expires in 3 days.'
    );
  end loop;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.notify_new_parent()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if lower(new.role) = 'parent' then
    insert into public.admin_notifications (type, school_id, title, body)
    values ('new_parent', new.school_id, 'New Parent Account Created', coalesce(new.full_name, 'A parent') || ' just signed up.');
  end if;
  return new;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.notify_new_school()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  insert into public.admin_notifications (type, school_id, title, body)
  values ('new_school', new.id, 'New School Registered', coalesce(new.name, 'Unnamed School') || ' just signed up.');
  return new;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.notify_new_student()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_school_name text;
begin
  select name into v_school_name from public.schools where id = new.school_id;
  insert into public.admin_notifications (type, school_id, title, body)
  values (
    'new_student', new.school_id, 'New Student Registered',
    trim(coalesce(new.first_name, '') || ' ' || coalesce(new.last_name, '')) ||
    ' was admitted at ' || coalesce(v_school_name, 'a school') || '.'
  );
  return new;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.notify_on_curriculum_doc()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_teachers uuid[];
begin
  select array_agg(distinct sa.staff_id) into v_teachers
    from public.staff_assignments sa
   where sa.school_id = new.school_id
     and lower(trim(sa.class_assigned)) = lower(trim(new.class_name))
     and lower(trim(sa.subject_assigned)) = lower(trim(new.subject_name));
  perform public.queue_notification(v_teachers,
    case when new.kind = 'syllabus' then 'New syllabus' else 'New scheme of work' end,
    new.subject_name || ' (' || new.class_name || '): ' || new.title,
    jsonb_build_object('type', 'curriculum_doc', 'id', new.id));
  return null;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.notify_on_lesson_note()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_label text := new.class_name || ' ' || new.subject_name || ' Week ' || new.week_no;
  v_teacher text;
  v_admins uuid[];
begin
  if new.status = 'submitted' and (tg_op = 'INSERT' or old.status is distinct from 'submitted') then
    select full_name into v_teacher from public.profiles where id = new.teacher_id;
    select array_agg(id) into v_admins from public.profiles
      where school_id = new.school_id and trim(lower(role)) = 'admin';
    perform public.queue_notification(v_admins, 'New lesson note to review',
      coalesce(v_teacher, 'A teacher') || ' sent ' || v_label || ': ' || new.topic,
      jsonb_build_object('type', 'lesson_note_submitted', 'id', new.id));
  elsif tg_op = 'UPDATE' and new.status = 'approved' and old.status is distinct from 'approved' then
    perform public.queue_notification(array[new.teacher_id], 'Lesson note approved',
      v_label || ' was approved.',
      jsonb_build_object('type', 'lesson_note_approved', 'id', new.id));
  elsif tg_op = 'UPDATE' and new.status = 'returned' and old.status is distinct from 'returned' then
    perform public.queue_notification(array[new.teacher_id], 'Lesson note returned',
      v_label || ': ' || left(coalesce(new.review_comment, 'Please check and send it again.'), 150),
      jsonb_build_object('type', 'lesson_note_returned', 'id', new.id));
  end if;
  return null;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.parent_children_summary(p_email text, p_school uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select jsonb_build_object(
    'in_school', exists (select 1 from public.students s where lower(s.parent_email) = lower(p_email) and s.school_id = p_school),
    'elsewhere', exists (select 1 from public.students s where lower(s.parent_email) = lower(p_email) and s.school_id <> p_school)
  );
$function$
;

CREATE OR REPLACE FUNCTION public.protect_profile_privilege_columns()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if auth.uid() = old.id and not public.is_super_admin() then
    if new.role is distinct from old.role
       or new.school_id is distinct from old.school_id
       or new.is_suspended is distinct from old.is_suspended
    then
      raise exception 'You cannot change your own role, school, or suspension status.';
    end if;
  end if;
  return new;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.protect_school_subscription_columns()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not public.is_super_admin()
     and coalesce(current_setting('app.bypass_subscription_protection', true), 'false') <> 'true'
  then
    if new.subscription_status is distinct from old.subscription_status
       or new.subscription_tier is distinct from old.subscription_tier
       or new.admin_notes is distinct from old.admin_notes
    then
      raise exception 'Only a Trideta super admin can change subscription status, tier, or admin notes.';
    end if;
  end if;
  return new;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.purge_old_activity_logs()
 RETURNS void
 LANGUAGE plpgsql
AS $function$
BEGIN
    DELETE FROM activity_logs
    WHERE created_at < NOW() - INTERVAL '30 days';
END;
$function$
;

CREATE OR REPLACE FUNCTION public.queue_holiday_reminders()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  r record;
  n integer := 0;
  d integer;
  today date := (now() at time zone 'Africa/Lagos')::date;
  v_admins uuid[];
  v_msg text;
  v_parent_msg text;
begin
  for r in
    select id, name, holiday_resumes_on from public.schools
     where is_on_holiday and holiday_resumes_on is not null
       and holiday_last_reminder_on is distinct from today
       and (holiday_resumes_on - today) in (3, 1, 0)
  loop
    d := r.holiday_resumes_on - today;
    select array_agg(id) into v_admins from public.profiles
      where school_id = r.id and trim(lower(role)) = 'admin';
    v_msg := case d
      when 0 then 'The school resumes today. Run End of Term or End of Year now to start the new term and reopen attendance.'
      when 1 then 'The school resumes tomorrow. Get ready to run End of Term or End of Year.'
      else 'The school resumes in 3 days (' || to_char(r.holiday_resumes_on, 'DD Mon YYYY') || '). Plan to run End of Term or End of Year that day.'
    end;
    perform public.queue_notification(v_admins, 'School resumption reminder', v_msg,
      jsonb_build_object('type', 'holiday_reminder'), 'holiday-' || r.id::text || '-' || today::text);

    v_parent_msg := case d
      when 0 then coalesce(r.name, 'Your school') || ' resumes today.'
      when 1 then coalesce(r.name, 'Your school') || ' resumes tomorrow, ' || to_char(r.holiday_resumes_on, 'FMDay, DD Mon YYYY') || '.'
      else coalesce(r.name, 'Your school') || ' resumes in 3 days, on ' || to_char(r.holiday_resumes_on, 'FMDay, DD Mon YYYY') || '.'
    end;
    insert into public.alerts (school_id, title, message, type)
    values (r.id, 'School resumption reminder', v_parent_msg, 'general');

    update public.schools set holiday_last_reminder_on = today where id = r.id;
    n := n + 1;
  end loop;
  return n;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.queue_notification(p_user_ids uuid[], p_title text, p_body text, p_data jsonb DEFAULT '{}'::jsonb, p_dedupe_key text DEFAULT NULL::text)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare n integer;
begin
  if p_user_ids is null or coalesce(array_length(p_user_ids, 1), 0) = 0 then
    return 0;
  end if;
  insert into public.notification_outbox (user_id, school_id, title, body, data, dedupe_key)
  select u.id, pr.school_id, left(p_title, 100), left(p_body, 300), coalesce(p_data, '{}'::jsonb), p_dedupe_key
  from unnest(p_user_ids) as u(id)
  join public.profiles pr on pr.id = u.id
  on conflict do nothing;
  get diagnostics n = row_count;
  return n;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.quiz_dispatch()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  perform net.http_post(
    url := 'https://tkuupmyrodazfrrembsc.supabase.co/functions/v1/generate-quiz',
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'Authorization', 'Bearer eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6InRrdXVwbXlyb2RhemZycmVtYnNjIiwicm9sZSI6ImFub24iLCJpYXQiOjE3NzA2MzE2MTAsImV4cCI6MjA4NjIwNzYxMH0.D46NbF3tu7Eaq2HreH4auh0flNNggubZZdKs9xgZQ4k'),
    body := '{}'::jsonb,
    timeout_milliseconds := 120000);
end;
$function$
;

CREATE OR REPLACE FUNCTION public.quiz_dispatch_if_waiting()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if exists (select 1 from public.quiz_jobs
              where (status = 'pending' and run_after <= now())
                 or (status = 'processing' and claimed_at < now() - interval '10 minutes')) then
    perform public.quiz_dispatch();
  end if;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.quiz_dispatch_trigger()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  perform public.quiz_dispatch();
  return null;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.quiz_notify_teacher()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare n record;
begin
  if new.status = 'done' and old.status is distinct from 'done' then
    select teacher_id, class_name, subject_name, week_no into n from public.lesson_notes where id = new.lesson_note_id;
    if n.teacher_id is not null then
      perform public.queue_notification(array[n.teacher_id], 'Quiz questions ready',
        n.class_name || ' ' || n.subject_name || ' Week ' || n.week_no || ': ' || coalesce(new.question_count, 0) || ' questions are ready for your review.',
        jsonb_build_object('type', 'quiz_ready', 'id', new.lesson_note_id));
    end if;
  end if;
  return null;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.quiz_on_note_status()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_enabled boolean;
begin
  if new.status = 'approved' and (tg_op = 'INSERT' or old.status is distinct from 'approved') then
    select ai_quiz_enabled into v_enabled from public.schools where id = new.school_id;
    delete from public.quiz_questions where lesson_note_id = new.id;
    if coalesce(v_enabled, false) then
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
$function$
;

CREATE OR REPLACE FUNCTION public.quiz_on_school_toggle()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if new.ai_quiz_enabled and not coalesce(old.ai_quiz_enabled, false) then
    insert into public.quiz_jobs (lesson_note_id, school_id)
    select n.id, n.school_id from public.lesson_notes n
     where n.school_id = new.id and n.status = 'approved' and n.deleted_at is null
       and n.session = new.current_session and n.term = new.current_term
       and not exists (select 1 from public.quiz_questions q where q.lesson_note_id = n.id)
    on conflict (lesson_note_id) do nothing;
  end if;
  return null;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.quiz_question_guard()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
begin
  if auth.uid() is null then return new; end if;
  if new.lesson_note_id <> old.lesson_note_id or new.school_id <> old.school_id
     or new.class_name <> old.class_name or new.subject_name <> old.subject_name
     or new.session <> old.session or new.term <> old.term or new.week_no <> old.week_no then
    raise exception 'QUESTION_LOCKED: A question cannot be moved to another lesson note.';
  end if;
  return new;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.record_manual_payment(p_school_id uuid, p_amount numeric, p_tier text, p_payment_cycle text, p_period_start date, p_period_end date, p_payment_method text, p_reference text DEFAULT NULL::text, p_notes text DEFAULT NULL::text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_payment_id uuid;
begin
  if not public.is_super_admin() then
    raise exception 'Only a super admin can record manual payments.';
  end if;

  insert into public.school_subscription_payments
    (school_id, amount_paid, payment_cycle, tier_paid_for, provider, status,
     subscription_period_start, subscription_period_end, payment_method,
     recorded_by, notes, reference)
  values
    (p_school_id, p_amount, p_payment_cycle, p_tier, 'manual', 'success',
     p_period_start, p_period_end, p_payment_method,
     auth.uid(), p_notes, p_reference)
  returning id into v_payment_id;

  update public.schools
  set subscription_status = 'active',
      subscription_tier = p_tier,
      subscription_expiry_date = p_period_end,
      status_changed_by = auth.uid(),
      status_changed_at = now(),
      status_change_reason = coalesce(p_notes, 'Manual payment recorded')
  where id = p_school_id;

  insert into public.subscription_audit_log (school_id, admin_id, action, new_value, reason)
  values (p_school_id, auth.uid(), 'manual_payment', p_tier || ' / ' || p_amount::text, p_notes);

  return v_payment_id;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.record_payment(p_payload jsonb, p_is_arrears boolean)
 RETURNS transactions
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
declare
  t public.transactions;
  r public.transactions;
  v_rows int;
begin
  r := jsonb_populate_record(null::public.transactions, p_payload);

  if r.school_id is null or r.student_id is null then
    raise exception 'A school and a student are required';
  end if;
  if r.amount is null or r.amount <= 0 then
    raise exception 'Payment amount must be greater than zero';
  end if;
  if not exists (
    select 1 from public.students s
    where s.id = r.student_id and s.school_id = r.school_id
  ) then
    raise exception 'This student does not belong to this school';
  end if;
  if r.fee_id is not null and not exists (
    select 1 from public.fee_structures f
    where f.id = r.fee_id and f.school_id = r.school_id
  ) then
    raise exception 'This fee does not belong to this school';
  end if;

  select * into t from public.transactions
   where request_id = r.request_id and school_id = r.school_id;
  if found then
    return t;
  end if;

  begin
    insert into public.transactions (
      school_id, student_id, fee_id, student_name, amount, category, title,
      payment_method, academic_session, academic_term, receipt_no, request_id
    ) values (
      r.school_id, r.student_id, r.fee_id, r.student_name, r.amount, r.category, r.title,
      r.payment_method, r.academic_session, r.academic_term, r.receipt_no, r.request_id
    )
    returning * into t;
  exception when unique_violation then
    select * into t from public.transactions
     where request_id = r.request_id and school_id = r.school_id;
    if not found then
      raise exception 'Duplicate payment reference';
    end if;
    return t;
  end;

  if p_is_arrears then
    update public.students
       set wallet_balance = coalesce(wallet_balance, 0) + r.amount
     where id = r.student_id and school_id = r.school_id;
    get diagnostics v_rows = row_count;
    if v_rows <> 1 then
      raise exception 'Could not update the student wallet';
    end if;
  end if;

  return t;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.register_school(new_school_name text, new_acronym text, new_address text, new_full_name text, new_email text, new_phone text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_school_id uuid;
begin
  if auth.uid() is null then
    raise exception 'Not authenticated.';
  end if;

  if exists (select 1 from public.profiles where id = auth.uid()) then
    raise exception 'This account already has a profile.';
  end if;

  insert into public.schools (name, acronym, address, is_configured, subscription_status, subscription_tier)
  values (new_school_name, new_acronym, coalesce(new_address, ''), false, 'active', 'tier_1')
  returning id into v_school_id;

  insert into public.profiles (id, school_id, full_name, role, email, phone)
  values (auth.uid(), v_school_id, coalesce(new_full_name, 'Admin'), 'Admin', new_email, new_phone);

  return v_school_id;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.remove_broadcast_alert(p_title text, p_confirm boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_ids int;
begin
  select count(*) into v_ids
  from public.alerts
  where title = p_title and type in ('parent_alert', 'teacher_alert');

  if not p_confirm then
    return jsonb_build_object(
      'mode', 'PREVIEW ONLY - nothing was deleted',
      'alert_rows_that_would_be_deleted', v_ids
    );
  end if;

  -- clear the read receipts first so nothing blocks the delete
  begin
    delete from public.alert_reads
    where alert_id in (
      select id from public.alerts
      where title = p_title and type in ('parent_alert', 'teacher_alert')
    );
  exception when undefined_table or undefined_column then
    null;
  end;

  delete from public.alerts
  where title = p_title and type in ('parent_alert', 'teacher_alert');

  return jsonb_build_object('mode', 'DELETED', 'alert_rows_deleted', v_ids);
end;
$function$
;

CREATE OR REPLACE FUNCTION public.request_quiz_regeneration(p_note_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare n public.lesson_notes; v_enabled boolean; v_regen integer;
begin
  select * into n from public.lesson_notes where id = p_note_id and deleted_at is null;
  if not found then raise exception 'NOTE_NOT_FOUND'; end if;
  if not (n.teacher_id = auth.uid() or public.check_is_tenant_admin(n.school_id)) then
    raise exception 'NOT_ALLOWED';
  end if;
  if n.status <> 'approved' then raise exception 'NOTE_NOT_APPROVED'; end if;
  select ai_quiz_enabled into v_enabled from public.schools where id = n.school_id;
  if not coalesce(v_enabled, false) then raise exception 'AI_QUIZ_OFF'; end if;
  select coalesce(regenerations, 0) into v_regen from public.quiz_jobs where lesson_note_id = p_note_id;
  if coalesce(v_regen, 0) >= 3 then raise exception 'REGEN_LIMIT'; end if;
  delete from public.quiz_questions where lesson_note_id = p_note_id;
  insert into public.quiz_jobs (lesson_note_id, school_id, regenerations) values (p_note_id, n.school_id, 1)
  on conflict (lesson_note_id) do update
    set status = 'pending', attempts = 0, last_error = null, run_after = now(), claimed_at = null,
        finished_at = null, question_count = null, model = null,
        regenerations = public.quiz_jobs.regenerations + 1;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.resume_school_on_term_change()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
begin
  -- The school resumes automatically when the term or session changes.
  if new.current_term is distinct from old.current_term
     or new.current_session is distinct from old.current_session then
    new.is_on_holiday := false;
    new.holiday_started_at := null;
    new.holiday_resumes_on := null;
    new.holiday_last_reminder_on := null;
  end if;
  return new;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.school_can_write(target_school_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select public.is_super_admin() or exists (
    select 1 from public.schools s
    where s.id = target_school_id
      and s.subscription_status = 'active'
      and (
        s.subscription_tier = 'tier_1'
        or s.is_free_granted
        or s.subscription_expiry_date is null
        or s.subscription_expiry_date >= current_date
      )
  );
$function$
;

CREATE OR REPLACE FUNCTION public.school_parent_tokens(p_school_id uuid)
 RETURNS text[]
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select coalesce(array_agg(distinct t.tok), '{}'::text[])
  from public.students s
  join auth.users u on lower(u.email) = lower(s.parent_email)
  join public.profiles p on p.id = u.id and trim(lower(p.role)) = 'parent'
  cross join lateral unnest(coalesce(p.fcm_tokens, '{}'::text[])) as t(tok)
  where s.school_id = p_school_id
    and s.parent_email is not null
    and coalesce(s.is_active, true);
$function$
;

CREATE OR REPLACE FUNCTION public.set_free_granted(p_school_id uuid, p_is_free_granted boolean, p_reason text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_old boolean;
begin
  if not public.is_super_admin() then
    raise exception 'Only a super admin can grant or revoke free access.';
  end if;

  select is_free_granted into v_old from public.schools where id = p_school_id;

  update public.schools set is_free_granted = p_is_free_granted where id = p_school_id;

  insert into public.subscription_audit_log (school_id, admin_id, action, previous_value, new_value, reason)
  values (
    p_school_id, auth.uid(),
    case when p_is_free_granted then 'free_grant' else 'free_revoke' end,
    v_old::text, p_is_free_granted::text, p_reason
  );
end;
$function$
;

CREATE OR REPLACE FUNCTION public.set_school_status(p_school_id uuid, p_new_status text, p_reason text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_old_status text;
begin
  if not public.is_super_admin() then
    raise exception 'Only a super admin can change school status.';
  end if;
  if p_new_status not in ('active','paused_payment','terminated') then
    raise exception 'Invalid status: %', p_new_status;
  end if;

  select subscription_status into v_old_status from public.schools where id = p_school_id;

  update public.schools
  set subscription_status = p_new_status,
      status_changed_by = auth.uid(),
      status_changed_at = now(),
      status_change_reason = p_reason
  where id = p_school_id;

  insert into public.subscription_audit_log (school_id, admin_id, action, previous_value, new_value, reason)
  values (p_school_id, auth.uid(), 'status_change', v_old_status, p_new_status, p_reason);
end;
$function$
;

CREATE OR REPLACE FUNCTION public.sync_auth_ban_with_suspension()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth'
AS $function$
begin
  -- Suspending a profile also blocks the person's login at the server, so a
  -- suspended user can no longer refresh their session or save anything.
  if new.is_suspended is distinct from old.is_suspended then
    if coalesce(new.is_suspended, false) then
      update auth.users set banned_until = now() + interval '100 years' where id = new.id;
    else
      update auth.users set banned_until = null where id = new.id;
    end if;
  end if;
  return new;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.teacher_has_assignment(p_school_id uuid, p_class text, p_subject text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select exists (
    select 1 from public.staff_assignments sa
    where sa.staff_id = auth.uid()
      and sa.school_id = p_school_id
      and lower(trim(sa.class_assigned)) = lower(trim(p_class))
      and lower(trim(sa.subject_assigned)) = lower(trim(p_subject))
  );
$function$
;

-- ============================================================================
-- 3. Indexes (other than primary/unique keys), RLS, policies, triggers
-- ============================================================================
CREATE INDEX curriculum_docs_lookup ON public.curriculum_docs USING btree (school_id, lower(class_name), lower(subject_name)) WHERE (deleted_at IS NULL);

CREATE INDEX finance_adjustment_log_school_batch_idx ON public.finance_adjustment_log USING btree (school_id, batch);

CREATE INDEX idx_activity_logs_school_date ON public.activity_logs USING btree (school_id, created_at DESC);

CREATE INDEX idx_alert_reads_user_id ON public.alert_reads USING btree (user_id);

CREATE INDEX idx_school_subscription_payments_school_id ON public.school_subscription_payments USING btree (school_id);

CREATE INDEX lesson_notes_by_status ON public.lesson_notes USING btree (school_id, status, updated_at DESC) WHERE (deleted_at IS NULL);

CREATE INDEX lesson_notes_by_teacher ON public.lesson_notes USING btree (teacher_id, updated_at DESC) WHERE (deleted_at IS NULL);

CREATE UNIQUE INDEX lesson_notes_one_per_week ON public.lesson_notes USING btree (school_id, lower(class_name), lower(subject_name), session, term, week_no) WHERE (deleted_at IS NULL);

CREATE UNIQUE INDEX notification_outbox_dedupe ON public.notification_outbox USING btree (user_id, dedupe_key) WHERE (dedupe_key IS NOT NULL);

CREATE INDEX notification_outbox_pending ON public.notification_outbox USING btree (created_at) WHERE (status = ANY (ARRAY['pending'::text, 'sending'::text]));

CREATE INDEX quiz_jobs_waiting ON public.quiz_jobs USING btree (run_after) WHERE (status = ANY (ARRAY['pending'::text, 'processing'::text]));

CREATE INDEX quiz_questions_active ON public.quiz_questions USING btree (school_id, lower(class_name), lower(subject_name), session, term, week_no) WHERE (status = 'active'::text);

CREATE INDEX quiz_questions_by_note ON public.quiz_questions USING btree (lesson_note_id, created_at);

CREATE UNIQUE INDEX transactions_request_id_key ON public.transactions USING btree (request_id);

CREATE UNIQUE INDEX unique_class_master ON public.staff_assignments USING btree (school_id, class_assigned) WHERE (subject_assigned IS NULL);

CREATE UNIQUE INDEX unique_subject_teacher ON public.staff_assignments USING btree (school_id, class_assigned, subject_assigned) WHERE (subject_assigned IS NOT NULL);

alter table public.activity_logs enable row level security;

alter table public.admin_notifications enable row level security;

alter table public.affective_traits enable row level security;

alter table public.alert_reads enable row level security;

alter table public.alerts enable row level security;

alter table public.alumni enable row level security;

alter table public.attendance enable row level security;

alter table public.class_subjects enable row level security;

alter table public.classes enable row level security;

alter table public.curriculum_docs enable row level security;

alter table public.exam_scores enable row level security;

alter table public.fee_deletion_log enable row level security;

alter table public.fee_structures enable row level security;

alter table public.finance_adjustment_log enable row level security;

alter table public.lesson_notes enable row level security;

alter table public.notification_outbox enable row level security;

alter table public.profiles enable row level security;

alter table public.quiz_jobs enable row level security;

alter table public.quiz_questions enable row level security;

alter table public.school_feedbacks enable row level security;

alter table public.school_subscription_payments enable row level security;

alter table public.schools enable row level security;

alter table public.staff_assignments enable row level security;

alter table public.students enable row level security;

alter table public.subscription_audit_log enable row level security;

alter table public.subscription_tiers enable row level security;

alter table public.super_admins enable row level security;

alter table public.term_results enable row level security;

alter table public.transactions enable row level security;

create policy "Users can log their own activity" on public.activity_logs as permissive for insert to authenticated
  with check ((auth.uid() = user_id));

create policy "Only super admins mark notifications read" on public.admin_notifications as permissive for update to authenticated
  using (is_super_admin())
  with check (is_super_admin());

create policy "Only super admins view notifications" on public.admin_notifications as permissive for select to authenticated
  using (is_super_admin());

create policy "Active subscription required to delete affective_traits" on public.affective_traits as restrictive for delete to authenticated
  using (school_can_write(school_id));

create policy "Active subscription required to update affective_traits" on public.affective_traits as restrictive for update to authenticated
  using (school_can_write(school_id))
  with check (school_can_write(school_id));

create policy "Active subscription required to write affective_traits" on public.affective_traits as restrictive for insert to authenticated
  with check (school_can_write(school_id));

create policy "School staff and the student's parent read traits" on public.affective_traits as permissive for select to authenticated
  using (((school_id IN ( SELECT p.school_id
   FROM profiles p
  WHERE ((p.id = ( SELECT auth.uid() AS uid)) AND (lower(TRIM(BOTH FROM p.role)) = ANY (ARRAY['admin'::text, 'teacher'::text, 'principal'::text]))))) OR is_parent_of_student(student_id)));

create policy "Tenant Staff can delete traits" on public.affective_traits as permissive for delete to authenticated
  using ((EXISTS ( SELECT 1
   FROM profiles
  WHERE ((profiles.id = auth.uid()) AND (lower(profiles.role) = ANY (ARRAY['admin'::text, 'teacher'::text])) AND (profiles.school_id = affective_traits.school_id)))));

create policy "Tenant Staff can insert traits" on public.affective_traits as permissive for insert to authenticated
  with check ((EXISTS ( SELECT 1
   FROM profiles
  WHERE ((profiles.id = auth.uid()) AND (lower(profiles.role) = ANY (ARRAY['admin'::text, 'teacher'::text])) AND (profiles.school_id = affective_traits.school_id)))));

create policy "Tenant Staff can update traits" on public.affective_traits as permissive for update to authenticated
  using ((EXISTS ( SELECT 1
   FROM profiles
  WHERE ((profiles.id = auth.uid()) AND (lower(profiles.role) = ANY (ARRAY['admin'::text, 'teacher'::text])) AND (profiles.school_id = affective_traits.school_id)))));

create policy "Users can insert their own alert reads" on public.alert_reads as permissive for insert to public
  with check ((auth.uid() = user_id));

create policy "Users can view their own alert reads" on public.alert_reads as permissive for select to public
  using ((auth.uid() = user_id));

create policy "Active subscription required to delete alerts" on public.alerts as restrictive for delete to authenticated
  using (school_can_write(school_id));

create policy "Active subscription required to update alerts" on public.alerts as restrictive for update to authenticated
  using (school_can_write(school_id))
  with check (school_can_write(school_id));

create policy "Active subscription required to write alerts" on public.alerts as restrictive for insert to authenticated
  with check (school_can_write(school_id));

create policy "Allow public to read school website alerts" on public.alerts as permissive for select to anon
  using ((type = 'school_website'::text));

create policy "Parents can view alerts for their children's school" on public.alerts as permissive for select to authenticated
  using ((school_id IN ( SELECT students.school_id
   FROM students
  WHERE (students.parent_email = (auth.jwt() ->> 'email'::text)))));

create policy "Tenant staff can create alerts" on public.alerts as permissive for insert to authenticated
  with check ((is_super_admin() OR ((school_id = get_my_school_id()) AND (EXISTS ( SELECT 1
   FROM profiles
  WHERE ((profiles.id = auth.uid()) AND (lower(profiles.role) = ANY (ARRAY['admin'::text, 'principal'::text, 'teacher'::text, 'bursar'::text]))))))));

create policy "Tenant staff can delete alerts" on public.alerts as permissive for delete to authenticated
  using ((is_super_admin() OR ((school_id = get_my_school_id()) AND (EXISTS ( SELECT 1
   FROM profiles
  WHERE ((profiles.id = auth.uid()) AND (lower(profiles.role) = ANY (ARRAY['admin'::text, 'principal'::text]))))))));

create policy "Tenant staff can view alerts" on public.alerts as permissive for select to authenticated
  using ((is_super_admin() OR (school_id = get_my_school_id())));

create policy "Parents can view their children's attendance" on public.attendance as permissive for select to authenticated
  using ((student_id IN ( SELECT s.id
   FROM students s
  WHERE (s.parent_email = (auth.jwt() ->> 'email'::text)))));

create policy "Staff can delete attendance in their school" on public.attendance as permissive for delete to public
  using ((school_id IN ( SELECT profiles.school_id
   FROM profiles
  WHERE (profiles.id = auth.uid()))));

create policy "Staff can insert attendance in their school" on public.attendance as permissive for insert to public
  with check ((school_id IN ( SELECT profiles.school_id
   FROM profiles
  WHERE (profiles.id = auth.uid()))));

create policy "Staff can update attendance in their school" on public.attendance as permissive for update to public
  using ((school_id IN ( SELECT profiles.school_id
   FROM profiles
  WHERE (profiles.id = auth.uid()))));

create policy "Staff can view attendance in their school" on public.attendance as permissive for select to public
  using ((school_id IN ( SELECT profiles.school_id
   FROM profiles
  WHERE (profiles.id = auth.uid()))));

create policy "Tenant admins manage class_subjects" on public.class_subjects as permissive for all to authenticated
  using ((is_super_admin() OR ((school_id = get_my_school_id()) AND (EXISTS ( SELECT 1
   FROM profiles
  WHERE ((profiles.id = auth.uid()) AND (lower(profiles.role) = ANY (ARRAY['admin'::text, 'principal'::text]))))))))
  with check ((is_super_admin() OR ((school_id = get_my_school_id()) AND (EXISTS ( SELECT 1
   FROM profiles
  WHERE ((profiles.id = auth.uid()) AND (lower(profiles.role) = ANY (ARRAY['admin'::text, 'principal'::text]))))))));

create policy "Tenant staff can view class_subjects" on public.class_subjects as permissive for select to authenticated
  using ((is_super_admin() OR (school_id = get_my_school_id())));

create policy "Tenant admins manage classes" on public.classes as permissive for all to authenticated
  using ((is_super_admin() OR ((school_id = get_my_school_id()) AND (EXISTS ( SELECT 1
   FROM profiles
  WHERE ((profiles.id = auth.uid()) AND (lower(profiles.role) = ANY (ARRAY['admin'::text, 'principal'::text]))))))))
  with check ((is_super_admin() OR ((school_id = get_my_school_id()) AND (EXISTS ( SELECT 1
   FROM profiles
  WHERE ((profiles.id = auth.uid()) AND (lower(profiles.role) = ANY (ARRAY['admin'::text, 'principal'::text]))))))));

create policy "Tenant staff can view classes" on public.classes as permissive for select to authenticated
  using ((is_super_admin() OR (school_id = get_my_school_id())));

create policy "Active subscription required to update curriculum_docs" on public.curriculum_docs as restrictive for update to authenticated
  using (school_can_write(school_id))
  with check (school_can_write(school_id));

create policy "Active subscription required to write curriculum_docs" on public.curriculum_docs as restrictive for insert to authenticated
  with check (school_can_write(school_id));

create policy "Admin adds curriculum docs" on public.curriculum_docs as permissive for insert to authenticated
  with check ((check_is_tenant_admin(school_id) AND (uploaded_by = auth.uid())));

create policy "Admin and assigned teachers read curriculum docs" on public.curriculum_docs as permissive for select to authenticated
  using (((deleted_at IS NULL) AND (check_is_tenant_admin(school_id) OR teacher_has_assignment(school_id, class_name, subject_name))));

create policy "Admin updates curriculum docs" on public.curriculum_docs as permissive for update to authenticated
  using (check_is_tenant_admin(school_id))
  with check (check_is_tenant_admin(school_id));

create policy "Active subscription required to delete exam_scores" on public.exam_scores as restrictive for delete to authenticated
  using (school_can_write(school_id));

create policy "Active subscription required to update exam_scores" on public.exam_scores as restrictive for update to authenticated
  using (school_can_write(school_id))
  with check (school_can_write(school_id));

create policy "Active subscription required to write exam_scores" on public.exam_scores as restrictive for insert to authenticated
  with check (school_can_write(school_id));

create policy "School staff and the student's parent read scores" on public.exam_scores as permissive for select to authenticated
  using (((school_id IN ( SELECT p.school_id
   FROM profiles p
  WHERE ((p.id = ( SELECT auth.uid() AS uid)) AND (lower(TRIM(BOTH FROM p.role)) = ANY (ARRAY['admin'::text, 'teacher'::text, 'principal'::text]))))) OR is_parent_of_student(student_id)));

create policy "Tenant Staff can delete scores" on public.exam_scores as permissive for delete to authenticated
  using ((EXISTS ( SELECT 1
   FROM profiles
  WHERE ((profiles.id = auth.uid()) AND (lower(profiles.role) = ANY (ARRAY['admin'::text, 'teacher'::text])) AND (profiles.school_id = exam_scores.school_id)))));

create policy "Tenant Staff can insert scores" on public.exam_scores as permissive for insert to authenticated
  with check ((EXISTS ( SELECT 1
   FROM profiles
  WHERE ((profiles.id = auth.uid()) AND (lower(profiles.role) = ANY (ARRAY['admin'::text, 'teacher'::text])) AND (profiles.school_id = exam_scores.school_id)))));

create policy "Tenant Staff can update scores" on public.exam_scores as permissive for update to authenticated
  using ((EXISTS ( SELECT 1
   FROM profiles
  WHERE ((profiles.id = auth.uid()) AND (lower(profiles.role) = ANY (ARRAY['admin'::text, 'teacher'::text])) AND (profiles.school_id = exam_scores.school_id)))));

create policy "Admins can log fee deletions" on public.fee_deletion_log as permissive for insert to authenticated
  with check (((school_id = get_my_school_id()) AND (deleted_by = auth.uid()) AND (EXISTS ( SELECT 1
   FROM profiles p
  WHERE ((p.id = auth.uid()) AND (lower(p.role) = 'admin'::text))))));

create policy "Admins can view their fee deletion log" on public.fee_deletion_log as permissive for select to authenticated
  using (((school_id = get_my_school_id()) AND (EXISTS ( SELECT 1
   FROM profiles p
  WHERE ((p.id = auth.uid()) AND (lower(p.role) = 'admin'::text))))));

create policy "Active subscription required to delete fee_structures" on public.fee_structures as restrictive for delete to authenticated
  using (school_can_write(school_id));

create policy "Active subscription required to update fee_structures" on public.fee_structures as restrictive for update to authenticated
  using (school_can_write(school_id))
  with check (school_can_write(school_id));

create policy "Active subscription required to write fee_structures" on public.fee_structures as restrictive for insert to authenticated
  with check (school_can_write(school_id));

create policy "Admins can add fee structures" on public.fee_structures as permissive for insert to authenticated
  with check (((school_id = get_my_school_id()) AND (EXISTS ( SELECT 1
   FROM profiles p
  WHERE ((p.id = auth.uid()) AND (lower(p.role) = 'admin'::text))))));

create policy "Admins can delete fee structures" on public.fee_structures as permissive for delete to authenticated
  using (((school_id = get_my_school_id()) AND (EXISTS ( SELECT 1
   FROM profiles p
  WHERE ((p.id = auth.uid()) AND (lower(p.role) = 'admin'::text))))));

create policy "Admins can edit fee structures" on public.fee_structures as permissive for update to authenticated
  using (((school_id = get_my_school_id()) AND (EXISTS ( SELECT 1
   FROM profiles p
  WHERE ((p.id = auth.uid()) AND (lower(p.role) = 'admin'::text))))))
  with check (((school_id = get_my_school_id()) AND (EXISTS ( SELECT 1
   FROM profiles p
  WHERE ((p.id = auth.uid()) AND (lower(p.role) = 'admin'::text))))));

create policy "Parents can view their schools fees" on public.fee_structures as permissive for select to public
  using ((school_id IN ( SELECT students.school_id
   FROM students
  WHERE (students.parent_email = (auth.jwt() ->> 'email'::text)))));

create policy "School members can view fee structures" on public.fee_structures as permissive for select to authenticated
  using ((school_id = get_my_school_id()));

create policy "Admins can view their school adjustments" on public.finance_adjustment_log as permissive for select to authenticated
  using (((school_id = get_my_school_id()) AND (EXISTS ( SELECT 1
   FROM profiles p
  WHERE ((p.id = auth.uid()) AND (lower(p.role) = 'admin'::text))))));

create policy "Active subscription required to update lesson_notes" on public.lesson_notes as restrictive for update to authenticated
  using (school_can_write(school_id))
  with check (school_can_write(school_id));

create policy "Active subscription required to write lesson_notes" on public.lesson_notes as restrictive for insert to authenticated
  with check (school_can_write(school_id));

create policy "Admin and the owner read lesson notes" on public.lesson_notes as permissive for select to authenticated
  using (((deleted_at IS NULL) AND (check_is_tenant_admin(school_id) OR (teacher_id = auth.uid()))));

create policy "Assigned teachers add lesson notes" on public.lesson_notes as permissive for insert to authenticated
  with check (((teacher_id = auth.uid()) AND teacher_has_assignment(school_id, class_name, subject_name) AND (status = ANY (ARRAY['draft'::text, 'submitted'::text]))));

create policy "Owner or admin update lesson notes" on public.lesson_notes as permissive for update to authenticated
  using ((check_is_tenant_admin(school_id) OR (teacher_id = auth.uid())))
  with check ((check_is_tenant_admin(school_id) OR (teacher_id = auth.uid())));

create policy "Tenant admins manage profiles in their school" on public.profiles as permissive for update to authenticated
  using ((school_id = get_my_admin_school_id()))
  with check ((school_id = get_my_admin_school_id()));

create policy "Trideta Owners have full access to profiles" on public.profiles as permissive for all to public
  using ((EXISTS ( SELECT 1
   FROM super_admins
  WHERE (super_admins.id = auth.uid()))));

create policy "Users can create their own profile" on public.profiles as permissive for insert to authenticated
  with check (((auth.uid() = id) AND can_self_register_profile(role, school_id)));

create policy "Users can update their own profile" on public.profiles as permissive for update to authenticated
  using ((auth.uid() = id))
  with check ((auth.uid() = id));

create policy "Users can view profiles in their school" on public.profiles as permissive for select to authenticated
  using ((school_id = get_my_school_id()));

create policy "Users can view their own profile" on public.profiles as permissive for select to authenticated
  using ((auth.uid() = id));

create policy "Admin and the note's teacher read quiz jobs" on public.quiz_jobs as permissive for select to authenticated
  using ((check_is_tenant_admin(school_id) OR (EXISTS ( SELECT 1
   FROM lesson_notes n
  WHERE ((n.id = quiz_jobs.lesson_note_id) AND (n.teacher_id = auth.uid()))))));

create policy "Active subscription required to review quiz_questions" on public.quiz_questions as restrictive for update to authenticated
  using (school_can_write(school_id))
  with check (school_can_write(school_id));

create policy "Admin and the note's teacher read questions" on public.quiz_questions as permissive for select to authenticated
  using ((check_is_tenant_admin(school_id) OR (EXISTS ( SELECT 1
   FROM lesson_notes n
  WHERE ((n.id = quiz_questions.lesson_note_id) AND (n.teacher_id = auth.uid()))))));

create policy "Admin and the note's teacher review questions" on public.quiz_questions as permissive for update to authenticated
  using ((check_is_tenant_admin(school_id) OR (EXISTS ( SELECT 1
   FROM lesson_notes n
  WHERE ((n.id = quiz_questions.lesson_note_id) AND (n.teacher_id = auth.uid()))))))
  with check ((check_is_tenant_admin(school_id) OR (EXISTS ( SELECT 1
   FROM lesson_notes n
  WHERE ((n.id = quiz_questions.lesson_note_id) AND (n.teacher_id = auth.uid()))))));

create policy "Super Admins control all feedback" on public.school_feedbacks as permissive for all to public
  using ((EXISTS ( SELECT 1
   FROM super_admins
  WHERE (super_admins.id = auth.uid()))));

create policy "Super admins view all payments" on public.school_subscription_payments as permissive for select to authenticated
  using (is_super_admin());

create policy "Tenant admins view own school payments" on public.school_subscription_payments as permissive for select to authenticated
  using (((school_id = get_my_school_id()) AND (EXISTS ( SELECT 1
   FROM profiles
  WHERE ((profiles.id = auth.uid()) AND (lower(profiles.role) = ANY (ARRAY['admin'::text, 'principal'::text, 'bursar'::text])))))));

create policy "Parents can view their children's school" on public.schools as permissive for select to authenticated
  using ((id IN ( SELECT students.school_id
   FROM students
  WHERE (students.parent_email = (auth.jwt() ->> 'email'::text)))));

create policy "Parents can view their children's schools" on public.schools as permissive for select to authenticated
  using ((id IN ( SELECT s.school_id
   FROM students s
  WHERE (s.parent_email = (auth.jwt() ->> 'email'::text)))));

create policy "Tenant admins can update own school" on public.schools as permissive for update to authenticated
  using ((id = get_my_admin_school_id()))
  with check ((id = get_my_admin_school_id()));

create policy "Trideta Owners have full access to schools" on public.schools as permissive for all to public
  using ((EXISTS ( SELECT 1
   FROM super_admins
  WHERE (super_admins.id = auth.uid()))));

create policy "View own school" on public.schools as permissive for select to public
  using ((id IN ( SELECT profiles.school_id
   FROM profiles
  WHERE (profiles.id = auth.uid()))));

create policy "School management can alter assignments" on public.staff_assignments as permissive for all to public
  using (((school_id = ( SELECT profiles.school_id
   FROM profiles
  WHERE (profiles.id = auth.uid()))) AND (( SELECT lower(profiles.role) AS lower
   FROM profiles
  WHERE (profiles.id = auth.uid())) = ANY (ARRAY['admin'::text, 'principal'::text]))))
  with check (((school_id = ( SELECT profiles.school_id
   FROM profiles
  WHERE (profiles.id = auth.uid()))) AND (( SELECT lower(profiles.role) AS lower
   FROM profiles
  WHERE (profiles.id = auth.uid())) = ANY (ARRAY['admin'::text, 'principal'::text]))));

create policy "Staff view assignments" on public.staff_assignments as permissive for select to public
  using ((school_id IN ( SELECT profiles.school_id
   FROM profiles
  WHERE (profiles.id = auth.uid()))));

create policy "View school assignments" on public.staff_assignments as permissive for select to public
  using ((school_id IN ( SELECT profiles.school_id
   FROM profiles
  WHERE (profiles.id = auth.uid()))));

create policy "Active subscription required to delete students" on public.students as restrictive for delete to authenticated
  using (school_can_write(school_id));

create policy "Active subscription required to update students" on public.students as restrictive for update to authenticated
  using (school_can_write(school_id))
  with check (school_can_write(school_id));

create policy "Active subscription required to write students" on public.students as restrictive for insert to authenticated
  with check (school_can_write(school_id));

create policy "Parents can view their own children" on public.students as permissive for select to authenticated
  using ((parent_email = (auth.jwt() ->> 'email'::text)));

create policy "Tenant staff can admit students" on public.students as permissive for insert to authenticated
  with check ((is_super_admin() OR ((school_id = get_my_school_id()) AND (EXISTS ( SELECT 1
   FROM profiles
  WHERE ((profiles.id = auth.uid()) AND (lower(profiles.role) = ANY (ARRAY['admin'::text, 'principal'::text, 'bursar'::text]))))))));

create policy "Tenant staff can remove students" on public.students as permissive for delete to authenticated
  using ((is_super_admin() OR ((school_id = get_my_school_id()) AND (EXISTS ( SELECT 1
   FROM profiles
  WHERE ((profiles.id = auth.uid()) AND (lower(profiles.role) = ANY (ARRAY['admin'::text, 'principal'::text, 'bursar'::text]))))))));

create policy "Tenant staff can update students" on public.students as permissive for update to authenticated
  using ((is_super_admin() OR ((school_id = get_my_school_id()) AND (EXISTS ( SELECT 1
   FROM profiles
  WHERE ((profiles.id = auth.uid()) AND (lower(profiles.role) = ANY (ARRAY['admin'::text, 'principal'::text, 'bursar'::text]))))))))
  with check ((is_super_admin() OR ((school_id = get_my_school_id()) AND (EXISTS ( SELECT 1
   FROM profiles
  WHERE ((profiles.id = auth.uid()) AND (lower(profiles.role) = ANY (ARRAY['admin'::text, 'principal'::text, 'bursar'::text]))))))));

create policy "Tenant staff can view students" on public.students as permissive for select to authenticated
  using ((is_super_admin() OR (school_id = get_my_school_id())));

create policy "Only super admins view audit log" on public.subscription_audit_log as permissive for select to authenticated
  using (is_super_admin());

create policy "Anyone can view tier pricing" on public.subscription_tiers as permissive for select to anon, authenticated
  using (true);

create policy "Only super admins manage tiers" on public.subscription_tiers as permissive for all to authenticated
  using (is_super_admin())
  with check (is_super_admin());

create policy "Super admins can verify themselves" on public.super_admins as permissive for select to public
  using ((auth.uid() = id));

create policy "Active subscription required to delete term_results" on public.term_results as restrictive for delete to authenticated
  using (school_can_write(school_id));

create policy "Active subscription required to update term_results" on public.term_results as restrictive for update to authenticated
  using (school_can_write(school_id))
  with check (school_can_write(school_id));

create policy "Active subscription required to write term_results" on public.term_results as restrictive for insert to authenticated
  with check (school_can_write(school_id));

create policy "Admins have full access to their school results" on public.term_results as permissive for all to authenticated
  using (check_is_tenant_admin(school_id))
  with check (check_is_tenant_admin(school_id));

create policy "School staff and the student's parent read term results" on public.term_results as permissive for select to authenticated
  using (((school_id IN ( SELECT p.school_id
   FROM profiles p
  WHERE ((p.id = ( SELECT auth.uid() AS uid)) AND (lower(TRIM(BOTH FROM p.role)) = ANY (ARRAY['admin'::text, 'teacher'::text, 'principal'::text]))))) OR is_parent_of_student(student_id)));

create policy "Active subscription required to delete transactions" on public.transactions as restrictive for delete to authenticated
  using (school_can_write(school_id));

create policy "Active subscription required to update transactions" on public.transactions as restrictive for update to authenticated
  using (school_can_write(school_id))
  with check (school_can_write(school_id));

create policy "Active subscription required to write transactions" on public.transactions as restrictive for insert to authenticated
  with check (school_can_write(school_id));

create policy "Admins can delete transactions" on public.transactions as permissive for delete to authenticated
  using (((school_id = get_my_school_id()) AND (EXISTS ( SELECT 1
   FROM profiles p
  WHERE ((p.id = auth.uid()) AND (lower(p.role) = 'admin'::text))))));

create policy "Finance staff can record transactions" on public.transactions as permissive for insert to authenticated
  with check (((school_id = get_my_school_id()) AND (EXISTS ( SELECT 1
   FROM profiles p
  WHERE ((p.id = auth.uid()) AND (lower(p.role) = ANY (ARRAY['admin'::text, 'bursar'::text])))))));

create policy "Parents can view their kids transactions" on public.transactions as permissive for select to public
  using ((student_id IN ( SELECT students.id
   FROM students
  WHERE (students.parent_email = (auth.jwt() ->> 'email'::text)))));

create policy "School members can view transactions" on public.transactions as permissive for select to authenticated
  using ((school_id = get_my_school_id()));

create policy "Admin Update Logos" on storage.objects as permissive for update to public
  using ((bucket_id = 'school_logos'::text));

create policy "Admin Upload Logos" on storage.objects as permissive for insert to public
  with check ((bucket_id = 'school_logos'::text));

create policy "Admins can upload staff photos" on storage.objects as permissive for insert to authenticated
  with check ((bucket_id = 'staff_passports'::text));

create policy "Authenticated Upload" on storage.objects as permissive for insert to public
  with check ((bucket_id = 'student_passports'::text));

create policy "Public Access" on storage.objects as permissive for all to public
  using ((bucket_id = 'passports'::text));

create policy "Public View" on storage.objects as permissive for select to public
  using ((bucket_id = 'student_passports'::text));

create policy "Public View Logos" on storage.objects as permissive for select to public
  using ((bucket_id = 'school_logos'::text));

create policy "Public can view staff photos" on storage.objects as permissive for select to public
  using ((bucket_id = 'staff_passports'::text));

CREATE TRIGGER notify_on_new_alert AFTER INSERT OR DELETE ON public.alerts FOR EACH ROW EXECUTE FUNCTION supabase_functions.http_request('https://tkuupmyrodazfrrembsc.supabase.co/functions/v1/send-push-notifications', 'POST', '{"Content-Type":"application/json","Authorization":"Bearer eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6InRrdXVwbXlyb2RhemZycmVtYnNjIiwicm9sZSI6ImFub24iLCJpYXQiOjE3NzA2MzE2MTAsImV4cCI6MjA4NjIwNzYxMH0.D46NbF3tu7Eaq2HreH4auh0flNNggubZZdKs9xgZQ4k"}', '{}', '5000');

CREATE TRIGGER trg_notify_curriculum_doc AFTER INSERT ON public.curriculum_docs FOR EACH ROW EXECUTE FUNCTION notify_on_curriculum_doc();

CREATE TRIGGER trg_lesson_note_guard BEFORE INSERT OR UPDATE ON public.lesson_notes FOR EACH ROW EXECUTE FUNCTION lesson_note_guard();

CREATE TRIGGER trg_notify_lesson_note AFTER INSERT OR UPDATE OF status ON public.lesson_notes FOR EACH ROW EXECUTE FUNCTION notify_on_lesson_note();

CREATE TRIGGER trg_quiz_on_note_status AFTER INSERT OR UPDATE OF status ON public.lesson_notes FOR EACH ROW EXECUTE FUNCTION quiz_on_note_status();

CREATE TRIGGER trg_notify_dispatch AFTER INSERT ON public.notification_outbox FOR EACH STATEMENT EXECUTE FUNCTION notify_dispatch_trigger();

CREATE TRIGGER trg_notify_new_parent AFTER INSERT ON public.profiles FOR EACH ROW EXECUTE FUNCTION notify_new_parent();

CREATE TRIGGER trg_protect_profile_privilege_columns BEFORE UPDATE ON public.profiles FOR EACH ROW EXECUTE FUNCTION protect_profile_privilege_columns();

CREATE TRIGGER trg_sync_auth_ban_with_suspension AFTER UPDATE OF is_suspended ON public.profiles FOR EACH ROW EXECUTE FUNCTION sync_auth_ban_with_suspension();

CREATE TRIGGER trg_quiz_dispatch AFTER INSERT ON public.quiz_jobs FOR EACH STATEMENT EXECUTE FUNCTION quiz_dispatch_trigger();

CREATE TRIGGER trg_quiz_notify_teacher AFTER UPDATE OF status ON public.quiz_jobs FOR EACH ROW EXECUTE FUNCTION quiz_notify_teacher();

CREATE TRIGGER trg_quiz_question_guard BEFORE UPDATE ON public.quiz_questions FOR EACH ROW EXECUTE FUNCTION quiz_question_guard();

CREATE TRIGGER trg_alert_parents_holiday AFTER UPDATE OF is_on_holiday, holiday_resumes_on ON public.schools FOR EACH ROW EXECUTE FUNCTION alert_parents_on_holiday_change();

CREATE TRIGGER trg_enforce_holiday_before_calendar_change BEFORE UPDATE OF current_term, current_session ON public.schools FOR EACH ROW EXECUTE FUNCTION enforce_holiday_before_calendar_change();

CREATE TRIGGER trg_notify_new_school AFTER INSERT ON public.schools FOR EACH ROW EXECUTE FUNCTION notify_new_school();

CREATE TRIGGER trg_protect_school_subscription_columns BEFORE UPDATE ON public.schools FOR EACH ROW EXECUTE FUNCTION protect_school_subscription_columns();

CREATE TRIGGER trg_quiz_on_school_toggle AFTER UPDATE OF ai_quiz_enabled ON public.schools FOR EACH ROW EXECUTE FUNCTION quiz_on_school_toggle();

CREATE TRIGGER trg_resume_school_on_term_change BEFORE UPDATE ON public.schools FOR EACH ROW EXECUTE FUNCTION resume_school_on_term_change();

CREATE TRIGGER trg_enforce_student_cap AFTER INSERT ON public.students FOR EACH ROW EXECUTE FUNCTION enforce_student_cap();

CREATE TRIGGER trg_notify_new_student AFTER INSERT ON public.students FOR EACH ROW EXECUTE FUNCTION notify_new_student();

CREATE TRIGGER trg_credit_wallet_on_fee_overpayment BEFORE INSERT ON public.transactions FOR EACH ROW EXECUTE FUNCTION credit_wallet_on_fee_overpayment();

CREATE TRIGGER trg_notify_bursar_payment AFTER INSERT ON public.transactions FOR EACH ROW EXECUTE FUNCTION notify_admins_of_bursar_payment();

-- ============================================================================
-- Function call permissions (as of the snapshot; "NO" = EXECUTE revoked)
-- ============================================================================
-- alert_parents_on_holiday_change()  anon=yes authenticated=yes
-- apply_term_rollover(p_school_id uuid, p_session text, p_from_term text, p_next_term text, p_debits jsonb)  anon=NO authenticated=yes
-- apply_verified_payment(p_reference text, p_school_id uuid, p_amount numeric, p_tier text, p_period_start date, p_period_end date)  anon=NO authenticated=NO
-- auth_is_admin()  anon=yes authenticated=yes
-- auth_user_school_id()  anon=yes authenticated=yes
-- broadcast_alert_to_all_schools(p_title text, p_message text, p_confirm boolean)  anon=NO authenticated=NO
-- bulk_advance_financials(p_school_id uuid, p_wallet_payload jsonb, p_class_ids uuid[], p_new_session text, p_new_term text)  anon=yes authenticated=yes
-- can_self_register_profile(p_role text, p_school_id uuid)  anon=yes authenticated=yes
-- check_is_tenant_admin(target_school_id uuid)  anon=yes authenticated=yes
-- check_staff_email(p_email text)  anon=NO authenticated=yes
-- claim_notifications(p_limit integer)  anon=NO authenticated=NO
-- claim_quiz_jobs(p_limit integer)  anon=NO authenticated=NO
-- create_admin_profile(new_id uuid, new_school_id uuid, new_full_name text, new_email text, new_phone text)  anon=NO authenticated=NO
-- credit_wallet_on_fee_overpayment()  anon=yes authenticated=yes
-- delete_fee(p_fee_id uuid, p_refund boolean)  anon=NO authenticated=yes
-- enforce_holiday_before_calendar_change()  anon=yes authenticated=yes
-- enforce_student_cap()  anon=NO authenticated=NO
-- execute_end_of_year_proceedings(p_school_id uuid, p_new_session text, p_new_term text, p_new_classes jsonb, p_promotions jsonb, p_graduations jsonb, p_debts jsonb)  anon=yes authenticated=yes
-- execute_end_of_year_proceedings(p_school_id uuid, p_source_class_id uuid, p_new_session text, p_new_term text, p_promotions jsonb, p_debts jsonb)  anon=yes authenticated=yes
-- expire_overdue_subscriptions()  anon=NO authenticated=NO
-- get_my_admin_school_id()  anon=NO authenticated=yes
-- get_my_school_id()  anon=yes authenticated=yes
-- get_user_id_by_email(user_email text)  anon=NO authenticated=NO
-- is_parent_of_student(p_student_id uuid)  anon=NO authenticated=yes
-- is_super_admin()  anon=NO authenticated=yes
-- lesson_note_guard()  anon=yes authenticated=yes
-- notify_admins_of_bursar_payment()  anon=yes authenticated=yes
-- notify_dispatch()  anon=NO authenticated=NO
-- notify_dispatch_if_pending()  anon=NO authenticated=NO
-- notify_dispatch_trigger()  anon=yes authenticated=yes
-- notify_expiring_soon()  anon=NO authenticated=NO
-- notify_new_parent()  anon=NO authenticated=NO
-- notify_new_school()  anon=NO authenticated=NO
-- notify_new_student()  anon=NO authenticated=NO
-- notify_on_curriculum_doc()  anon=yes authenticated=yes
-- notify_on_lesson_note()  anon=yes authenticated=yes
-- parent_children_summary(p_email text, p_school uuid)  anon=NO authenticated=NO
-- protect_profile_privilege_columns()  anon=NO authenticated=NO
-- protect_school_subscription_columns()  anon=NO authenticated=NO
-- purge_old_activity_logs()  anon=yes authenticated=yes
-- queue_holiday_reminders()  anon=NO authenticated=NO
-- queue_notification(p_user_ids uuid[], p_title text, p_body text, p_data jsonb, p_dedupe_key text)  anon=NO authenticated=NO
-- quiz_dispatch()  anon=NO authenticated=NO
-- quiz_dispatch_if_waiting()  anon=NO authenticated=NO
-- quiz_dispatch_trigger()  anon=yes authenticated=yes
-- quiz_notify_teacher()  anon=yes authenticated=yes
-- quiz_on_note_status()  anon=yes authenticated=yes
-- quiz_on_school_toggle()  anon=yes authenticated=yes
-- quiz_question_guard()  anon=yes authenticated=yes
-- record_manual_payment(p_school_id uuid, p_amount numeric, p_tier text, p_payment_cycle text, p_period_start date, p_period_end date, p_payment_method text, p_reference text, p_notes text)  anon=NO authenticated=yes
-- record_payment(p_payload jsonb, p_is_arrears boolean)  anon=NO authenticated=yes
-- register_school(new_school_name text, new_acronym text, new_address text, new_full_name text, new_email text, new_phone text)  anon=NO authenticated=yes
-- remove_broadcast_alert(p_title text, p_confirm boolean)  anon=NO authenticated=NO
-- request_quiz_regeneration(p_note_id uuid)  anon=NO authenticated=yes
-- resume_school_on_term_change()  anon=yes authenticated=yes
-- school_can_write(target_school_id uuid)  anon=NO authenticated=yes
-- school_parent_tokens(p_school_id uuid)  anon=NO authenticated=NO
-- set_free_granted(p_school_id uuid, p_is_free_granted boolean, p_reason text)  anon=NO authenticated=yes
-- set_school_status(p_school_id uuid, p_new_status text, p_reason text)  anon=NO authenticated=yes
-- sync_auth_ban_with_suspension()  anon=yes authenticated=yes
-- teacher_has_assignment(p_school_id uuid, p_class text, p_subject text)  anon=yes authenticated=yes

-- ============================================================================
-- Scheduled jobs (pg_cron)
-- ============================================================================
-- job 1  schedule "0 1 * * *"    select public.expire_overdue_subscriptions();
-- job 2  schedule "5 1 * * *"    select public.notify_expiring_soon();
-- job 3  schedule "*/5 * * * *"  select public.notify_dispatch_if_pending()
-- job 4  schedule "0 6 * * *"    select public.queue_holiday_reminders()
-- job 5  schedule "30 2 * * *"   delete from public.notification_outbox where status in ('sent', 'no_device', 'failed') and created_at < now() - interval '30 days'
-- job 6  schedule "*/5 * * * *"  select public.quiz_dispatch_if_waiting()

-- ============================================================================
-- Storage buckets (all four are public today)
-- ============================================================================
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types) values ('passports', 'passports', true, null, NULL) on conflict (id) do nothing;
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types) values ('school_logos', 'school_logos', true, null, NULL) on conflict (id) do nothing;
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types) values ('staff_passports', 'staff_passports', true, null, NULL) on conflict (id) do nothing;
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types) values ('student_passports', 'student_passports', true, null, NULL) on conflict (id) do nothing;
