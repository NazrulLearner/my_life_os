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
- Dashboard tab is a status screen; Planner tab is "Coming Soon"
  ("Tasks and daily planning arrive in Phase 3")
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
picker for restore (needs `share_plus` / `file_picker` plugins), app
lock / PIN.

**Rule for every future migration:** when a new user-data table is
added, add it to `BackupFile.tablesInRestoreOrder` and
`BackupFile.allowedColumns` in the same change, or backups will
silently miss it.

### Stage 2 — Finance in real use + remittances

1. Use Finance daily with real data; fix what is slow or confusing.
2. Recurring transactions (salary, rent) if real use shows the need.
3. **Remittance module** — money sent home, linked to Finance so the
   QAR leaving an account is one transaction, not double entry:
   - receiver (who it was sent to)
   - amount sent (QAR, minor units) and the account it left
   - exchange rate used
   - amount received at home (BDT)
   - fee charged
   - method (bank / mobile banking / exchange house)
   - date sent, status (sent / received), note, reference number
   - reports: total per month/year, per receiver, average rate
4. Month-end summary that is easy to read at a glance.

### Stage 3 — Planner

1. Tasks: add, done, due date, reminder.
2. Daily plan: today's tasks and duty on one screen.
3. Projects/goals with steps.
4. Dashboard shows finance summary + today together.

### Stage 4 — Later, only if needed

- App lock / PIN (personal finance data on the phone)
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
