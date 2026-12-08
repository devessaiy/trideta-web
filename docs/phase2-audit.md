# Phase 2: Finance and Results audit (2026-12-08)

**Status: all Finance and Results fixes applied to live on 2026-12-08 (files `supabase/migrations/20261208*_phase2_0[1-7]_*.sql`), each simulated against live data and rolled back first.** P2 and P3 (premium designs) are still to build. The original audit text follows. Every number below comes from read-only queries against the live database or from reading the app code. Fixes follow the same rule as Phase 1: SQL shown first, one approval per file, simulations rolled back.

Covered so far: payment recording, overpayment credit, fee deletion, End of Term rollover, End of Year, the debtors/fee-reminder logic, score entry, grading, broadsheet positions and report cards.
Not yet covered (part 2): receipt numbering and the receipt layout (screen 39), Session Archive export, the parent finance screens, then Staff, Students, Alerts and Settings.

## The root cause behind most finance bugs
"What does this student owe?" is calculated in **8 different places** in the app, each slightly differently:

| Where | "All Terms" fees | Class match | Payment match |
|---|---|---|---|
| Student profile and receipts (`utils/student_finance.dart`) | 1st Term only | class id, then name | fee link, else name and term |
| Record Payment | 1st Term only | class id, then name | fee link, else name and term |
| Debtors list | 1st Term only | class id, then name | fee link, or any payment this term |
| **End of Term (moves money)** | 1st Term only | class id, then name | name or fee link, **this term's stamp only** |
| **End of Year (moves money)** | ignored (3rd Term only) | class id **OR** name | name or fee link, 3rd Term stamp |
| Finance Centre | **every term** | class id, then name | any payment this term |
| Fee reminder (Alerts) | **every term** | **name only** | **any payment, arrears included** |
| Session Archive | per chosen term | (not yet read) | |

The two that actually move money (End of Term, End of Year) work out the debts **in the app** and send the amounts to the database, which applies them without checking. Wallet changes from rollover and End of Year are **not recorded anywhere**, so a wrong debit can't be traced or reversed later. (Only a one-off November correction batch was logged.)

**Recommended fix (one change that removes most bugs below):** a single database function that works out a student's fees, payments and balance for a term. End of Term, End of Year, the debtors list, the fee reminder and the student profile all call it. Plus a `wallet_ledger` table, written automatically by the database on every wallet change, with the reason (payment, rollover, end of year, refund). Both are new and change no existing row.

## Findings, most severe first

### Finance

**F1 · Critical · Withdrawn, Graduated and Expelled students keep being charged.** ✅ Fixed 2026-12-08 (`migrations/20261208154218_phase2_01_stop_charging_exited_students.sql`, together with F8).
Student Management changes the class name to "Withdrawn" but keeps the class link (`class_id`). End of Term matches fees by class link, so the student is charged every term. End of Year also promotes them back into the next class, which overwrites "Withdrawn" and puts them back in every list. The same students also appear in the broadsheet, get a position, and count as debtors.
*Live:* 1 withdrawn student (wallet −12,000) still matches 2 fees, and will be charged **12,000 more** at the end of this 1st Term.
*Fix:* clear the class link when a student exits. Make End of Term and End of Year skip students who aren't in a class. Correcting this one student's wallet is a data change, so it needs your approval.

**F2 · High · Fee reminders go to every parent, and the debtor count is wrong.** ✅ Fixed (file 04: the push goes only to parents of students who owe).
"Send fee reminder" works out a list of debtors and then ignores it: it posts one school-wide alert, so every parent gets a push saying they owe, including parents who have paid. The app then hides the alert from non-debtors, but the push has already arrived. The debtor calculation is also off: it counts "All Terms" fees again in 2nd and 3rd Term, matches classes by name only, and treats arrears payments as fee payments.
*Fix:* post the reminder per debtor (the alert-push change from Phase 1 already sends a one-student alert only to that parent), using the single balance function.

**F3 · High · Deleting a fee destroys its receipts.** ✅ Fixed (file 06: payments are kept, marked voided, hidden from screens and totals).
`delete_fee` permanently deletes every payment on that fee. Only a one-line summary is kept (count and total), so the parents' receipts are gone. This goes against "keep receipts for records".
*Fix:* mark the payments as voided instead of deleting them, and show them as "voided" in Receipt History.

**F4 · High · Deleting a fee after its term has closed leaves the debt behind.** ✅ Fixed (file 06: a fee from a closed term can't be deleted; the message says to contact support).
Once End of Term has moved a fee's unpaid balance into the wallets, deleting that fee doesn't remove that debt. With "refund", the payments are credited back, but the debt stays. Parents keep owing for a fee that no longer exists.
*Fix:* refuse to delete a fee whose term has already been closed (offer "void future charges" instead). With the wallet ledger, a fee-specific reversal becomes possible.

**F5 · High · The rollover and End of Year trust amounts sent by the app.** ✅ Fixed (file 03: the database works out the amounts; the ledger records each one).
`apply_term_rollover` and `execute_end_of_year_proceedings` subtract whatever amounts they're given. An admin's phone with old data, or a modified request, can charge students the wrong amounts. Nothing records what was charged.
*Fix:* work out the amounts in the database (the single balance function), and record each one in the wallet ledger.

**F6 · Medium · Finance Centre over-states what's expected in 2nd and 3rd Term.** ✅ Fixed (Finance Centre).
It counts "All Terms" fees in every term, although they're charged once, in 1st Term. Its "expected" and "outstanding" totals for 2nd and 3rd Term are therefore too high.

**F7 · Medium (latent) · End of Year can charge a fee to every class.** ✅ Fixed (file 03: one class rule everywhere).
If a 3rd Term fee has no class list, End of Year applies it to all classes, because of the "class id OR name" rule and a missing list counting as "all". No live fee triggers this today (the 9 fees without class links are all "All Terms"), and the current fee screen always saves the links. It fails safe only by luck.

**F8 · Medium · A payment can be counted twice.** ✅ Fixed 2026-12-08, with F1.
`record_payment` accepts a payment that is both marked "arrears" and linked to a fee. It would then both credit the wallet and count against the fee. The app never sends this combination, but the database allows it.
*Fix:* the database refuses it.

**F9 · Low · Admins can delete payment and score records directly.** ✅ Fixed (file 06: payments only by the Trideta team; scores only while empty). (Found in Phase 1.) Only the super admin should be able to delete these; normal deletion goes through `delete_fee`.

### Results

**R1 · Critical · Report cards can contradict themselves.** ✅ Fixed (file 05: publishing locks the class-term; 43 past class-terms locked).
A report card shows each subject's score from the live scores, but the total, average and position come from the last time the admin pressed "Compute and Publish". Scores can be changed after publishing, and nothing marks the results as out of date.
*Live:* scores changed after publishing for **326 student-terms (2,060 score rows)**. **70 published totals** no longer equal the sum of the subject scores.
*Fix (your choice, see D2):* lock a term's scores once results are published, or mark that class's results "needs re-publishing" whenever a score changes (shown on the broadsheet and blocking report-card printing until re-published).

**R2 · High · Positions use the total, averages use only the subjects taken.** ✅ Fixed (file 05: ranked by average).
A student missing one subject gets a lower total, and so a lower position, even with a higher average.
*Live:* 17 of 72 class-terms have students with different numbers of subjects. **95 students** would get a different position if ranked by average.
*Decision needed (D1):* rank by total or by average?

**R3 · High · Results can be published from old scores on a slow network.** ✅ Fixed (file 05: the database publishes from its own scores).
The broadsheet loads scores with a 6-second limit. If that fails, it silently uses the copy saved on the phone, and "Compute and Publish" then saves positions from that old copy, with no warning.
*Fix:* "Compute and Publish" always reads fresh scores and refuses if it can't, with a clear message.

**R4 · High · The database accepts any score.** ✅ Fixed (file 05: limits come from the school's result method).
There's no server check that scores are 0–100, or that each part is within its maximum (attendance, assignment, mid-term, exam). The app checks, but the public connection doesn't.
*Live:* 0 rows out of range today.
*Fix:* add database checks (they validate against current data first, so nothing is changed).

**R5 · Medium · Past terms are never locked.** ✅ Fixed with R1. Teachers and admins can still change scores for any past term, including terms whose report cards have gone out. This is tied to R1.

**R6 · Low · 10 old score rows carry an outdated grade** Left as is (owner rule: no rewriting of old records). (for example "A" for 70–74 under an earlier scale). Grades are worked out in one place today (A ≥ 75, B ≥ 65, C ≥ 50, D ≥ 40, E ≥ 35). Recomputing those 10 rows would be a data change for your approval.

**R7 · Low · The broadsheet lets a principal press Compute, but the database only lets an admin save.** ✅ Fixed (only an admin sees Compute). No principal accounts exist today, so nobody is affected.

## Decisions (owner, 2026-12-08)
- **D1 (R2): positions are ranked by average.**
- **D2 (R1): publishing locks the class's results for that term.** After an admin publishes, nobody can add, change or delete that term's scores or affective-domain ratings for that class: not the admin, not teachers. (Server-side fixes by the Trideta team, through the SQL editor, stay possible for genuine errors.)
- **D3 (F1): withdrawn students are never charged after they leave.** Any debt charged after the withdrawal is cleared. Debt from before the withdrawal stays until it is paid.

## Premium features to add (owner request, 2026-12-08)
For the Premium and Enterprise plans (`tier_3`, `tier_4`):
- **P1 · Result calculation methods.** A school chooses how a subject's total is built. The current method (attendance + assignment + mid-term + exam) stays the default. Add **1st CA + 2nd CA + Exam**, with the maximum marks per part set by the school. Positions, grades, the broadsheet and report cards all follow the chosen method. This shapes R4: score limits must come from the school's method, not be fixed.
- **P2 · Report sheet designs.** Several report-card layouts; the school picks one per class.
- **P3 · ID card designs.** Several ID card layouts to choose from.

Tier gating is done in the database (a feature flag per tier), not only in the app, so a lower tier can't switch it on through the public connection. P1 belongs with the Results fixes in this phase. P2 and P3 are new features, built after the correctness fixes, in the visual style of the Phase 9 redesign.

## Proposed fix order (each its own approval)
1. F1 exit fix, and F8 refusal. Small, stops new wrong charges this term.
2. The wallet ledger. Recording only; changes nothing. ✅ Applied 2026-12-08 (`migrations/20261208155112_phase2_02_wallet_ledger.sql`): every wallet change now writes a line with its reason; 434 opening lines; ledger total equals wallet total.
3. The single balance function, then End of Term, End of Year, debtors, reminders and Finance Centre switched to it (F2, F5, F6, F7).
4. R3 and R4. Fresh-only publishing, and score range checks.
5. R1 and R5: the publish lock (D2). R2: rank by average (D1).
6. F3 and F4, fee voiding. F9, record deletes for super admin only.
7. P1, result calculation methods (Premium).
8. Part 2 of the audit.
9. P2 and P3, report sheet and ID card designs (Premium).

## Done since (2026-12-08)
- **6 · F3, F4, F9** (`20261208171500_phase2_06_keep_receipts_and_restrict_deletes.sql`). New columns `fee_structures.deleted_at/deleted_by` and `transactions.voided_at/voided_by/void_reason`. Deleting a fee hides it and voids its payments; nothing is destroyed. A fee whose term has closed can't be deleted (`FEE_TERM_CLOSED`). Payments can be deleted only by the Trideta team; scores only while empty (the subject clean-up in School Configuration still works). The Trideta team can still really delete a fee from the SQL editor with `set trideta.hard_delete = 'on'`. *Simulated:* deleting a fee with 90 payments refunded exactly the expected 809,701 and kept all 90 rows, voided. A closed-term fee was refused both ways. Another school's balances were unchanged.
- **7 · P1, result methods (Premium).** System Configuration → calculator icon → Result Method. Standard, or 1st CA + 2nd CA + Exam with editable names and marks. The change is offered only to a Premium/Enterprise admin, and only before any score of the current term is entered. The database enforces the plan (`PREMIUM_REQUIRED`). Report cards show CA total + Exam, so they fit both methods.

## Audit part 2 (2026-12-08)
**G1 · Medium · Receipt numbers could repeat.** ✅ Fixed (`20261208180000_phase2_07_unique_receipt_numbers.sql`). The app uses the last 8 digits of the clock, which repeat every ~28 hours, and nothing stopped a repeat. A repeated or blank number now gets a suffix in the database, with a unique index per school. Live: 0 repeats among 1,383 payments, so no row changed.

**G2 · High · Session Archive CSV was wrong for past terms.** ✅ Fixed (app). It used today's wallet as "past arrears" for any term, so a past term's debt was counted twice. It also counted "All Terms" fees in every term and matched payments its own way. It now uses the database balance rule. The columns are Expected, Paid and Unpaid for the chosen term, Wallet today, and Total owed now (current term only). Cells are escaped, so a name can't run as a spreadsheet formula. *Still open:* it lists the students **now** in the class, so for an earlier session it shows today's class, not that year's.

**G3 · Medium · "Dashboard + SMS" sent no SMS.** ✅ Fixed (app). It waited 2 seconds and did the same as "Dashboard Only". There is no SMS service (zero budget), so the dialog now offers "Send Reminder" (in-app alert and phone push) or Cancel.

**G4 · Medium · The "clear fees to unlock the report sheet" rule is only in the app.** ✅ Fixed (database + app, 2026-12-08). A restrictive read rule on `exam_scores`, `term_results` and `affective_traits` now hides a ward's results from the parent while `student_term_balances` shows anything owed for the school's current term (past arrears included). School staff and Trideta are not affected. `my_child_results_access` tells the parent app whether results are open and how much is owed; `class_ranked_count` gives "position x of N" without showing the rest of the class. Once paid, the parent screen lists a report sheet for every term with results, drawn in the design the school currently uses for that class. Simulated before applying: an owing parent saw nothing and could not probe another child; a clear parent, admins and teachers saw everything; an admin read of 8,154 rows took 6 ms. *Note:* parents on older app versions see an empty grades list (no explanation) while fees are owed, until they update.

**Checked, no problem found:** receipt screens and parent finance screens (they all use the shared calculator, aligned with the database in fix 3); profile privileges (nobody can change their own role, school or suspension; admins only manage profiles in their own school); student writes need admin or principal plus an active subscription.

**Leftover code warnings (no effect on users):** unused `_doesItApply` helpers in 5 screens and a few unused fields, all left over from the switch to the shared calculator.

## P2 · Report sheet designs (2026-12-08)
Report Cards → palette icon (admin). Six designs: **Classic** (free, the original look) and five Premium ones: **Modern**, **Royal**, **Score Breakdown**, **Bright** and **Minimal**. The admin picks one for the whole school or for a single class. The choice is stored in the existing `schools.report_designs` column (`{"default": "...", "<class id>": "..."}`), which the database already restricts to Premium/Enterprise, so no database change was needed. If a school drops to a lower plan, its sheets fall back to Classic.
- Score Breakdown shows each part of the school's result method (e.g. 1st CA, 2nd CA, Exam), the total out of the maximum, and the grading key.
- "Position x of N" now counts the students ranked in that class and term, instead of everyone currently in the class (which was wrong for past terms).
- Fonts are downloaded once per app run instead of once per student, so bulk class downloads are faster.
- Tests: `test/report_designs_test.dart` builds every design with 18 subjects, an empty sheet, and both result methods, and checks that 18 subjects fit on one A4 page. Previews: `docs/report-design-previews/`.
