# My Life OS — Master Plan

Owner: Nazrul (নজরুল). Started 2026-11-17; this plan written 2026-12-20.

## Vision

One app to track everything in daily life: money in and out, remittances
sent home, savings, daily tasks and planning, and long-term goals.
Offline-first: the phone is the source of truth, no account needed.

## Where it stands (2026-12-20, commit 143e1fb)

- Flutter + Riverpod + go_router + sqflite (SQLite), database schema v4
- Finance built: accounts, transactions (income/expense/transfer),
  categories, monthly budgets, savings goals + allocations, reports,
  finance dashboard, savings reminders (local notifications)
- Dashboard tab is a status screen; Planner tab was "Coming Soon"
  until the Planner batch below (2026-12-20, schema v6)
- 15 test files; money stored as integer minor units (dirhams)

## Stages

Work one stage at a time. A stage is done when it is tested on the phone
with real use, not just when the code compiles. Push only with the
owner's approval.

### Stage 1 — Foundation + backup (chosen 2026-12-20)

- [x] Backup export: all user-data tables to one JSON file
      (`app_settings`, `accounts`, `categories`, `transactions`,
      `budgets`, `savings_goals`, `savings_allocations`), with app name,
      backup format version, export time, and database schema version.
      `schema_migrations` is excluded on purpose (it describes the app,
      not the person's data).
- [x] Restore: pick a backup file from the backup folder, confirm, and
      replace all data in ONE transaction. Table/column names are
      checked against an allowlist, nothing from the file is run as SQL,
      backups from a newer schema are refused, ids are preserved, and
      `PRAGMA foreign_key_check` must pass before commit.
- [x] Settings > Backup screen: export button, backup folder path,
      list of backup files, restore with confirmation.
- [x] Unit tests for backup encode/decode/validation.
- [x] Real README + this plan.
- [ ] Owner tests export + restore on the phone (checklist below).
- [ ] Decide: delete the stray root file `5.0.0` (it is old
      `flutter pub get` console output saved by accident; harmless).

Follow-ups noted, not in this stage: share-sheet export and a file
picker for restore (built 2026-12-21, see Backup share + import
below), app lock / PIN (built 2026-12-21).

**Rule for every future migration:** when a new user-data table is
added, add it to `BackupFile.tablesInRestoreOrder` and
`BackupFile.allowedColumns` in the same change, or backups will
silently miss it.

### Stage 2 — Finance in real use + remittances

1. Use Finance daily with real data; fix what is slow or confusing.
2. ~~Recurring transactions (salary, rent)~~ — built 2026-12-21
   (schema v8, ask-first; see the Recurring section below).
3. **Remittance module** — built 2026-12-20 (schema v5), linked to
   Finance so the QAR leaving an account is one transaction, not
   double entry:
   - receiver (with suggestions from past receivers), amount sent
     (QAR minor units), fee, source account
   - exchange rate stored as whole micro-units (BDT per QAR x
     1,000,000; never a decimal, so it is exact like money)
   - amount received at home (BDT minor units), auto-calculated
     sent x rate (rounded half up) but overridable with the real amount
   - method (bank / mobile banking / exchange house / cash / other),
     status (sent / received), sent and received dates, reference, note
   - creating one also creates ONE expense transaction (sent + fee,
     category "Remittance", created/unarchived automatically); editing
     updates it, deleting deletes it, all in one DB transaction. The
     linked expense cannot be edited/deleted from Transactions — only
     from Remittances — so the record and balance never disagree.
   - deleting an account also deletes its remittances; deleting a
     category also deletes remittances whose expense is in it (for the
     Remittance category, all of them). Counts are shown in the
     confirmation dialog first, like other cascades.
   - summary header: this month / this year sent (QAR, fees excluded),
     total received at home (BDT). Per-receiver and average-rate
     reports are still open if real use wants them.
   - `remittances` is in the backup allowlist; older backups without
     the table restore with it empty.
4. Month-end summary that is easy to read at a glance.

### Stage 3 — Planner

Built 2026-12-20 (schema v6, `tasks` table):

- [x] Tasks: add / edit / delete (confirmation first, like Finance),
      done checkbox, due date + time (both optional; no date =
      "someday"), priority (low / normal / high), note.
- [x] Planner tab groups tasks Overdue / Today / Upcoming / No date /
      Done; overdue is by date, so a task due today stays in Today
      all day. Quick-add at the top adds a task for today in one tap.
- [x] Reminders: at the time / 15 min / 1 hour / 1 day before, only
      with a due date AND time (the table refuses a reminder without
      both). Notification ids 920000-920099 (savings use 910000-910029);
      every sync cancels the whole range and schedules the nearest
      100 future reminders, so edits, done-toggles, deletes and backup
      restores never leave a stale reminder. Permission is asked when
      saving a task with a reminder, never on app open. Own Android
      channel "Task reminders".
- [x] Home dashboard "Today" card: overdue + due-today count and the
      next few tasks; tapping opens the Planner tab.
- [x] `tasks` is in the backup allowlist; older backups without the
      table restore with it empty.
- [ ] Owner tests Planner on the phone (merged checklist below).
- [ ] Projects/goals with steps, if real use wants them.
- [x] Home dashboard redesign (2026-12-20, owner asked for the main
      data visualized): greeting + date, total balance hero per
      currency with account breakdown (currencies never mixed,
      archived accounts excluded), quick actions (Expense / Income /
      Task / Remittance / Backup), Today tasks card, this month
      income vs expense proportional bars + net saved + 6-month
      paired bar chart, spending by category bars, budget progress
      bars and savings goal rings (only when they exist),
      remittance-this-month card, recent transactions. All numbers
      are real data from the existing providers via pure aggregation
      in `lib/features/dashboard/domain/dashboard_stats.dart`
      (transfers and future dates excluded, a remittance counts once
      through its linked expense). No new dependencies; bars/rings
      are hand-rolled widgets/CustomPaint, light + dark theme.
      The old database status card is gone from Home.

### Stage 4 — Later, only if needed

- ~~App lock / PIN~~ — built 2026-12-21 (owner chose PIN +
  fingerprint): Settings > App lock, OFF by default, he enables it
  himself and sets a 4-6 digit PIN (weak PINs refused, entered
  twice, backup warning first). PIN stored only as a salted iterated
  hash (PBKDF2-HMAC-SHA256) in flutter_secure_storage — never in the
  database/backup, restore never changes lock state. Fingerprint via
  local_auth (biometricOnly, PIN pad fallback; hidden when no
  hardware/enrolment). Auto-lock immediately / 1 min / 5 min;
  wrong-PIN wait after 5 tries (30s growing to 10 min), persisted
  across restarts. Privacy cover on pause instead of FLAG_SECURE
  (keeps his own screenshots working). Loading fails open so a bug
  can never trap him. Forgotten PIN + dead fingerprint = clear app
  data + restore backup (warned in UI and README).
- Cloud backup/sync (keep offline-first; backup file to Drive/Supabase)
- Health / habit tracking
- Notes and documents
- Play Store release (signing, privacy policy)

## Decisions already made

- Offline-first, local SQLite; no server account for now.
- Money as integer minor units; balances and "spent"/"saved" amounts are
  always calculated from transactions/allocations, never stored.
- Database changes only as new numbered migrations; old migrations are
  never edited. The app refuses to open a newer database.
- Backup is a readable JSON file the owner controls; restore replaces
  everything and is all-or-nothing.
- Delete is allowed everywhere in Finance (owner decision 2026-12-20),
  including real data, so test data can be cleaned up. Deleting an
  account, category or savings goal also deletes its linked rows
  (transactions / budgets / allocations) in ONE transaction, and the
  confirmation dialog shows those counts first and suggests a backup.
  Archiving only hides: archived accounts, categories and goals stay
  visible in an "Archived" section with Unarchive and Delete.
- The repository is public (2026-12-20): never commit personal data,
  passwords, keys, or backup files.

## Stage 1 phone test checklist

Report as "1 ok, 2 ok, ...":

1. App opens, existing finance data still there.
2. Settings > Backup opens; backup folder path is shown.
3. "Export backup now" succeeds and the new file appears in the list.
4. The file is visible in the phone's file manager at the shown path.
5. Add a small test expense, then Restore the backup and confirm:
   the test expense is gone, everything else is as it was at export.
6. Restore again but tap Cancel: nothing changes.

## Delete + archived visibility phone test checklist

Report as "1 ok, 2 ok, ...":

1. Archive a test account: it appears under "Archived accounts" on the
   Accounts screen; Unarchive brings it back.
2. Delete that account from Edit account: the dialog shows how many
   transactions/savings records will also be deleted; after Delete the
   account and those transactions are gone and balances updated.
3. Categories: archive a test category, find it under "Archived
   categories", unarchive it; then delete it and check the dialog
   counts (transactions + budgets) before confirming.
4. Savings: archive a test goal, find it under "Archived goals",
   unarchive it; delete one history record on the goal screen; then
   delete the goal and check the record count in the dialog.
5. Cancel on any delete dialog: nothing changes.
6. Export a backup, delete a test item, restore the backup: the item
   is back.

## Remittance phone test checklist

Report as "1 ok, 2 ok, ...":

1. Finance > Remittance opens; summary shows this month / this year
   sent and total received at home.
2. Add a test remittance (sent QAR 100, fee QAR 15, rate 30.25):
   received auto-fills BDT 3,025.00; save; the source account balance
   drops by QAR 115 and Transactions shows one "Remittance" expense.
3. Mark it received from the list menu; status and date update.
4. Edit the amount sent; the expense transaction and balance follow.
5. Try editing/deleting that expense in Transactions: it refuses and
   points to Finance > Remittances.
6. Delete the remittance: dialog says the expense goes too; balance
   returns to before.
7. Export a backup, add a test remittance, restore: remittance gone;
   export again after adding one, delete it, restore: it is back.

## Merged phone test checklist (backup + delete + remittance + planner + dashboard)

One `git pull`, one sitting. Report as "1 ok, 2 ok, ...":

1. App opens, existing finance data still there (database upgrades
   quietly to v6; Planner tab no longer says Coming Soon).
2. Settings > Backup > Export succeeds; file visible in file manager.
3. Archive a test account: find it under "Archived accounts",
   unarchive; delete it and check the dialog counts.
4. Finance > Remittance: add test remittance (sent QAR 100, fee 15,
   rate 30.25): received auto-fills BDT 3,025.00, balance drops
   QAR 115, Transactions shows one "Remittance" expense.
5. Mark it received; edit amount sent; expense + balance follow.
   Editing/deleting that expense in Transactions is refused.
6. Delete the remittance: dialog says the expense goes too; balance
   returns to before.
7. Planner: quick-add a task for today; it appears under Today and on
   the home dashboard "Today" card. Tick it done; it moves to Done.
   Untick it; it comes back.
8. Add a task for tomorrow 5:00 AM, priority High, reminder 1 hour
   before: it appears under Upcoming with a red flag; allow
   notifications if asked. (Reminder should appear at 4:00 AM.)
9. Add a task with yesterday's date: it appears under Overdue in red,
   and the dashboard card counts it as overdue.
10. Delete a test task (menu or edit screen): confirmation first,
    Cancel changes nothing, Delete removes it.
11. Export a backup, delete a test task and a test remittance,
    restore: both are back. Restore again and Cancel: nothing
    changes.
12. Home dashboard: greeting + today's date on top; total balance
    matches Finance; account rows under it add up to the total.
13. This month card: income/expense bars and net match Finance >
    Reports for this month; the 6-month chart shows green/red bars
    with this month highlighted. Spending by category bars add up
    to this month's expenses.
14. Quick actions open the right forms (Expense, Income, Task,
    Remittance, Backup); after saving, Home numbers update when you
    come back. Pull down to refresh also works.
15. If you have budgets/savings goals, their bars/rings show on
    Home (over-budget in red); remittance card shows this month's
    sent QAR / received BDT; recent transactions match the
    Transactions list. Check dark mode too if you use it.

## Audit 2026-12-20 (evening check additions)

Full audit + security + polish pass: see `docs/AUDIT_2026-12-20.md`.
Headline fix: scheduled reminders could never show (missing Android
notification receivers) — fixed, needs the phone test below. Backup
restore now refuses damaged/poisoned files, shows a preview, and
saves a safety backup first. Decisions waiting for the owner: backup
encryption, Android Auto Backup, app lock, release signing/app id,
personal examples in the public repo, deleting stray file `5.0.0`
and dead code (`coming_soon_screen.dart`, `status_card.dart`).

Add to the evening checklist above:

16. Reminder delivery: add a task due in 3 minutes with reminder
    "at the time", close the app fully, wait: the notification
    appears. If you can, restart the phone and check a later
    reminder still appears.
17. Backup screen shows the "keep the backup file private" warning;
    tapping Restore first shows the export date and record count,
    and after a restore a new safety backup file exists in the list.
18. Cards look the same on Home, Planner, Remittance and Reports;
    delete confirmation buttons are red; check dark mode and the
    largest font size once (long names should not break rows).

## Work module (2026-12-21, schema v7) — phone test additions

Owner approved Work (duty + extra work) before recurring
income/expense. Built locally, not pushed yet at time of writing;
242 tests pass, analyze 0 errors. Design notes:

- `work_entries` (duty/extra, minutes not decimals, promised amount
  nullable = not known, received total kept equal to the sum of
  receipts) + `work_receipts` (one row per payment received, so a
  job can be paid in parts). One duty entry per date (partial
  unique index + friendly guard). Friday is shown as the weekly
  holiday on the Today card; extra work can still be recorded.
- A receipt with an account posts ONE income transaction (category
  "Work income", auto-created/unarchived), changed atomically with
  the receipt; that income cannot be edited/deleted from
  Transactions (guard points to Work). Account/category delete
  removes linked receipts with counts shown and recalculates owed.
- Rates (daily/overtime) are UNKNOWN and never hard-coded or
  assumed; optional rate settings were skipped to keep this batch
  simple. Money totals only come from entered amounts.
- Work opens from the Home dashboard Work card and the Finance
  shortcut row (tab bar stays at four). Included in backup;
  older backups restore with work empty; restore cross-checks
  receipt income and received totals.

Add to the checklist after item 18, BEFORE the app lock items:

19. Home dashboard Work card and Finance > Work open the Work
    screen. Today card: on a duty day tap "Basic duty done", set
    overtime with + / - (half hours), Undo removes it; on Friday
    it shows the weekly holiday. Month card counts duty days,
    hours, overtime and extra jobs.
20. Add extra work (person, work, promised QAR 770, received now
    QAR 600 into an account): entry shows owed QAR 170, account
    balance rises by QAR 600, Transactions shows one "Work income"
    income; editing/deleting that income in Transactions is
    refused and points to Work. Month card "Who still owes" lists
    the person with QAR 170.
21. Receive the remaining QAR 170 from the entry menu (try QAR 200
    first: must refuse as more than owed). Entry shows fully paid.
    Edit the entry and try lowering promised below received: must
    refuse. Add duty for a date that already has duty: must refuse
    with "already recorded".
22. Delete a test payment from the entry form: income and balance
    go back, owed returns. Export a backup, delete the test work
    entry, restore: entry and payments are back.

## Recurring ask-first (2026-12-21, schema v8) — phone test additions

Owner chose option 1 on 2026-12-21: the app asks first, he confirms,
then it posts. Built locally, not pushed yet at time of writing;
268 tests pass, analyze 0 errors/warnings (64 info, the usual
material-import notices). Design around his real life:

- `recurring_rules` + `recurring_occurrences` (one row per rule per
  month, UNIQUE(rule_id, period); confirmed links exactly one
  transaction, UNIQUE). Salary shape: amount NULL (varies) and day
  NULL (may arrive on the 1st, 10th or after the 25th) — the app
  asks "Salary expected this month — received?" and he enters the
  real amount/date/account; nothing auto-posts, nothing is assumed.
  Rent shape: fixed amount, day 10, remind 3 days before; short
  months clamp (day 31 -> Feb 28/29). On app open/dashboard the
  current month's pending occurrence is created idempotently;
  missed months are never back-filled, a still-pending past month
  stays visible as overdue until confirmed/skipped. Skip this
  month (undoable), Remind later (snooze 3 days), pause/resume,
  delete rule keeps confirmed transactions. A confirmed recurring
  transaction cannot be edited/deleted from Transactions (guard
  points to Recurring, where Undo confirmation removes it and the
  month asks again). Account/category delete counts recurring
  rules in the dialog and cascades; a confirmed month whose
  transaction is cascade-deleted becomes skipped so it never
  re-asks/re-posts.
- Phone reminder only for fixed-day rules (rent): 9 AM,
  remind-days before the due date, next month planned ahead so it
  arrives even if the app was not opened in the new month; id
  range 930000-930049, own channel, body has no amount and
  notifications are private on the lock screen. Flexible salary
  gets no phone reminder (no honest date) — dashboard/Recurring ask.
- Food: budgets are per month (existing "copy last month" kept, no
  duplicate system). The Recurring screen and home card surface
  this month's Food spent vs budget; one-tap "Repeat last month"
  or "Set Food budget" (Food preselected); last month's final
  spent-vs-budget total is shown.
- Backup allowlist includes both tables; older backups restore
  with recurring empty; poisoned rows refused; restore
  cross-checks rule category kind and confirmed month transaction
  type against the rule kind.

Add to the checklist after item 22, BEFORE the app lock items
(app lock becomes items 27-29 and stays LAST; the merged list is
now 29 items):

23. Home dashboard Recurring card and Finance > Recurring open the
    Recurring screen (Finance shortcuts are now two rows). Add
    recurring > "Salary (varies)" preset: amount/day vary, pick
    account + Salary category, save. "Salary expected this month —
    received?" appears at the top and on the home card (badge 1);
    no income has posted yet (balance unchanged). Close and reopen
    the app: still asked only once, not duplicated.
24. Tap "Yes, received": amount box is empty (varies), date is
    today; enter a test amount and a past date (for example the
    27th), pick the account, confirm. Balance rises by exactly
    that amount, Transactions shows one Salary income on that
    date, the question is gone, rule shows "Confirmed this month".
    Try editing/deleting that income in Transactions: refused,
    points to Recurring. In Recurring, rule menu > Undo
    confirmation: income and balance go back, question returns.
    Then Skip this month: question gone; Undo skip brings it back;
    Remind later: it moves to "Remind me later" and the home badge
    clears.
25. Add recurring > "Room rent (10th)" preset: enter the rent
    amount, account, Bills category, save; allow notifications if
    asked. It shows "Room rent due in N days" (or overdue in red
    if today is past the 10th) on Recurring and the home card.
    Confirm with the prefilled amount (try changing it once):
    one expense posts. Pause the rule: it stops asking; Resume:
    it asks again. Delete a test rule: dialog says confirmed money
    stays; after delete the rule and its pending month are gone
    but the confirmed transaction remains. (Reminder check: a
    notification should appear at 9 AM three days before the 10th,
    with no amount in it.)
26. Food budget: on Recurring, if no Food budget this month, tap
    "Set Food budget" (Food preselected) or "Repeat last month";
    add a small Food expense (daily market) and check spent vs
    budget and the bar move on Recurring and the home card. Export
    a backup, delete the test salary rule, restore: rule and its
    month are back. Delete a test account/category used by a test
    rule: the dialog counts the recurring rule(s) too.

## Backup share + import (2026-12-21)

A backup that only lives on the same phone dies with the phone, so:

- Share: after export, and from the share icon next to any backup
  file, the Android share sheet sends the JSON
  (`application/json`, so Drive/email/WhatsApp accept it as a
  document) wherever the owner chooses. A warning dialog shows
  first, every time: the file is all his money data, not
  password-protected, share only to his own Drive/email/phone.
- Import: "Import backup file" picks a `.json` from anywhere
  (Drive, Downloads, WhatsApp files). The picked file is streamed
  into the app cache with the 50 MB cap enforced from the reported
  size first and again while streaming (never read whole into
  memory), under a generated name (the picked name never becomes a
  path), then runs the exact same preview -> confirm -> safety
  backup -> restore flow as a folder file. The cache copy is
  deleted afterwards, however the flow ends. Cancel, wrong type,
  oversized, unreadable and newer-version files all get plain-words
  messages and change nothing.
- Plugins: `share_plus` ^13.3.1, `file_picker` ^13.6.3. Neither
  adds any Android permission (checked their library manifests:
  share_plus adds a non-exported FileProvider + receiver,
  android_file_picker adds `<queries>` only). No INTERNET
  permission in the main manifest (debug/profile manifests keep
  Flutter's standard development-only one).

Phone test additions (before app lock, lock stays last):

27. Settings > Backup: Export, then "Share this backup": warning
    dialog shows first; share to your own Google Drive (and try
    WhatsApp to yourself / email). The file arrives with its
    `my_life_os_backup_...json` name and can be downloaded back.
    Share icon next to a listed backup file does the same.
    Cancelling the share sheet changes nothing.
28. "Import backup file": pick the backup you just shared (from
    Drive/Downloads). It shows export date + record count, asks to
    confirm, restores, and a safety backup appears in the list.
    Pick a wrong file (a photo renamed, or any non-backup .json):
    plain refusal, data unchanged. Cancel the picker: nothing
    changes.

## Monthly report (2026-12-21) — phone test additions

The existing Finance reports screen stays (custom range, 6-month
chart, account balances), but it adds all currencies together as
QAR. The new Monthly report (Finance > Monthly shortcut, and the
home month card's "Reports" link) is the month-end screen and never
sums currencies: income / expense / net per currency, expense and
income by category with % share, Work (duty days, overtime, extra
jobs, promised / received / still owed), Remittance (count, QAR
sent, fee, BDT received, still-pending count), Food spent vs
budget, recurring confirmed / pending / skipped that month, savings
allocated that month (net per currency), and income / expense / net
change vs the previous month (amount + %, only when that month has
data). Month prev/next picker, default current month, next disabled
at the current month. Transfers and future-dated rows excluded;
remittance counted once via its linked expense. Empty sections say
"Nothing recorded this month." — no fake numbers. Share report =
plain text via the share sheet; CSV for Excel = the month's
transactions (date,type,category,account,amount,currency,note;
transfer account shown as "A -> B"), UTF-8 BOM + CRLF + proper
quoting so Bangla opens correctly in Excel, with a brief
contains-your-data caution dialog before sharing. No new
dependency (share_plus already present), no new permission.

Phone test additions (before app lock, lock stays last; the merged
list is now 33 items):

29. Finance > Monthly (and home month card > Reports): this month
    opens; income / expense / net match the dashboard; category
    lists add up to the totals with % shares; Work / Remittance /
    Food / Recurring / Savings sections match those screens (or
    say "Nothing recorded this month."). Previous-month arrow:
    last month shows, with a "Compared with ..." card when last
    month has data; next arrow returns and stops at this month.
30. Share report: plain text arrives (WhatsApp to yourself /
    email) with the same numbers. CSV for Excel: caution dialog
    first; share to Drive/email/computer, open in Excel — Bangla
    notes readable, amounts are numbers, one row per transaction
    including transfers.

## Work job profiles (2026-12-22, schema v9) — entered once

Owner design: job/company details are entered ONCE when work
starts; daily duty entry stays normal/simple. Migration v9 adds
work_jobs (company required; site, contact name/phone in global
format, pay_type hourly|daily|monthly, rate_minor,
overtime_rate_minor, pay_schedule daily|weekly|every_15_days|
monthly_date with pay_day weekday 1-7 / month day 1-31 clamped,
start_date anchor, end_date, is_active, note — all else optional,
rates NULL = unknown, never assumed) and work_entries.job_id
(nullable FK ON DELETE RESTRICT; old entries keep NULL and work).

- Work screen: Jobs section (icon + company, site, rate, next pay
  date, owed; red pay-due line/icon when a pay date is reached and
  owed > 0) + Add job; archived jobs listed with Unarchive.
- Job form: only company required; segmented pay type, choice-chip
  pay schedule, weekday / day-of-month pickers when relevant.
- Job detail: details, contact phone tap-to-copy (no new
  permission/dependency), totals of linked entries (duty days,
  hours, overtime, extra jobs, promised / received / still owed),
  next pay date, edit / archive-unarchive / delete (delete refused
  with explanation when entries link; archive instead).
- Duty entry: optional job selector defaulting to the most recent
  active job; one-tap "Basic duty done" also links it. Promised
  auto-filled (hourly: basic x rate + OT x overtime rate or plain
  rate; daily: daily rate + OT x overtime rate if set; monthly:
  never auto-filled, monthly amount shown as helper) and editable;
  a hand-typed amount is never overwritten, including when
  overtime changes on the one-tap card (recomputed only while the
  stored amount still equals the old auto suggestion). Extra-work
  entry also has the optional selector (no auto amount there).
- Pay dates: daily = today; weekly = next chosen weekday (default
  start weekday); every 15 days = start + 15k (first pay 15 days
  after starting); monthly = chosen day clamped to month end.
- Backup: work_jobs included (restores before work_entries),
  validated (enums, ranges, pay_day vs schedule, dates, phone);
  older backups restore with jobs empty and entries unlinked;
  a v9 backup missing work_jobs is refused. Who-owes and the
  Monthly report are unchanged.

Phone test additions (before app lock; the merged list is now
39 items, app lock renumbered 37-39 and stays LAST):

31. Work > Add job: company only saves. Add a second job with
    site, contact name + phone, per-day rate, weekly pay on
    Friday: it appears in Jobs with site, rate and next pay date.
    Edit it; archive it (moves to Archived jobs, duty no longer
    offers it); unarchive it. Delete is refused while entries
    link to it, with the archive explanation.
32. Add duty: the newest active job is pre-selected and the
    promised amount is auto-filled from the rate (change overtime:
    it follows; type your own amount: it stays). One-tap "Basic
    duty done" links the job too. A monthly-pay job shows the
    monthly amount and does not auto-fill a per-day amount.
33. Open the job: duty days / hours / promised / received / still
    owed match its entries; contact phone tap copies it. When a
    pay date is reached with money owed, the Jobs card and job
    page show the red pay-due line. Backup export -> delete the
    test job entries -> restore: job and links come back.

## Duty-slip export (2026-12-24) — named format registry

- Format registry (domain/slip_formats.dart): id + number + name +
  description per format; export screen lists formats from it, so
  adding Format 4 later = one registry entry + one preview builder
  (widgets/slip_preview.dart) + one PDF builder
  (data/duty_slip_pdf.dart). Shipped: Format 1 Monthly Duty Slip
  (maroon, English only, two day columns; split 31=16+15, 30=15+15,
  29=15+14, 28=15+13), Format 2 Salary Card (navy/gold),
  Format 3 Work Summary (green, big numbers).
- Export flow: Work app-bar slip icon (or job detail) > name
  (editable, remembered in app_settings, default Nazrul), job /
  all work / no job, month prev/next, format picker, live preview,
  Share PDF (A4 one page, pdf package, cache file via share_plus,
  duty-slip_YYYY-MM_formatN.pdf) or Share Excel (CSV with BOM,
  duty-slip_YYYY-MM_formatN.csv). No new Android permission, still
  no INTERNET permission.
- Data honesty: Present only from a real duty entry, Friday with
  no entry = Holiday, other no-entry days = —; amount = promised,
  falling back to the job rate calculation; paid/due from receipts.

Phone test additions (before app lock):

34. Work > Export slip: pick your job and this month. Format 1
    preview shows the month in two columns (31-day month: 16 left,
    15 right), Present only on duty days, Holiday on Fridays with
    no duty, — elsewhere; totals match the Work screen.
35. Switch Format 2 and Format 3: preview changes, numbers stay
    the same. Share PDF to your own WhatsApp/Drive: file opens,
    one page, same design. Share Excel (CSV): opens in Excel with
    day rows and totals.
36. Change the name on the slip, share once, leave and come back:
    the name is remembered. Try All work and a previous month:
    preview and totals follow.

## Task repeat + daily reminder (2026-12-24, schema v10)

- Repeat: none/daily/weekly/monthly/yearly, every N (stepper), ends
  never / on a date / after N times. Due date = first occurrence.
  Ticking done creates the next occurrence in the same transaction;
  late completion skips missed slots (next is the first slot after
  the completion day, skipped slots count toward "after N times").
  Monthly/yearly keep the anchor day (31 Jan -> 28/29 Feb -> 31 Mar;
  29 Feb -> 28 Feb -> 29 Feb in leap years). Un-ticking removes the
  auto-created next only if still open and untouched; an edited next
  is kept and re-ticking creates no duplicate. Editing changes this
  occurrence only; deleting an occurrence ends its chain (no next
  is created from it).
- Reminder adds "Every day until done": at the due time every day
  from the due date until completed; 14 future days are scheduled
  at once and re-planned on app open and every task change.
- Schema v10 additive columns on tasks; backup includes them,
  older backups restore with no repeat, poisoned rows refused.

Phone test additions (before app lock):

37. Planner > Add task: title, due date today, time a few minutes
    ahead, Repeat Daily, Ends Never, Reminder "Every day until
    done". Save: list shows the repeat label; the reminder arrives
    at the time. Tick it done: tomorrow's copy appears by itself.
    Un-tick: tomorrow's copy goes away.
38. Add a monthly task due 31 Jan (or edit a test one): tick done,
    next is 28/29 Feb; tick that, next returns to 31 Mar. Add a
    weekly task ending after 2 times: after the 2nd tick, no new
    copy appears.
39. Leave an every-day-reminder task open past its time: it reminds
    again next day at the same time; tick it done and the daily
    reminders stop. Export a backup, delete the test tasks,
    restore: repeat tasks come back with their repeat settings.


## App lock phone test additions (2026-12-21) — do these LAST

Only after items 1-39, and export a fresh backup first (item 2):

40. Settings > App lock shows Off. Turn it on: read the warning,
    choose a PIN you remember (try 1234 once: it must refuse),
    enter it twice. Lock now: PIN pad covers the app; wrong PIN is
    refused, right PIN opens. Fingerprint prompt appears / the
    fingerprint button works (if enrolled on the phone).
41. Close the app fully and reopen: PIN/fingerprint asked before any
    data shows. Switch to another app and back within the chosen
    time: no PIN; wait past it (or set Immediately): PIN asked.
    Recent-apps preview shows a plain cover, not money data.
42. Change PIN (old PIN asked first), lock and unlock with the new
    PIN. Then turn app lock off (PIN asked) and confirm the app
    opens without a PIN again. Leave it on or off as you prefer.


## UI simplification (2026-12-22) — calmer Home and Finance

Owner feedback after the app first ran on his phone: the UI felt
heavy and clumped, too much text, too little visualization, hard
to understand. Same features and data, calmer screens; nothing
removed, no logic/schema/backup change.

- Home: greeting/date, big balance hero (per currency; account
  breakdown folded behind "N accounts", Available/Set-aside pills
  only when savings are set aside), four large quick actions
  (Expense, Income, Task, Remittance — Backup moved to the tile
  grid), ONE Today card (tasks due/overdue, recurring waiting such
  as rent due/overdue, today's duty if recorded; otherwise one
  calm "All clear today" line), ONE This-month card (income vs
  expense bars + big net; tap opens Monthly Report; the 6-month
  chart and category bars moved off Home — they live in Finance
  Reports / Monthly), a 2-column "More" tile grid (Work,
  Remittance, Recurring, Monthly, Planner, Backup; icon + one
  short live line, plain descriptor when empty), and the latest
  three transactions. The old stack of Work / Recurring /
  Remittance / Budget / Savings / Category cards is gone from
  Home; those screens are unchanged, one tap away.
- Finance: balance card, then shortcuts grouped Money (Accounts,
  Transactions, Budgets, Savings) / Daily life (Work, Remittance,
  Recurring) / Reports (Monthly, Reports) as icon tiles, this
  month's summary, latest three transactions. Income-sources,
  budget, savings and insights cards moved off the Finance home;
  detail is in Budgets / Savings / Monthly / Reports.
- Short labels only, bigger key numbers, green income / red
  expense colour coding kept, no explanatory paragraphs on the
  two home screens. Dark mode + large font checked in widget
  tests (360px wide, 1.6x text).

Checklist items that touch the old layout and need rewording in
the 33-item sheet (numbers unchanged, app lock still last):
7 and 9 (home "Today" card now shows one summary line, not the
task list), 12 (account rows are folded behind "N accounts"),
13 (no 6-month chart / category bars on Home; This-month card
tap opens Monthly), 14 (four quick actions; Backup is a More
tile), 15 (budget/savings/remittance cards are now More tiles;
recent = latest three), 19 (Work opens from the More tile),
23-26 (Recurring opens from the More tile / Today line; no home
badge — the tile line and Today line carry the status; food
budget bar is on the Recurring screen), 29 (home This-month
card tap, not a "Reports" link). New checks worth adding when
the sheet is next revised: Today card calm/attention states,
tile summaries match their screens, Finance three groups open
the right screens, dark mode + largest font on Home/Finance.

## Identity batch (2026-12-25)

- Application ID + namespace changed from the template
  `com.example.my_life_os` to **`app.nazrul.mylifeos`** (owner's
  choice); `MainActivity.kt` moved to
  `android/app/src/main/kotlin/app/nazrul/mylifeos/`. Android treats
  this as a new app, so it is done before real data: uninstall the
  old test install, install fresh, restore a backup if needed.
  Backup folder is now
  `Android/data/app.nazrul.mylifeos/files/backups`.
- Release signing wired in `android/app/build.gradle.kts`: reads
  `android/key.properties` (`storeFile`/`storePassword`/`keyAlias`/
  `keyPassword`) when present, otherwise falls back to the debug key
  for testing only. `key.properties`, `*.jks`, `*.keystore` are
  git-ignored (root + `android/.gitignore`) — the key is created
  once by the owner with `keytool` (steps in README), kept safe
  outside the repo, never committed. Losing it blocks updates.
- `pubspec.yaml` description replaced with a proper one; version
  stays `1.0.0+1`.

## Old Finance Reports removed (2026-12-25)

- The old Finance Reports screen summed every currency together and
  labelled the total QAR, so any BDT figures made its totals wrong.
  Owner chose removal over fixing it: Monthly Report (per-currency)
  is now the only report.
- Removed: Finance Reports shortcut tile, Accounts app-bar icon,
  `/finance/reports` route, `finance_reports_screen.dart`, and the
  now-unused `finance_report_repository.dart`,
  `finance_report_provider.dart`, `finance_report.dart`,
  `finance_dashboard_provider.dart`, `income_sources_card.dart`,
  `insights_card.dart`, plus `FinanceInsights.build` and its tests.
- The Finance tab's this-month card now reads Monthly Report totals
  and shows income / expense / net per currency, never summed.
  Monthly Report itself is unchanged.

## Cleanup (2026-12-25)
Removed unreferenced widgets (old home cards, progress/status/today-tasks cards, finance budget/savings dashboard cards, ComingSoon screen), stray root file `5.0.0`, and unused direct dependencies `cupertino_icons` + `intl` (intl remains transitive via other packages). No logic/design/UI change; analyze 0 errors/warnings, 362 tests pass.

## Backup-survives-uninstall + safe update (2026-12-28)

- Root cause of data loss: `flutter install` uninstalls first,
  wiping app data and in-app backups (`Android/data/.../files/backups`).
- Backup export now prompts to save a copy outside the app
  (system save dialog to Downloads via file_picker SAF, no broad
  storage permission) or share to Drive; warning banner on Backup
  screen; "Save copy to Downloads" on last export.
- Update rule: NEVER `flutter install` for updates; use
  `adb install -r build\app\outputs\flutter-apk\app-release.apk`
  or tap APK > Update. Version 1.1.1+4.

## Dena-Paona (2026-12-28, schema v11, version 1.1.3+6)

- Owner asked for the missing loan module: paona (I gave) and dena
  (I took), built on the `dena-paona` branch for his phone test
  before merging to main.
- Accounting rule: lending is NOT an expense, repayment is NOT
  income. Migration v11 rebuilds `transactions` once (same ids,
  like v2) to allow `loan_out` / `loan_in` types with no category;
  balance queries count them, monthly report / budgets / category
  totals never do. Each loan and each part payment owns exactly
  one transaction (UNIQUE link, like remittances/work receipts),
  written in the same database transaction.
- Remaining is always calculated (principal - sum of payments),
  never stored; settled at zero; overdue derived from the due
  date. Overpayment is refused inside the payment transaction.
  Totals group by currency, never summed across. A payment must
  use a same-currency account. Once payments exist, amount /
  account / date / kind are locked (delete payments first).
- Backup includes `loans` + `loan_payments`; pre-v11 backups still
  restore (tables empty); restore cross-checks loan/payment
  transactions and refuses payments past the principal.
- No interest, no notifications in v1.

## Five modules (2026-12-28, schema v12, version 1.2.0+13)

Built on the `five-modules` branch, one commit per module, for the
owner's phone test before merging to main. One migration (v12)
created all nine tables up front, so the database changed only
once; backup carries every table from the first commit, and
pre-v12 backups still restore (new tables empty).

- **Cash milano (1.1.4+9)** — count cash per account; record-only
  or adjust with a reason. Adjustment = one linked
  `adjustment_in`/`adjustment_out` transaction (balance moves,
  reports/budgets never count it); delete reverses exactly.
- **Documents & expiry (1.1.5+10)** — More > Documents: holder,
  masked number, issue/expiry, reminder days, renewal history,
  expiry reminders. Status always derived from expiry vs today.
- **Bill calendar (1.1.6+11)** — Finance > Bill calendar:
  monthly/weekly/yearly bills, fixed or variable amount, overdue /
  due-soon summary, reminders. Mark paid = exactly one linked
  expense per period (UNIQUE bill + period), never counted twice.
- **Salary slips (1.1.7+12)** — Work > Salary slips: expected,
  itemised deductions, actual received, overdue derivation,
  yearly comparison. No double income: marking received links an
  existing unlinked income, records "already recorded" (work
  receipts / recurring), or creates exactly one income — the
  sheet pre-selects the choice that cannot double-count.
  Deleting/undoing a slip only unlinks its income, never deletes
  money recorded by hand.
- **Barir hishab (1.2.0+13)** — Finance > Barir hishab: the
  separate home (BDT) book. Income/expense/opening by category
  and member, month view with carry-forward + closing balance
  (all derived), monthly category budgets vs actual, copy
  previous month budgets. It never writes a transaction and
  never touches personal balances/reports. A remittance's
  received BDT amount can be added once as home income (UNIQUE
  link, re-checked in the transaction); the linked entry mirrors
  amount/receiver/date — editing the remittance (or marking
  received/sent) syncs it in the same database transaction, a
  future entry date is refused while linked, only the note is
  editable on the home side, removing the entry only unlinks it,
  and deleting the remittance removes the linked home entry with
  it. Home entries cannot be future-dated.
- **Home alerts (1.2.0+13)** — Home shows a Needs-attention card
  only when documents are expired/expiring (30 days), bills are
  overdue/due soon (7 days), or salary slips are overdue; each
  line opens its screen. Counts reuse the same domain summaries
  as those screens.
- Accounting rules held across all five: integer minor units,
  derived balances/totals, QAR and BDT never summed, linked
  records UNIQUE + one database transaction, double-tap guards,
  EN/BN strings, backup restore cross-checks every link and
  refuses a mismatch.
