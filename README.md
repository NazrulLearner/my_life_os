# My Life OS

A personal, offline-first Flutter app for tracking everyday life in one
place: money, remittances, tasks, plans, and goals.

The long-term goal is one app for daily life — income (salary and extra
work), expenses, budgets, savings, money sent home (remittances), daily
tasks and planning, and bigger goals. It is built in stages; see
[docs/MASTER_PLAN.md](docs/MASTER_PLAN.md).

## Current state

Built and working:

- **Finance** — accounts (cash / bank / wallet), income, expense and
  transfer transactions, categories, monthly budgets, savings goals with
  allocations, finance reports and dashboard, savings reminders
  (local notifications)
- **Remittances** — money sent home (Finance > Remittance): receiver,
  QAR sent + fee, exchange rate, BDT received, method, status. Each
  remittance records one linked expense (sent + fee) so balances and
  reports stay correct with no double entry
- **Dena-Paona** — money lent to people (paona) and borrowed from
  people (dena) (Finance > Dena-Paona): person, amount, account,
  date, optional due date, part payments, remaining amount,
  overdue shown in red, settled when fully paid back, per-person
  totals grouped by currency. Lending is not an expense and a
  repayment is not income: each loan/payment records one linked
  `loan_out`/`loan_in` transaction that moves the account balance
  but never enters income/expense reports or budgets
- **Cash milano** — count the cash in hand per account (Finance >
  Cash milano): app balance vs counted amount, difference shown
  plainly, record-only or adjust with a reason. An adjustment is
  one linked `adjustment_in`/`adjustment_out` transaction that
  moves the balance to the counted amount but never enters
  income/expense reports or budgets; deleting the count reverses
  it exactly
- **Documents & expiry** — QID, passport and other papers (More >
  Documents): holder, masked number, issue/expiry dates, reminder
  days, expired / expiring-soon shown clearly, renewal keeps the
  old expiry as history, phone reminder before expiry
- **Bill calendar** — regular bills (Finance > Bill calendar):
  monthly/weekly/yearly, fixed or variable amount, dues grouped
  by date with overdue / due-soon summary and reminders. Mark
  paid records exactly one linked expense per period, so a bill
  can never be counted twice
- **Salary slips** — one slip per month per job (Work > Salary
  slips): expected vs deductions vs actual received, overdue
  when the month is over and it is not marked received, yearly
  comparison. Marking received never double-counts income: link
  an existing income, say it is already recorded (work receipts /
  recurring), or create exactly one income transaction
- **Barir hishab** — the family book at home, in BDT (Finance >
  Barir hishab): income / expense / opening balance by category
  (bazar, rent, electricity, ...) and member, month view with
  carry-forward and closing balance, monthly category budgets vs
  actual. It is a separate book: nothing here changes personal
  account balances, budgets or reports. A remittance's received
  BDT amount can be added once as home income; that entry then
  follows the remittance if it is edited, and removing it only
  unlinks it — the remittance itself is untouched
- **Recurring (ask first)** — monthly income/expense the app asks
  about before posting anything (Finance > Recurring, home Today
  card and Recurring tile).
  Salary can be flexible: amount and day unknown, the app asks
  "Salary expected this month — received?" and you enter the real
  amount and date when it arrives. Room rent can be fixed: due on
  the 10th, reminded 3 days before (phone notification, no amount
  shown), overdue shown in red. Confirm posts exactly one
  transaction; Skip this month and Remind later (3 days) are always
  there. The Recurring screen also shows the monthly Food budget
  (spent vs budget, last month's final total, one-tap repeat)
- **Work** — duty days (basic 10 hours + overtime, Friday is the
  weekly holiday, one-tap "Basic duty done") and extra jobs
  (plumbing, sewing, ...): promised amount vs received, who still
  owes what, month summary. Payments can be received in parts and
  posted as income into an account (category "Work income") exactly
  once. Rates are never assumed — money totals only come from
  amounts you enter. Home dashboard and Finance link to it
- **Job profiles** — add your company once when work starts (Work >
  Add job): site/workplace, through whom (name + phone), pay type
  (per hour / per day / monthly fixed) and rate, optional overtime
  rate, and when pay arrives (daily / weekly / every 15 days /
  monthly date). Only the company name is required. Daily duty
  then just picks the job (the newest active one is pre-selected,
  including the one-tap "Basic duty done") and the promised amount
  is auto-filled from the rate — still editable, and a hand-typed
  amount is never overwritten. Monthly pay never invents a per-day
  amount. Each job shows its duty days, hours, promised / received
  / still owed and next pay date; a red line warns when pay day is
  reached and money is still owed. Finished jobs can be archived
  (and unarchived); delete is only for jobs with no entries
- **Duty-slip export** — Work > Export slip (or the slip icon on a
  job): choose job / all work / no job, month, and a named format —
  Format 1 Monthly Duty Slip (full month in two columns: 31 days =
  16+15, 30 = 15+15, 29 = 15+14, 28 = 15+13), Format 2 Salary
  Card, Format 3 Work Summary — preview it, then share as PDF or
  Excel (CSV). Formats live in a registry
  (lib/features/work/domain/slip_formats.dart): adding a Format 4
  later is one registry entry + one preview builder + one PDF
  builder. Status is never invented: duty entry = Present, Friday
  with no entry = Holiday, other days = —. Your name on the slip
  is editable and remembered
- **Monthly report** — the whole month in one place (Finance >
  Monthly, or tap the home This-month card): income / expense / net per
  currency (currencies are never added together), expense and income
  by category with % share, work (duty days, overtime, extra jobs,
  promised / received / still owed), remittance sent home, Food
  spent vs budget, recurring confirmed / pending / skipped, savings
  set aside, and the change vs last month. Share it as plain text,
  or export the month's transactions as a CSV file for Excel
  (Bangla text opens correctly). Transfers and future-dated entries
  are not counted; money sent home counts once
- **Planner** — tasks grouped Overdue / Today / Upcoming / No date /
  Done, quick-add for today, due date + time, priority, reminder
  notifications (at the time / 15 min / 1 hour / 1 day before, or
  every day until done), and repeating tasks (daily / weekly /
  monthly / yearly, every N, ending never / on a date / after N
  times; ticking one done creates the next, late completion skips
  missed slots, monthly 31st clamps to Feb then returns)
- **Home dashboard** — calm and visual: greeting and date, big
  total balance (account breakdown folds away), four quick actions
  (Expense / Income / Task / Remittance), one Today card (only what
  needs attention), one This-month card (income vs expense bars +
  big net, tap for the Monthly report), a "More" tile grid (Work,
  Remittance, Recurring, Monthly, Planner, Backup — each with one
  short live line), and the latest three transactions. Category,
  budget and savings detail lives in Finance / Monthly, one tap away
- **Finance** — balance, shortcuts grouped Money / Daily life /
  Reports (Monthly only; the old cross-currency Finance Reports
  screen was removed 2026-12-25), this month's per-currency
  summary and the latest three transactions
- **Backup** — export all data to one JSON file, optionally
  password-encrypted (AES-256-GCM; no password = plain file, as
  before), share it to your own Google Drive/email so it survives
  losing the phone, import a backup picked from anywhere, and
  restore it back (Settings > Backup)
- **App lock** — optional PIN (4-6 digits) + fingerprint unlock
  (Settings > App lock), off until you turn it on; auto-lock after
  0 / 1 / 5 minutes in the background, wrong-PIN waiting time, and
  the recent-apps preview hides your data
- **Settings** — savings reminder options

Not built yet:

- Cloud sync/backup

## Tech

- Flutter (Dart), Material 3
- Riverpod for state, go_router for navigation
- SQLite via sqflite — all data stays on the phone; no account, no server
- Money is stored as whole minor units (dirhams; 100 = 1 QAR), never as
  decimals
- Database structure changes only through numbered migrations in
  `lib/core/database/migrations.dart` (never edit an old migration);
  current schema is v12 (one migration added the Cash milano,
  documents, bill calendar, salary slip and barir hishab tables)
- App version 1.2.0+13

## Run it

```bash
flutter pub get
flutter run -d 9f130803   # test app on the connected phone (see below)
flutter analyze
flutter test
```

## Testing safely (test app vs real app)

There are **two separate apps** on the phone:

- **My Life OS** — the real app (`app.nazrul.mylifeos`), with your
  real data. This is the release build.
- **My Life OS Test** — the test app (`app.nazrul.mylifeos.debug`),
  with its own separate data. This is what `flutter run` installs.

So to try a change, just run:

```powershell
flutter run -d 9f130803
```

That installs/updates only **My Life OS Test**. The real app and
its data are not touched — test data can be added, changed or
deleted freely, and uninstalling the test app harms nothing.

When the change looks good in the test app, put it into the real
app with the 3 update steps in
[Updating the app on your phone](#updating-the-app-on-your-phone-important)
below: backup (Save to Downloads) → `flutter build apk --release`
→ `adb install -r ...`. Never update the real app with
`flutter install`.

## Backup

Your data lives only on the phone, so export a backup regularly and keep
a copy somewhere safe.

- **Export:** Settings > Backup > "Export backup now". A password
  is optional: leave it empty for a plain backup, or set one to
  lock the file (AES-256-GCM encryption; without the password the
  backup cannot be restored and there is no reset, so keep it
  safe). The file
  (`my_life_os_backup_YYYYMMDD_HHMMSS.json`) is written to the backup
  folder shown on that screen — on Android that is
  `Android/data/<app package>/files/backups`, visible in a file manager.
- **Share:** after exporting, tap "Share this backup" (or the share
  icon next to any backup file) and send it to your own Google Drive,
  your own email, or your own other phone. The app warns first: the
  file contains all your money data, and a plain (no-password)
  backup can be read by anyone who gets it, so never send it to
  another person.
- **Import:** Settings > Backup > "Import backup file" picks a backup
  from anywhere (Google Drive, Downloads, WhatsApp files). It goes
  through the same checks and confirmation as a folder restore.
- **Restore:** copy a backup file into that folder on the phone, open
  Settings > Backup, tap Restore next to the file, and confirm.
  Restoring **replaces all current data** with the backup's data. It is
  all-or-nothing: if the file is damaged or from a newer app version,
  nothing is changed. The app shows what is inside the file first and
  automatically saves a safety backup of the current data before
  restoring, so a wrong restore can be undone.
- A backup contains all user data (accounts, transactions, categories,
  budgets, savings, remittances, loans, cash counts, documents,
  bills, salary slips, barir hishab, tasks, work, recurring,
  settings). Without a password it is readable JSON: anyone who
  gets the file can read it. With a password it is encrypted and
  only that password opens it. Either way, treat it like your
  financial records: keep it private, never commit it to git
  (backup filenames are git-ignored).

## App lock

Off by default. Turn it on in **Settings > App lock** and choose a PIN
of 4 to 6 digits; fingerprint unlock is offered when the phone has a
fingerprint enrolled. The PIN is stored only as a salted hash in the
phone's secure storage — never in the database and never inside a
backup file, so restoring a backup never changes your lock or PIN.

**There is no PIN reset.** If you forget the PIN and fingerprint stops
working, the only way back in is to clear the app data (or reinstall)
and restore a backup. Export a backup before turning the lock on, and
choose a PIN you will remember.

## App identity & release signing

- **Application ID:** `app.nazrul.mylifeos` (chosen 2026-12-25; this is
  permanent — changing it makes Android treat the app as a different
  app, with separate data). Backups live under
  `Android/data/app.nazrul.mylifeos/files/backups`. Debug/test
  builds deliberately use `app.nazrul.mylifeos.debug` and the name
  "My Life OS Test" so they install beside the real app (see
  [Testing safely](#testing-safely-test-app-vs-real-app)).
- **Release signing key:** create your own keystore **once**, keep it
  and its passwords somewhere safe (not only on the laptop), and
  **never commit the keystore or `key.properties` to git** (both are
  git-ignored). Losing the key means updates can no longer install
  over the installed app.

  ```powershell
  keytool -genkey -v -keystore C:\Users\nazru\keys\my-life-os-release.jks -storetype JKS -keyalg RSA -keysize 2048 -validity 10000 -alias mylifeos
  ```

  Then create `android/key.properties` (this file stays on your
  laptop only):

  ```properties
  storeFile=C:/Users/nazru/keys/my-life-os-release.jks
  storePassword=<keystore password>
  keyAlias=mylifeos
  keyPassword=<key password>
  ```

  With that file present, `flutter build apk --release` signs with
  your key. Without it, release builds fall back to the debug key for
  testing only — do not treat a debug-signed APK as the final
  install.

## Updating the app on your phone (IMPORTANT)

Follow these steps every time. Your data stays safe.

1. **Backup first.** In the app: Settings > Backup > Export backup.
   When the app asks, tap **Save to Downloads**. (You can also share
   the backup to your own Google Drive.) A backup kept only inside
   the app is deleted if the app is ever uninstalled, so always keep
   this outside copy.
2. **Build the new app.** On the laptop, in the project folder:

   ```powershell
   flutter build apk --release
   ```

3. **Install it over the old app.** Connect the phone with USB, then:

   ```powershell
   & "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe" install -r build\app\outputs\flutter-apk\app-release.apk
   ```

   The long path is needed because `adb` alone may not be found.
   `-r` means **replace**: the new app is installed over the old
   one and **all your data is kept**. When you see `Success`, the
   update is done.

**NEVER use `flutter install` to update.** It uninstalls the old
app first, which deletes all app data AND the backups stored
inside the app folder. This happened on 2026-12-28 — do not repeat
it.

**Another way:** copy `app-release.apk` to the phone, tap the file,
and choose **Update**. This also keeps your data.

4. **After updating,** open the app and check your data is there.
   Then commit and push the code changes from the laptop:

   ```powershell
   git add .
   git commit -m "describe the change"
   git push
   ```

## Roadmap

1. **Foundation + backup** — backup/export/restore, docs *(this stage)*
2. **Finance polish** — use it with real data, fix what hurts
   (remittance module built 2026-12-20; recurring ask-first built
   2026-12-21, schema v8)
3. **Planner + home dashboard** — tasks, daily plan, reminders, and a
   visualized home dashboard (built 2026-12-20)
4. **Later** — cloud backup/sync, health/habits, store release
   (app lock built 2026-12-21)

Details and decisions: [docs/MASTER_PLAN.md](docs/MASTER_PLAN.md).
