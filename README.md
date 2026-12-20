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
- **Planner** — tasks grouped Overdue / Today / Upcoming / No date /
  Done, quick-add for today, due date + time, priority, and reminder
  notifications (at the time / 15 min / 1 hour / 1 day before)
- **Home dashboard** — greeting and date, total balance with account
  breakdown, quick actions, today's tasks, this month's income vs
  expenses with a 6-month chart, spending by category, budget and
  savings progress, remittances sent home this month, and recent
  transactions — all visualized from real data
- **Backup** — export all data to one JSON file and restore it back
  (Settings > Backup)
- **Settings** — savings reminder options

Not built yet:

- App lock, cloud sync/backup

## Tech

- Flutter (Dart), Material 3
- Riverpod for state, go_router for navigation
- SQLite via sqflite — all data stays on the phone; no account, no server
- Money is stored as whole minor units (dirhams; 100 = 1 QAR), never as
  decimals
- Database structure changes only through numbered migrations in
  `lib/core/database/migrations.dart` (never edit an old migration)

## Run it

```bash
flutter pub get
flutter run          # on a connected phone or emulator
flutter analyze
flutter test
```

## Backup

Your data lives only on the phone, so export a backup regularly and keep
a copy somewhere safe.

- **Export:** Settings > Backup > "Export backup now". The file
  (`my_life_os_backup_YYYYMMDD_HHMMSS.json`) is written to the backup
  folder shown on that screen — on Android that is
  `Android/data/<app package>/files/backups`, visible in a file manager.
- **Restore:** copy a backup file into that folder on the phone, open
  Settings > Backup, tap Restore next to the file, and confirm.
  Restoring **replaces all current data** with the backup's data. It is
  all-or-nothing: if the file is damaged or from a newer app version,
  nothing is changed. The app shows what is inside the file first and
  automatically saves a safety backup of the current data before
  restoring, so a wrong restore can be undone.
- A backup contains all user data (accounts, transactions, categories,
  budgets, savings, remittances, tasks, settings) as readable JSON. It
  is **not** password-protected: anyone who gets the file can read it.
  Treat it like your financial records: keep it private, never commit
  it to git (backup filenames are git-ignored).

## Roadmap

1. **Foundation + backup** — backup/export/restore, docs *(this stage)*
2. **Finance polish** — use it with real data, fix what hurts, recurring
   transactions (remittance module built 2026-12-20)
3. **Planner + home dashboard** — tasks, daily plan, reminders, and a
   visualized home dashboard (built 2026-12-20)
4. **Later** — app lock, cloud backup/sync, health/habits, store release

Details and decisions: [docs/MASTER_PLAN.md](docs/MASTER_PLAN.md).
