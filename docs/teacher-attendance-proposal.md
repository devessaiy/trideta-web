# Teacher attendance with QR check-in: proposal (2026-12-08)

**Status: proposal only. Nothing is built and the database is unchanged.** Building it needs new tables, so the SQL comes to you for approval first.

## What we're protecting against
1. A teacher checking in from home, using a photo of the QR that a colleague sent on WhatsApp.
2. One teacher checking in for another by using the colleague's login on their own phone.
3. Phone time being changed to look early.
4. Records being edited afterwards.

## Core idea: the teacher never scans something that stays valid
A printed school QR on the wall can be photographed once and used from home forever. So the main check-in uses **a code that changes every 20 seconds**, generated and verified by the database. A forwarded photo is dead before anyone can use it.

## Three ways to check in (the school picks what its resources allow)

| Mode | What the school needs | How it works | Abuse protection |
|---|---|---|---|
| **A · Gate scan** | One phone with the admin, bursar or a trusted gatekeeper | The gatekeeper scans the teacher's **staff ID card** QR at arrival and departure | Strong: a trusted person is physically there. The card's QR is a random staff code, not the name, so it can't be guessed or typed. |
| **B · Check-in screen** (recommended default) | Any spare phone, tablet or laptop left in the staff room or at the gate, logged in as "Check-in screen" | The screen shows a QR that **changes every 20 s**. The teacher scans it with the Trideta app on **their own phone**. | Strong: a forwarded photo expires. The teacher's phone is bound to their account (below). |
| **C · Self check-in** (no spare device) | Nothing extra | The teacher taps Check in in the app | Weak, so every record is **flagged for the admin** unless location matches (below). Only for schools with nothing else. |

**Protections in every mode:**
- **Server time only.** The time comes from the database, never the phone.
- **School days only.** No check-in on the school's off days or during a holiday, enforced in the database (today the student register checks this only in the app).
- **One phone per teacher.** The first phone a teacher checks in with is bound to their account. A new phone needs the admin to approve it. This stops "log in as my colleague on my phone".
- **Optional location check.** The admin marks the school's location once. A check-in more than ~200 m away is **flagged, not refused**, because GPS can be faked and is sometimes wrong indoors.
- **No silent edits.** Teachers can't edit their own records. An admin correction needs a reason, and the original stays visible.

## Period (lesson) attendance
This needs something Trideta doesn't have yet: **a timetable** (class, subject, teacher, day, start and end time). With it:
- Each classroom gets a printed **classroom QR**. At the start of a lesson, the teacher scans it.
- The database accepts the scan only if all of these hold:
    - it falls inside that lesson's time window (±10 minutes);
    - the teacher is the one timetabled for it;
    - they checked in to school that day;
    - it comes from their bound phone.
- Anything odd is flagged for the admin, for example two classrooms at once, or a scan without a school check-in that day.

Honest limit: a printed classroom QR can still be photographed. The time window, the timetable match and the daily check-in make misuse hard and visible, but not impossible. A school that wants more can turn on **class captain confirmation**: the captain's tap on the class phone (if the school has one) confirms the teacher is in the room.

## What the admin sees
- **Today's staff register:** present, late (after the school's start time), absent, left early, flagged.
- **Per teacher, per month:** days present, average arrival time, lessons taught vs. timetabled.
- **Flagged scans**, to review and accept or reject.

## What gets built (once you approve)
1. **Database:** these new tables, with no change to existing data.
    - `staff_attendance` (one row per teacher per school day: check-in, check-out, method, flags);
    - `staff_devices` (bound phones);
    - a per-school secret for the rotating code;
    - later, `timetable_slots` and `lesson_checkins`.
2. **Functions:** `checkin_code()` gives the screen its current code. `staff_check_in` / `staff_check_out` verify the code, the phone, the day and the time.
3. **App:** the Check-in screen mode, the teacher scan button, the admin register and reports, and staff ID cards. The three card designs get a "STAFF" version whose QR holds the staff code.

## Decisions needed
1. Build modes A and B first, and C as a flagged fallback?
2. Free for all schools, or Premium?
3. Lesson attendance needs the timetable, which is a project of its own. Should it come after daily check-in?
