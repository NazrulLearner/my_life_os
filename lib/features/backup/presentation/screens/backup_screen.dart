import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/i18n/language_scope.dart';
import '../../../../core/utils/app_dates.dart';
import '../../../../core/utils/error_text.dart';
import '../../../finance/presentation/providers/savings_reminder_provider.dart';
import '../../../settings/domain/savings_reminder_settings.dart';
import '../../../dashboard/presentation/providers/database_status_provider.dart';
import '../../../finance/presentation/providers/account_provider.dart';
import '../../../finance/presentation/providers/remittance_provider.dart';
import '../../../finance/presentation/providers/budget_provider.dart';
import '../../../finance/presentation/providers/category_provider.dart';
import '../../../finance/presentation/providers/monthly_report_provider.dart';
import '../../../finance/presentation/providers/savings_provider.dart';
import '../../../finance/presentation/providers/transaction_provider.dart';
import '../../../planner/presentation/providers/task_provider.dart';
import '../../../documents/presentation/providers/document_provider.dart';
import '../../../finance/presentation/providers/bill_provider.dart';
import '../../../recurring/presentation/providers/recurring_provider.dart';
import '../../../work/presentation/providers/work_provider.dart';
import '../../../settings/presentation/providers/settings_provider.dart';
import '../../data/backup_repository.dart';
import '../../data/backup_transfer_service.dart';
import '../../domain/backup_encryption.dart';
import '../../domain/backup_file.dart';
import '../providers/backup_provider.dart';
import '../widgets/password_text_field.dart';

/// Settings > Backup.
///
/// Export writes all data to one JSON file in the backup folder. The
/// file can be shared out (Google Drive, WhatsApp, email — his choice
/// in the share sheet) so a copy survives losing this phone, and a
/// backup picked from anywhere can be imported back. Folder restore
/// and import run the exact same preview/confirm/restore flow.
/// Restoring replaces everything, so it asks first and only runs
/// after a clear confirmation.
class BackupScreen extends ConsumerStatefulWidget {
  const BackupScreen({super.key});

  @override
  ConsumerState<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends ConsumerState<BackupScreen> {
  bool _busy = false;
  ExportResult? _lastExport;

  Future<void> _export() async {
    // Password is optional: empty fields = plain backup, as before.
    final password = await _askExportPassword();
    if (password == null || !mounted) return; // Cancelled.
    setState(() => _busy = true);
    try {
      final result = await ref
          .read(backupRepositoryProvider)
          .exportBackup(password: password.isEmpty ? null : password);
      if (!mounted) return;
      setState(() => _lastExport = result);
      ref.invalidate(backupFilesProvider);
      await _promptKeepCopyOutsideApp(result);
    } catch (error) {
      if (!mounted) return;
      _showMessage(ErrorText.friendly(error, action: 'save the backup'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Right after export, push him to keep a copy OUTSIDE the app
  /// folder. Backups inside the app folder are deleted with the app
  /// on uninstall (learned 2026-12-28: `flutter install` uninstalls
  /// first, wiping data and in-app backups together).
  Future<void> _promptKeepCopyOutsideApp(ExportResult result) async {
    final choice = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          dialogContext.tr(
            'Backup saved — keep a copy outside the app',
            'ব্যাকআপ সংরক্ষিত — অ্যাপের বাইরে একটি কপি রাখুন',
          ),
        ),
        content: Text(
          dialogContext.tr(
            'Saved ${result.totalRows} records'
                '${result.isPasswordProtected ? ' (password protected)' : ''}'
                ' inside the app.\n\n'
                'Important: backups inside the app are DELETED if the '
                'app is uninstalled. Save a copy to Downloads or share '
                'it to your Drive now, so it survives uninstall, '
                'updates and losing this phone.',
            '${result.totalRows}টি রেকর্ড অ্যাপের ভেতরে সংরক্ষিত হয়েছে'
                '${result.isPasswordProtected ? ' (পাসওয়ার্ড দিয়ে সুরক্ষিত)' : ''}।\n\n'
                'গুরুত্বপূর্ণ: অ্যাপ আনইনস্টল হলে অ্যাপের ভেতরের '
                'ব্যাকআপও মুছে যায়। এখনই Downloads-এ একটি কপি '
                'সংরক্ষণ করুন বা Drive-এ শেয়ার করুন, যাতে '
                'আনইনস্টল, আপডেট ও ফোন হারালেও তা থাকে।',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop('later'),
            child: Text(dialogContext.tr('Later', 'পরে')),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop('share'),
            child: Text(dialogContext.tr('Share to Drive', 'Drive-এ শেয়ার')),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.of(dialogContext).pop('save'),
            icon: const Icon(Icons.folder_outlined),
            label: Text(
              dialogContext.tr('Save to Downloads', 'Downloads-এ রাখুন'),
            ),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (choice == 'save') {
      await _saveCopyOutsideApp(result.file);
    } else if (choice == 'share') {
      await _share(
        result.file,
        isPasswordProtected: result.isPasswordProtected,
      );
    }
  }

  /// System save dialog (Downloads): the copy lives outside the app
  /// folder, so uninstalling the app cannot delete it.
  Future<void> _saveCopyOutsideApp(File file) async {
    try {
      final outcome = await ref
          .read(backupTransferServiceProvider)
          .saveBackupCopy(file);
      if (!mounted) return;
      _showMessage(switch (outcome) {
        BackupSaveOutcome.saved => context.tr(
          'Copy saved outside the app. It will survive uninstall '
              'and updates. Import it any time with "Import backup file".',
          'কপি অ্যাপের বাইরে সংরক্ষিত হয়েছে। আনইনস্টল ও '
              'আপডেটেও তা থাকবে। যেকোনো সময় "ব্যাকআপ ফাইল '
              'আমদানি করুন" দিয়ে তা ফেরত আনা যাবে।',
        ),
        BackupSaveOutcome.cancelled => context.tr(
          'Save cancelled. The backup is only inside the app — '
              'it will be deleted if the app is uninstalled.',
          'সংরক্ষণ বাতিল হয়েছে। ব্যাকআপটি শুধু অ্যাপের ভেতরে '
              'আছে — অ্যাপ আনইনস্টল হলে তা মুছে যাবে।',
        ),
      });
    } catch (error) {
      if (!mounted) return;
      _showMessage(ErrorText.friendly(error, action: 'save the backup copy'));
    }
  }

  /// Optional-password dialog for export. Returns the password
  /// ('' = no password, plain backup), or null when cancelled.
  Future<String?> _askExportPassword() {
    final passwordController = TextEditingController();
    final confirmController = TextEditingController();
    String? error;
    return showDialog<String>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: Text(dialogContext.tr('Export backup', 'ব্যাকআপ রপ্তানি')),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  dialogContext.tr(
                    'Password is optional. Leave both fields empty for a '
                        'plain backup, or set a password to lock the file so '
                        'only you can open it.\n\n'
                        'If you set a password, keep it safe: without it the '
                        'backup cannot be restored, and there is no reset.',
                    'পাসওয়ার্ড ঐচ্ছিক। সাধারণ ব্যাকআপের জন্য দুটি ঘরই '
                        'খালি রাখুন, অথবা ফাইলটি লক করতে পাসওয়ার্ড দিন '
                        'যাতে শুধু আপনিই এটি খুলতে পারেন।\n\n'
                        'পাসওয়ার্ড দিলে তা নিরাপদে রাখুন: পাসওয়ার্ড '
                        'ছাড়া ব্যাকআপ ফেরত আনা যাবে না, এবং রিসেটের '
                        'কোনো উপায় নেই।',
                  ),
                ),
                const SizedBox(height: 12),
                PasswordTextField(
                  controller: passwordController,
                  autofillHints: const [AutofillHints.newPassword],
                  labelText: dialogContext.tr(
                    'Password (optional)',
                    'পাসওয়ার্ড (ঐচ্ছিক)',
                  ),
                  helperText: dialogContext.tr(
                    'At least $backupPasswordMinLength characters',
                    'কমপক্ষে $backupPasswordMinLengthটি অক্ষর',
                  ),
                ),
                const SizedBox(height: 12),
                PasswordTextField(
                  controller: confirmController,
                  autofillHints: const [AutofillHints.newPassword],
                  labelText: dialogContext.tr(
                    'Type the password again',
                    'পাসওয়ার্ডটি আবার লিখুন',
                  ),
                ),
                if (error != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    error!,
                    style: TextStyle(
                      color: Theme.of(dialogContext).colorScheme.error,
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text(dialogContext.tr('Cancel', 'বাতিল')),
            ),
            FilledButton(
              onPressed: () {
                final password = passwordController.text;
                if (password.isEmpty && confirmController.text.isEmpty) {
                  Navigator.of(dialogContext).pop('');
                } else if (password.length < backupPasswordMinLength) {
                  setDialogState(
                    () => error = dialogContext.tr(
                      'Use at least $backupPasswordMinLength characters, or '
                          'leave both fields empty for no password.',
                      'কমপক্ষে $backupPasswordMinLengthটি অক্ষর ব্যবহার '
                          'করুন, অথবা পাসওয়ার্ড না দিতে দুটি ঘরই খালি '
                          'রাখুন।',
                    ),
                  );
                } else if (password != confirmController.text) {
                  setDialogState(
                    () => error = dialogContext.tr(
                      'The two passwords do not match.',
                      'দুটি পাসওয়ার্ড মিলছে না।',
                    ),
                  );
                } else {
                  Navigator.of(dialogContext).pop(password);
                }
              },
              child: Text(dialogContext.tr('Export', 'রপ্তানি করুন')),
            ),
          ],
        ),
      ),
    );
  }

  /// Password prompt for a locked backup. Returns null on cancel.
  Future<String?> _askRestorePassword(String? error) {
    final controller = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          dialogContext.tr('This backup is locked', 'এই ব্যাকআপটি লক করা'),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              dialogContext.tr(
                'Type the password you set when you exported this backup.',
                'এই ব্যাকআপ রপ্তানির সময় যে পাসওয়ার্ড দিয়েছিলেন, '
                    'তা লিখুন।',
              ),
            ),
            const SizedBox(height: 12),
            PasswordTextField(
              controller: controller,
              autofocus: true,
              autofillHints: const [AutofillHints.password],
              labelText: dialogContext.tr(
                'Backup password',
                'ব্যাকআপ পাসওয়ার্ড',
              ),
              onSubmitted: (value) {
                if (value.isNotEmpty) Navigator.of(dialogContext).pop(value);
              },
            ),
            if (error != null) ...[
              const SizedBox(height: 12),
              Text(
                error,
                style: TextStyle(
                  color: Theme.of(dialogContext).colorScheme.error,
                ),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(dialogContext.tr('Cancel', 'বাতিল')),
          ),
          FilledButton(
            onPressed: () {
              if (controller.text.isNotEmpty) {
                Navigator.of(dialogContext).pop(controller.text);
              }
            },
            child: Text(dialogContext.tr('Unlock', 'আনলক করুন')),
          ),
        ],
      ),
    );
  }

  Future<void> _restore(BackupFileInfo info) =>
      _restoreFile(info.file, info.name);

  Future<void> _restoreFile(File file, String displayName) async {
    // Check the file and show what is inside BEFORE asking, so an old
    // or wrong file cannot hide behind a familiar name.
    late final BackupData preview;
    String? password;
    // Unlocking takes a moment on purpose (slow password check);
    // show progress instead of a frozen-looking screen.
    setState(() => _busy = true);
    try {
      // A locked backup asks for its password here; a wrong one
      // re-asks with the reason shown, until cancel. Nothing is
      // restored until the password opens the file.
      String? passwordError;
      while (true) {
        try {
          preview = await ref
              .read(backupRepositoryProvider)
              .previewBackup(file, password: password);
          break;
        } on BackupPasswordRequiredException {
          if (!mounted) return;
          password = await _askRestorePassword(passwordError);
          if (password == null || !mounted) return;
        } on BackupException catch (error) {
          if (password == null) rethrow;
          passwordError = error.message;
          password = null;
          if (!mounted) return;
          password = await _askRestorePassword(passwordError);
          if (password == null || !mounted) return;
        }
      }
    } catch (error) {
      if (!mounted) return;
      _showMessage(ErrorText.friendly(error, action: 'read this backup'));
      return;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (!mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          dialogContext.tr('Restore this backup?', 'এই ব্যাকআপ ফেরত আনবেন?'),
        ),
        content: Text(
          dialogContext.tr(
            'This will DELETE all data now in the app and replace it with '
                'the data from:\n\n$displayName\n'
                'Exported: ${_dateLabel(preview.exportedAt.toLocal())}\n'
                'Records inside: ${preview.totalRows}\n\n'
                'A safety backup of your current data is saved first, so you '
                'can undo this by restoring that file.',
            'এতে অ্যাপে এখন থাকা সব ডেটা মুছে যাবে এবং তার জায়গায় '
                'এই ফাইলের ডেটা আসবে:\n\n$displayName\n'
                'রপ্তানি করা হয়েছে: ${_dateLabel(preview.exportedAt.toLocal())}\n'
                'ভেতরে রেকর্ড: ${preview.totalRows}টি\n\n'
                'আগে আপনার বর্তমান ডেটার একটি নিরাপত্তা ব্যাকআপ '
                'সংরক্ষণ করা হয়, তাই সেই ফাইলটি ফেরত এনে এটি '
                'আগের অবস্থায় নেওয়া যাবে।',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(dialogContext.tr('Cancel', 'বাতিল')),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
              foregroundColor: Theme.of(dialogContext).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(
              dialogContext.tr('Replace my data', 'আমার ডেটা বদলে দিন'),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _busy = true);
    try {
      final backup = await ref
          .read(backupRepositoryProvider)
          .restoreBackup(file, password: password);
      if (!mounted) return;
      // Everything on screen may now be showing old data. Reload it all.
      ref.invalidate(accountsProvider);
      ref.invalidate(transactionsProvider);
      ref.invalidate(categoriesProvider);
      ref.invalidate(budgetSummaryProvider);
      ref.invalidate(savingsGoalsProvider);
      ref.invalidate(savingsGoalDetailProvider);
      ref.invalidate(monthlyReportProvider);
      ref.invalidate(remittancesProvider);
      ref.invalidate(pastReceiversProvider);
      ref.invalidate(databaseStatusProvider);
      ref.invalidate(savingsReminderSettingsProvider);
      ref.invalidate(workEntriesProvider);
      ref.invalidate(workReceiptsProvider);
      ref.invalidate(pastWorkPeopleProvider);
      ref.invalidate(backupFilesProvider);
      // Tasks were replaced too: reload them and re-plan their
      // reminders so no stale notification survives the restore.
      refreshTasks(ref);
      // Savings reminders follow restored goals/settings too.
      syncSavingsReminders(ref.read(savingsReminderServiceProvider));
      // Recurring rules/months were replaced too: reload and re-plan
      // the rent reminders so none survives from the old data.
      ref.invalidate(recurringOverviewProvider);
      syncRecurringReminders(ref.read(recurringReminderServiceProvider));
      // Documents were replaced too: reload and re-plan the
      // expiry reminders so none survives from the old data.
      ref.invalidate(documentsProvider);
      ref.invalidate(documentDetailProvider);
      syncDocumentReminders(ref.read(documentReminderServiceProvider));
      // Bills were replaced too: reload and re-plan the due
      // reminders so none survives from the old data.
      ref.invalidate(billsOverviewProvider);
      ref.invalidate(billDetailProvider);
      syncBillReminders(ref.read(billReminderServiceProvider));
      _showMessage(
        context.tr(
          'Restore finished. ${backup.totalRows} records are now in the app.',
          'ফেরত আনা শেষ। এখন অ্যাপে ${backup.totalRows}টি রেকর্ড আছে।',
        ),
      );
    } catch (error) {
      if (!mounted) return;
      _showMessage(ErrorText.friendly(error, action: 'restore the backup'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Warn first, every time: the file is his whole money life in
  /// plain text, and the share sheet makes sending it to the wrong
  /// person one tap away.
  Future<void> _share(File file, {bool isPasswordProtected = false}) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          dialogContext.tr('Share this backup?', 'এই ব্যাকআপ শেয়ার করবেন?'),
        ),
        content: Text(
          isPasswordProtected
              ? dialogContext.tr(
                  'This file contains ALL your money data: accounts, '
                      'expenses, remittances, work and tasks. It is '
                      'locked with your password, so nobody can read it '
                      'without the password — keep the password to '
                      'yourself and never send it with the file.\n\n'
                      'Share it only to your own Google Drive, your own '
                      'email, or your own other phone.',
                  'এই ফাইলে আপনার সব টাকার ডেটা আছে: অ্যাকাউন্ট, '
                      'খরচ, রেমিট্যান্স, কাজ ও কাজের তালিকা। এটি '
                      'আপনার পাসওয়ার্ড দিয়ে লক করা, তাই পাসওয়ার্ড '
                      'ছাড়া কেউ এটি পড়তে পারবে না — পাসওয়ার্ড '
                      'নিজের কাছে রাখুন এবং কখনো ফাইলের সঙ্গে '
                      'পাঠাবেন না।\n\n'
                      'শুধু আপনার নিজের Google Drive, নিজের ইমেইল '
                      'বা নিজের অন্য ফোনে শেয়ার করুন।',
                )
              : dialogContext.tr(
                  'This file contains ALL your money data: accounts, '
                      'expenses, remittances, work and tasks. It is not '
                      'locked with a password — anyone who gets it can '
                      'read everything.\n\n'
                      'Share it only to your own Google Drive, your own '
                      'email, or your own other phone. Never send it to '
                      'another person.',
                  'এই ফাইলে আপনার সব টাকার ডেটা আছে: অ্যাকাউন্ট, '
                      'খরচ, রেমিট্যান্স, কাজ ও কাজের তালিকা। এটি '
                      'পাসওয়ার্ড দিয়ে লক করা নয় — যে পাবে সে সব '
                      'পড়তে পারবে।\n\n'
                      'শুধু আপনার নিজের Google Drive, নিজের ইমেইল '
                      'বা নিজের অন্য ফোনে শেয়ার করুন। কখনো অন্য '
                      'কোনো ব্যক্তিকে পাঠাবেন না।',
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(dialogContext.tr('Cancel', 'বাতিল')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(dialogContext.tr('Share', 'শেয়ার করুন')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      final outcome = await ref
          .read(backupTransferServiceProvider)
          .shareBackup(file);
      if (!mounted) return;
      _showMessage(switch (outcome) {
        BackupShareOutcome.shared => context.tr(
          'Backup shared. Check it arrived in your Drive/email.',
          'ব্যাকআপ শেয়ার করা হয়েছে। আপনার Drive/ইমেইলে পৌঁছেছে '
              'কিনা দেখুন।',
        ),
        BackupShareOutcome.dismissed => context.tr(
          'Sharing cancelled.',
          'শেয়ার বাতিল করা হয়েছে।',
        ),
        BackupShareOutcome.unavailable => context.tr(
          'Sharing is not available on this phone. The backup file '
              'is still in the backup folder below.',
          'এই ফোনে শেয়ার করা যাচ্ছে না। ব্যাকআপ ফাইলটি এখনো '
              'নিচের ব্যাকআপ ফোল্ডারে আছে।',
        ),
      });
    } catch (error) {
      if (!mounted) return;
      _showMessage(ErrorText.friendly(error, action: 'share the backup'));
    }
  }

  Future<void> _import() async {
    setState(() => _busy = true);
    ImportedBackupFile? imported;
    try {
      imported = await ref.read(backupTransferServiceProvider).pickBackupFile();
    } catch (error) {
      if (mounted) {
        setState(() => _busy = false);
        _showMessage(ErrorText.friendly(error, action: 'import that file'));
      }
      return;
    }
    if (imported == null) {
      if (mounted) {
        setState(() => _busy = false);
        _showMessage(
          context.tr(
            'Import cancelled. Nothing changed.',
            'আমদানি বাতিল করা হয়েছে। কিছুই বদলায়নি।',
          ),
        );
      }
      return;
    }
    // Stay busy through preview/confirm/restore so a second tap
    // cannot start another import on top of this one. _restoreFile
    // clears it when the restore itself finishes; clear it here for
    // the cancel-at-confirm path too.
    try {
      // Same preview -> confirm -> safety backup -> restore flow as a
      // file from the backup folder. No second restore path.
      await _restoreFile(imported.file, imported.displayName);
    } finally {
      // The cache copy is plaintext personal data; do not leave it.
      await imported.delete();
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Delete one old backup from the folder. The file is the only
  /// copy unless he shared it out, so the dialog says plainly that
  /// this cannot be undone — and warns extra when it is the newest.
  Future<void> _deleteBackup(
    BackupFileInfo info, {
    required bool isLatest,
  }) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          dialogContext.tr('Delete this backup?', 'এই ব্যাকআপ মুছে ফেলবেন?'),
        ),
        content: Text(
          dialogContext.tr(
            '${info.name}\n'
                'Saved: ${_dateLabel(info.modifiedAt)} · '
                '${_sizeLabel(info.sizeBytes)}'
                '${info.isPasswordProtected
                    ? ' · Password protected'
                    : info.recordCount == null
                    ? ''
                    : ' · ${info.recordCount} records'}'
                '\n\n'
                '${isLatest ? 'This is your NEWEST backup. ' : ''}'
                'Deleting is permanent and cannot be undone. '
                'Keep at least your latest backup, and keep a shared copy '
                'in your Drive or email.',
            '${info.name}\n'
                'সংরক্ষিত: ${_dateLabel(info.modifiedAt)} · '
                '${_sizeLabel(info.sizeBytes)}'
                '${info.isPasswordProtected
                    ? ' · পাসওয়ার্ড দিয়ে সুরক্ষিত'
                    : info.recordCount == null
                    ? ''
                    : ' · ${info.recordCount}টি রেকর্ড'}'
                '\n\n'
                '${isLatest ? 'এটি আপনার সবচেয়ে নতুন ব্যাকআপ। ' : ''}'
                'মুছে ফেলা স্থায়ী এবং আর ফেরত আনা যাবে না। '
                'অন্তত আপনার সবচেয়ে নতুন ব্যাকআপটি রাখুন, এবং '
                'Drive বা ইমেইলে একটি শেয়ার করা কপি রাখুন।',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(dialogContext.tr('Cancel', 'বাতিল')),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
              foregroundColor: Theme.of(dialogContext).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(dialogContext.tr('Delete', 'মুছে ফেলুন')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref.read(backupRepositoryProvider).deleteBackup(info.file);
      if (!mounted) return;
      _clearLastExportIfDeleted({info.file.path});
      ref.invalidate(backupFilesProvider);
      _showMessage(
        context.tr(
          'Backup deleted: ${info.name}',
          'ব্যাকআপ মুছে ফেলা হয়েছে: ${info.name}',
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ref.invalidate(backupFilesProvider);
      _showMessage(ErrorText.friendly(error, action: 'delete the backup'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Bulk cleanup for a long list: keep the newest 3, delete the
  /// rest. Only offered when there are more than 5, so it never
  /// tempts deleting a short, healthy list.
  Future<void> _deleteOldBackups(List<BackupFileInfo> files) async {
    const keepLatest = 3;
    final deleteCount = files.length - keepLatest;
    if (deleteCount <= 0) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          dialogContext.tr(
            'Delete old backups?',
            'পুরোনো ব্যাকআপ মুছে ফেলবেন?',
          ),
        ),
        content: Text(
          dialogContext.tr(
            'You have ${files.length} backups in the folder.\n\n'
                'This keeps the latest $keepLatest '
                '(newest: ${_dateLabel(files.first.modifiedAt)}) and '
                'permanently deletes the other $deleteCount older '
                'backup(s). This cannot be undone.\n\n'
                'Make sure a recent backup is also shared to your Drive '
                'or email.',
            'ফোল্ডারে আপনার ${files.length}টি ব্যাকআপ আছে।\n\n'
                'এতে সবচেয়ে নতুন $keepLatestটি রাখা হবে '
                '(সবচেয়ে নতুন: ${_dateLabel(files.first.modifiedAt)}) এবং '
                'বাকি $deleteCountটি পুরোনো ব্যাকআপ স্থায়ীভাবে '
                'মুছে যাবে। এটি আর ফেরত আনা যাবে না।\n\n'
                'নিশ্চিত করুন যে সাম্প্রতিক একটি ব্যাকআপ আপনার '
                'Drive বা ইমেইলেও শেয়ার করা আছে।',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(dialogContext.tr('Cancel', 'বাতিল')),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
              foregroundColor: Theme.of(dialogContext).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(
              dialogContext.tr('Delete older backups', 'পুরোনো ব্যাকআপ মুছুন'),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      final deleted = await ref
          .read(backupRepositoryProvider)
          .deleteOldBackups(keepLatest: keepLatest);
      if (!mounted) return;
      _clearLastExportIfDeleted(deleted.map((file) => file.path).toSet());
      ref.invalidate(backupFilesProvider);
      _showMessage(
        context.tr(
          'Deleted ${deleted.length} old backup(s). '
              'The latest $keepLatest are kept.',
          '${deleted.length}টি পুরোনো ব্যাকআপ মুছে ফেলা হয়েছে। '
              'সবচেয়ে নতুন $keepLatestটি রাখা হয়েছে।',
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ref.invalidate(backupFilesProvider);
      _showMessage(ErrorText.friendly(error, action: 'delete the old backups'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// The "Last export / Share this backup" block must not point at
  /// a file that was just deleted.
  void _clearLastExportIfDeleted(Set<String> deletedPaths) {
    final lastExport = _lastExport;
    if (lastExport != null && deletedPaths.contains(lastExport.file.path)) {
      setState(() => _lastExport = null);
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), duration: const Duration(seconds: 6)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final folderPath = ref.watch(backupFolderPathProvider);
    final backups = ref.watch(backupFilesProvider);

    return Scaffold(
      appBar: AppBar(title: Text(context.tr('Backup', 'ব্যাকআপ'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            context.tr(
              'Your data lives only on this phone. Export a backup file '
                  'regularly and share a copy to your own Google Drive or '
                  'email, so it survives losing this phone.\n\n'
                  'Keep the backup file private. You can lock it with a '
                  'password when you export; without a password, anyone '
                  'who gets the file can read your accounts, expenses and '
                  'remittances.',
              'আপনার ডেটা শুধু এই ফোনেই আছে। নিয়মিত ব্যাকআপ ফাইল '
                  'রপ্তানি করুন এবং নিজের Google Drive বা ইমেইলে একটি '
                  'কপি শেয়ার করুন, যাতে ফোন হারালেও ডেটা থাকে।\n\n'
                  'ব্যাকআপ ফাইলটি গোপন রাখুন। রপ্তানির সময় '
                  'পাসওয়ার্ড দিয়ে লক করতে পারেন; পাসওয়ার্ড ছাড়া, '
                  'যে ফাইলটি পাবে সে আপনার অ্যাকাউন্ট, খরচ ও '
                  'রেমিট্যান্স পড়তে পারবে।',
            ),
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: _busy ? null : _export,
            icon: const Icon(Icons.file_download_outlined),
            label: Text(
              context.tr('Export backup now', 'এখনই ব্যাকআপ রপ্তানি করুন'),
            ),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _busy ? null : _import,
            icon: const Icon(Icons.file_upload_outlined),
            label: Text(
              context.tr('Import backup file', 'ব্যাকআপ ফাইল আমদানি করুন'),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            context.tr(
              'Import picks a backup from anywhere — Google Drive, '
                  'Downloads, WhatsApp files. You will see what is inside '
                  'before anything is replaced.',
              'আমদানিতে যেকোনো জায়গা থেকে ব্যাকআপ বেছে নেওয়া যায় — '
                  'Google Drive, Downloads, WhatsApp ফাইল। কিছু বদলানোর '
                  'আগে ভেতরে কী আছে তা দেখতে পাবেন।',
            ),
            style: theme.textTheme.bodySmall,
          ),
          if (_busy) ...[
            const SizedBox(height: 12),
            const LinearProgressIndicator(),
          ],
          if (_lastExport != null) ...[
            const SizedBox(height: 12),
            Text(
              context.tr(
                'Last export: ${_lastExport!.file.path.split('/').last}\n'
                    'Saved in the backup folder below '
                    '(${_lastExport!.totalRows} records'
                    '${_lastExport!.isPasswordProtected ? ', password protected' : ''}).',
                'সর্বশেষ রপ্তানি: ${_lastExport!.file.path.split('/').last}\n'
                    'নিচের ব্যাকআপ ফোল্ডারে সংরক্ষিত '
                    '(${_lastExport!.totalRows}টি রেকর্ড'
                    '${_lastExport!.isPasswordProtected ? ', পাসওয়ার্ড দিয়ে সুরক্ষিত' : ''})।',
              ),
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: _busy
                  ? null
                  : () => _saveCopyOutsideApp(_lastExport!.file),
              icon: const Icon(Icons.folder_outlined),
              label: Text(
                context.tr(
                  'Save copy to Downloads (survives uninstall)',
                  'Downloads-এ কপি রাখুন (আনইনস্টলেও থাকবে)',
                ),
              ),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _busy
                  ? null
                  : () => _share(
                      _lastExport!.file,
                      isPasswordProtected: _lastExport!.isPasswordProtected,
                    ),
              icon: const Icon(Icons.share_outlined),
              label: Text(
                context.tr('Share this backup', 'এই ব্যাকআপ শেয়ার করুন'),
              ),
            ),
          ],
          const SizedBox(height: 24),
          Text(
            context.tr('Backup folder', 'ব্যাকআপ ফোল্ডার'),
            style: theme.textTheme.titleSmall?.copyWith(
              color: theme.colorScheme.primary,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            context.tr(
              'In your file manager: Android > data > '
                  'app.nazrul.mylifeos > files > backups',
              'আপনার ফাইল ম্যানেজারে: Android > data > '
                  'app.nazrul.mylifeos > files > backups',
            ),
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 4),
          folderPath.when(
            data: (path) =>
                SelectableText(path, style: theme.textTheme.bodySmall),
            loading: () => const LinearProgressIndicator(),
            error: (_, _) => Text(
              context.tr(
                'Could not find the backup folder.',
                'ব্যাকআপ ফোল্ডার খুঁজে পাওয়া যায়নি।',
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            context.tr(
              'You do not need to find this folder yourself: backups '
                  'saved here are listed below, and Share sends a copy to '
                  'your Drive or email. Or put a backup file in this folder '
                  'and tap Restore below.',
              'এই ফোল্ডারটি নিজে খুঁজতে হবে না: এখানে সংরক্ষিত '
                  'ব্যাকআপ নিচে তালিকায় আছে, এবং শেয়ার করলে আপনার '
                  'Drive বা ইমেইলে একটি কপি যাবে। অথবা এই ফোল্ডারে '
                  'একটি ব্যাকআপ ফাইল রেখে নিচে "ফেরত আনুন"-এ ট্যাপ করুন।',
            ),
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 24),
          Row(
            children: [
              Expanded(
                child: Text(
                  context.tr('Backup files found', 'পাওয়া ব্যাকআপ ফাইল'),
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: theme.colorScheme.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              IconButton(
                tooltip: context.tr('Refresh list', 'তালিকা নতুন করুন'),
                onPressed: _busy
                    ? null
                    : () => ref.invalidate(backupFilesProvider),
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          backups.when(
            data: (files) {
              if (files.isEmpty) {
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    context.tr(
                      'No backup files yet. Export one above.',
                      'এখনো কোনো ব্যাকআপ ফাইল নেই। উপরে একটি রপ্তানি করুন।',
                    ),
                  ),
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (files.length > 5) ...[
                    OutlinedButton.icon(
                      onPressed: _busy ? null : () => _deleteOldBackups(files),
                      icon: const Icon(Icons.delete_sweep_outlined),
                      label: Text(
                        context.tr(
                          'Keep latest 3, delete ${files.length - 3} older',
                          'সবচেয়ে নতুন 3টি রাখুন, ${files.length - 3}টি পুরোনো মুছুন',
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                  for (var index = 0; index < files.length; index++)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        files[index].isPasswordProtected
                            ? Icons.lock_outlined
                            : Icons.description_outlined,
                      ),
                      title: Text(
                        files[index].name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        context.tr(
                          '${_dateLabel(files[index].modifiedAt)} · '
                              '${_sizeLabel(files[index].sizeBytes)}'
                              '${files[index].isPasswordProtected
                                  ? ' · Password protected'
                                  : files[index].recordCount == null
                                  ? ''
                                  : ' · ${files[index].recordCount} records'}'
                              '${index == 0 ? ' · Latest' : ''}',
                          '${_dateLabel(files[index].modifiedAt)} · '
                              '${_sizeLabel(files[index].sizeBytes)}'
                              '${files[index].isPasswordProtected
                                  ? ' · পাসওয়ার্ড দিয়ে সুরক্ষিত'
                                  : files[index].recordCount == null
                                  ? ''
                                  : ' · ${files[index].recordCount}টি রেকর্ড'}'
                              '${index == 0 ? ' · সবচেয়ে নতুন' : ''}',
                        ),
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: context.tr(
                              'Share backup',
                              'ব্যাকআপ শেয়ার করুন',
                            ),
                            onPressed: _busy
                                ? null
                                : () => _share(
                                    files[index].file,
                                    isPasswordProtected:
                                        files[index].isPasswordProtected,
                                  ),
                            icon: const Icon(Icons.share_outlined),
                          ),
                          IconButton(
                            tooltip: context.tr(
                              'Delete backup',
                              'ব্যাকআপ মুছে ফেলুন',
                            ),
                            onPressed: _busy
                                ? null
                                : () => _deleteBackup(
                                    files[index],
                                    isLatest: index == 0,
                                  ),
                            icon: Icon(
                              Icons.delete_outline,
                              color: theme.colorScheme.error,
                            ),
                          ),
                          TextButton(
                            onPressed: _busy
                                ? null
                                : () => _restore(files[index]),
                            child: Text(context.tr('Restore', 'ফেরত আনুন')),
                          ),
                        ],
                      ),
                    ),
                ],
              );
            },
            loading: () => Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                context.tr(
                  'Looking for backup files...',
                  'ব্যাকআপ ফাইল খোঁজা হচ্ছে...',
                ),
              ),
            ),
            error: (error, _) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                ErrorText.friendly(error, action: 'list backup files'),
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _dateLabel(DateTime moment) =>
      '${AppDates.display(moment)} · '
      '${SavingsReminderSettings.displayTime(moment.hour, moment.minute)}';

  String _sizeLabel(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
}
