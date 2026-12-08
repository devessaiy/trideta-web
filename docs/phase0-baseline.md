# Phase 0: Safety net and baseline (2026-12-08)

**Nothing live was changed.** All database work was read-only queries. No edge function was deployed. No app code was touched.

## 1. What was done

| Item | Result |
|---|---|
| Live edge functions pulled into the repo | All 12, from the live project. 6 were missing from the repo and are now added. 6 were in the repo but **older than live**; they're now replaced with the live code (the old versions stay in git history). |
| `supabase/config.toml` | Added entries for the 8 functions it didn't list, with the same `verify_jwt` setting as live. `paystack-webhook` must stay `verify_jwt = false`. |
| Database schema snapshot | `supabase/schema/baseline_2026-12-08.sql`: 29 tables, 61 functions, 16 extra indexes, RLS on every table, 104 policies, 23 triggers, function permissions, 6 scheduled jobs, 4 storage buckets. Each section was checked against a fingerprint computed on the server and **matches exactly** (ignoring line endings and trailing spaces). |
| Database speed baseline | Section 3 below. |
| App size baseline | **Blocked, needs you.** See section 4. |

### Why the repo copies were dangerous
The 6 older repo functions (`create-parent-account`, `create-staff-account`, `manage-user-auth`, `migrate-parent-email`, `reset-parent-password`, `send-push-notifications`) lack the caller checks the live versions have, such as "caller must be the admin of this school". Anyone who ran `supabase functions deploy` from the repo would have **removed those protections in production**. The repo now matches live.

### Why the snapshot is not in `supabase/migrations`
`supabase db push` would try to run it against the live database. It's a reference only. Every database change from Phase 1 on goes in as its own numbered migration, shown to you first.

## 2. New findings while doing this (added to the risk list)

| # | Severity | Finding |
|---|---|---|
| C10 | **Critical** | `send-push-notifications` accepts any request signed with the **public** anon key (the database trigger calls it that way). Anyone who extracts the key from the app can send a push notification **with any title and text to every parent of any school**. That makes it a phishing channel. Fix (Phase 1): the trigger passes a secret only the database knows, and the function rejects requests without it. |
| C11 | **Critical (data loss)** | Foreign keys cascade on delete. **Deleting a class deletes every student in it** (`students.class_id … ON DELETE CASCADE`), which also deletes their **payments** (`transactions.student_id … CASCADE`), scores, results and attendance. Deleting a single student also wipes their payment history. Fix (Phase 1/2, needs your approval): change to `RESTRICT` / `SET NULL` and use "archive" instead of hard delete. |
| H1 | High | `bulk_advance_financials` and one of the two `execute_end_of_year_proceedings` versions update a column (`classes.override_session`) that doesn't exist, so they fail if called. The app doesn't call them (it uses the working 7-argument version), but they're still callable. Proposal: drop both (Phase 1, with approval). |
| H2 | High | End-of-term and end-of-year debt amounts are still **computed on the phone** and sent to the server (`apply_term_rollover`, `execute_end_of_year_proceedings`). A modified client could post wrong debts. Fix: compute on the server (Phase 2). |
| M1 | Medium | `generate-quiz` uses the **Gemini free tier** (`gemini-3.5-flash-lite`). This answers question 3 from the plan. The free tier's terms allow Google to use submitted content to improve its products, and lesson-note PDFs are sent there. That's acceptable if the notes hold no student data (the code comment says none is sent), but you should know. 50 questions per quiz also raises the risk of hitting the free rate limit; the function already retries after 15 minutes. |
| M2 | Medium | `register_school` makes a new school **active immediately**. This is the Phase 3 change (Pending Review). |
| L1 | Low | 15 internal trigger functions are callable by `anon`. They do nothing when called directly (trigger functions can't run outside a trigger), but they'll be revoked in Phase 1 to clear the security warnings. |

## 3. Database speed baseline (live, cumulative since 2026-02-09)

Database: 44 MB · 942 login accounts · memory cache hit rate 100% (tables and indexes).

**Most expensive queries from the app (total time):**

| # | Query (what the app does) | Calls | Avg | Total |
|---|---|---|---|---|
| 1 | Save one exam score row (`UPDATE exam_scores`, one request per student per subject) | 101,464 | 17.0 ms | **28.7 min** |
| 2 | Finance: read transactions by student/category | 2,525 | 84.8 ms | 3.6 min |
| 3 | Alerts list with school joined | 2,531 | 82.9 ms | 3.5 min |
| 4 | Read school's current session/term | 13,335 | 15.1 ms | 3.4 min |
| 5 | Fee structures, all columns | 5,764 | 29.4 ms | 2.8 min |
| 6 | Students of a school, all columns | 5,744 | 28.9 ms | 2.8 min |
| 7 | Save affective traits (per row) | 6,075 | 23.0 ms | 2.3 min |
| 8 | Student list (named columns) | 20,157 | 6.8 ms | 2.3 min |
| 9 | Parent: students + school | 2,164 | 61.8 ms | 2.2 min |
| 10 | Fee structures, all columns (second screen) | 2,075 | 45.4 ms | 1.6 min |

(`SELECT name FROM pg_timezone_names`, 20 min total, comes from the Supabase dashboard/tooling, not the app, so it's left out.)

**Tables read by full scans instead of indexes:**

| Table | Full scans | Index scans | Rows read per full scan |
|---|---|---|---|
| transactions | 45,271 | 187 | ~713 |
| alerts | 88,637 | 81 | ~9 |
| students | 119,828 | 102,741 | ~747 |
| fee_structures | 31,226 | 1,206 | ~31 |
| attendance | 12,505 | 10,305 | ~1,943 |

The full scans are fast today because tables are small. They grow linearly with every school added. Expected Phase 8 wins: batch the score saves (#1: one request per class instead of per row), add indexes on `transactions(school_id)`, `transactions(student_id)`, `alerts(school_id)`, `students(parent_email)`, and fix the 54 policies that re-check the login on every row.

How we'll measure "after": the same query against `pg_stat_statements`, comparing average time per call (the counters aren't reset, so nothing is lost).

## 4. App size baseline: blocked

`flutter build apk --release --analyze-size` (on a clean copy of the last commit, in a temp folder) stopped with:

> Building with plugins requires symlink support. Please enable Developer Mode in your system settings.

Turning on Windows **Developer Mode** is a system security setting, so I didn't change it. Options:
1. You enable it (Settings → System → For developers → Developer Mode), then I rerun the build. **Recommended.**
2. You send me the size of the APK/AAB you last uploaded to the Play Store.

Known now: bundled assets are 260 KB (one icon); 188 packages are in `pubspec.lock`.

## 5. Things still open from Phase 0
- **Your uncommitted `material_ui` change (121 files + `pubspec.yaml`)**: untouched, still waiting for your decision.
- Pinning `material_ui: any` and `shared_preferences: any`: waits on the decision above.

## 6. Test checklist for this phase
Nothing in production changed, so there's nothing to regression-test in the app. Please check:
- [ ] Open the Supabase dashboard → Edge Functions. Spot-check that `create-staff-account` there matches `supabase/functions/create-staff-account/index.ts` in the repo.
- [ ] Look over the git diff of `supabase/functions/*` (old repo code → live code). If anything that's live surprises you, tell me.
- [ ] Skim `supabase/schema/baseline_2026-12-08.sql` sections 1–3.
- [ ] Decide on Developer Mode (section 4) and the `material_ui` change.
- [ ] Commit the Phase 0 files (`docs/`, `supabase/`) **separately** from the `material_ui` change, so each can be reverted on its own.
