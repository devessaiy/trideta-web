# Phase 1: Security lockdown, for your review (2026-12-08)

**Status: files 01–08 applied 2026-12-08. HOLD_09 (C7) waits for Phase 2.** The applied SQL is in `supabase/migrations/` (one file per fix, each with its own undo (ROLLBACK) section at the bottom); only HOLD_09 is left in `supabase/proposed/phase1/`. **None of these changed any existing row.** They change access rules, triggers and functions; 06 also adds two empty columns to `students`.

Every rule was checked against the live database and the app code, so that no screen people use today breaks.

## The files

| # | File | Fixes | Who notices |
|---|---|---|---|
| 01 ✅ applied 2026-12-08 | `migrations/20261208132247_phase1_01_roles_and_parent_leak.sql` | **C3** 9 parents treated as staff · **C4** teachers see fee payments | Those 9 parents stop seeing other families' data. Teachers no longer see payments or fee lists (no teacher screen uses them). Bursars lose attendance (no bursar screen uses it). |
| 02 ✅ applied 2026-12-08 | `migrations/20261208142428_phase1_02_storage_lockdown.sql` | **C1, C2** anyone could upload or overwrite photos and logos, and list all 2,049 student photos | Nobody, if it works: uploads still work from the same screens, and photos still display. Only signed-out strangers are blocked. |
| 03 ✅ applied 2026-12-08 | `migrations/20261208143212_phase1_03_wallet_and_student_writes.sql` | **C5** wallet balance typed in directly · **C6** bursar deletes or edits students · **H1** two broken functions | Nobody can type a wallet balance. Wallets change only through payments, fee refunds, term rollover and end of year (all as now). Bursars can't admit, delete or edit students (no bursar screen does). |
| 04 ✅ applied 2026-12-08 | `migrations/20261208143603_phase1_04_subscription_columns.sql` | **C8** school admin could self-grant free access or extend the expiry date | Nobody in normal use. Super-admin screens and Paystack keep working. |
| 05 ✅ applied 2026-12-08 | `migrations/20261208144325_phase1_05_alert_push_via_queue.sql` + edge function (retired, v7, answers 410) | **C10** anyone with the public key could push any text to all parents | Parents get the same alert notifications, delivered through the existing notification queue. Two fixes: an alert about one student reaches only that parent, and staff-only alerts (teacher_alert) no longer push to parents. |
| 06 ✅ applied 2026-12-08 | `migrations/20261208145727_phase1_06_keep_history_on_delete.sql` | **C11** deleting a class or student wiped payments and results | Deleting a student still works, but the row is kept and marked deleted: the student vanishes from every list and from the student-limit count, while receipts, scores, results and attendance stay, still linked. Deleting a class that still has students or results is refused (existing message). |
| 07 ✅ applied 2026-12-08 | `migrations/20261208150541_phase1_07_function_permissions.sql` | **L1** 21 internal functions callable without login | Nobody. |
| 08 ✅ applied 2026-12-08 | `migrations/20261208150720_phase1_08_alumni_for_end_of_year.sql` | **H3 (new)** End of Year fails for any school with graduates | End of Year with graduates starts working. |
| — | `HOLD_09_teacher_scores.sql` | **C7** teachers can write any class's scores | **On hold, not for approval now.** See below. |

### New finding H3: End of Year can't record graduates
`execute_end_of_year_proceedings` adds graduates to the `alumni` table, but that table has security switched on and no rules, so the insert is refused and **the whole End of Year is undone**. The `alumni` table is empty and no student has ever been marked "Graduating". Every school with a final-year class will hit this at the end of the 2026/2027 session. File 08 fixes it.

### Why C7 (teacher scores) is on hold
Live data: of 1,433 score rows saved by teachers, **97 rows from 6 teachers would have been refused**, including saves made this week. They're specialist teachers (Qur'an, Arabic, Azkar, Tauhid, Huruf) entering scores in classes they aren't formally assigned to. Some assignments are also typed differently from the class name ("NUSURY 2E", "NURSERY2D"). Enforcing the rule now would stop them mid-term. What's needed first: the assignment screen must link the real class, schools must add assignments for specialist teachers, and the check in the file must return 0. I'll plan that with you in Phase 2.

### C10 needs one edge-function deploy too
File 05 moves alert pushes off `send-push-notifications`. The function itself must then be replaced with the retired version now in `supabase/functions/send-push-notifications/index.ts` (it refuses every request). **Order: apply 05 first, then deploy.** Deploying first would stop alert notifications. Until the deploy, the hole stays open.

**Done 2026-12-08, in that order.** Rolled-back simulations: an admin alert queued 5/5 parents at the test school; delete queued "Alert Removed" to all 5; a one-student alert queued only that parent; a blank title fell back to "School Alert 🔔"; a teacher's alert works; a parent's insert is refused; teacher_alert queued 0; the 258-parent school queued 258 and started 2 delivery runs; the all-schools broadcast queued 667 = the expected 667 school-parent pairs. Nothing persisted. The old function now answers HTTP 410.

Known leftover for Phase 2: `fee_urgent` alerts still push to every parent of the school, as before, though the app shows them only to parents who owe. Narrowing that needs the server-side debt figure (H2).

### C9: please check two Auth settings in the dashboard
I can't read Auth settings with SQL. In Supabase → Authentication:
1. **Sign In / Providers → Email → "Confirm email" must be ON.** If it's off, someone could sign up as `08012345678@trideta.com` (the pattern used for phone-number parents, 762 accounts) and see that parent's children.
2. Tell me whether "Allow new users to sign up" is on. Parents and Google sign-in need it today, so it stays on. Confirmation (point 1) is what protects it.

## App changes in this phase (not yet committed)
- `lib/screens/admin/student_profile_screen.dart`: delete wording says receipts and results are kept. "Also remove parent login credentials?" now appears only when the parent has no other child in the school.
- `supabase/functions/manage-user-auth/index.ts`: refuses to remove a parent login while that parent still has another (not deleted) child (deployed 2026-12-08, v7). 310 of 727 parents have more than one child.
- `lib/screens/admin/school_configuration_screen.dart`: a clearer message when a class or subject can't be deleted.
- `supabase/functions/send-push-notifications/index.ts`: the retired version (deployed 2026-12-08 after file 05).

## How I'd apply it
One file at a time, in number order, with checks between:
1. Apply the file through a recorded migration (like `app_release`).
2. Re-run its checks with SQL: policies present, and a sample read or write for each role, simulated inside a transaction that is rolled back.
3. You run that file's lines from the checklist below in the app.
4. If anything is wrong, run that file's ROLLBACK and tell me.

**Backup:** the free plan has no point-in-time restore. No data is changed, so each ROLLBACK section fully undoes its file. The verified schema snapshot (`supabase/schema/baseline_2026-12-08.sql`) is the reference.

## Test checklist (in the app, after each file)
Use one real account per role at a test school, or your own school.

**After 01**
- [ ] Admin: Finance Centre, Debtors, Receipts open with data.
- [ ] Bursar: Record Payment and Fee Structure open with data. Record a small payment.
- [ ] Teacher: Attendance: take attendance for a class and save. Student roster opens.
- [ ] Parent: child's attendance, fees, results and alerts all show.

**After 02**
- [ ] Admin: admit a student with a photo. Change a student photo. Add a staff member with a photo. Change the school logo.
- [ ] Teacher: change own profile photo. Bursar: change own profile photo.
- [ ] Existing photos and logos still display everywhere.
- [ ] Logged out, a student photo link still opens in a browser.

**After 03**
- [ ] Bursar: record a normal payment, an arrears payment and an overpayment. The receipt and wallet amounts are right.
- [ ] Admin: edit a student's details and save. Delete a fee with refund. The wallets are credited.
- [ ] Admin: End of Term runs (on a test school, or when due).

**After 04**
- [ ] Super admin: grant or revoke free access, record a manual payment. Both work.
- [ ] Admin: edit School Profile and save. It works.

**After 05 (+ deploy)**
- [ ] Admin: post an alert. Parents get a push within about a minute. Delete it. Parents get "Alert Removed".

**After 06**
- [ ] Admin: delete a test student who has payments. It succeeds, and the student is gone from Student Management, class lists and the parent app. Receipt History and Finance totals still include their payments.
- [ ] Admin: delete an empty test class. It works.
- [ ] Admin: open delete on a student who has a sibling. The "remove parent login" box is not shown. On an only child, it is.

**After 07, 08**
- [ ] Everything above still works. End of Year with a graduating class completes (test school, or at session end).
