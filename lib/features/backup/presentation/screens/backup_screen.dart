import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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
      _showMessage(
        'Backup saved (${result.totalRows} records'
        '${result.isPasswordProtected ? ', password protected' : ''}). '
        'Tap "Share this backup" below to send a copy to your Drive.',
      );
    } catch (error) {
      if (!mounted) return;
      _showMessage(ErrorText.friendly(error, action: 'save the backup'));
    } finally {
      if (mounted) setState(() => _busy = false);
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
          title: const Text('Export backup'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Password is optional. Leave both fields empty for a '
                  'plain backup, or set a password to lock the file so '
                  'only you can open it.\n\n'
                  'If you set a password, keep it safe: without it the '
                  'backup cannot be restored, and there is no reset.',
                ),
                const SizedBox(height: 12),
                PasswordTextField(
                  controller: passwordController,
                  autofillHints: const [AutofillHints.newPassword],
                  labelText: 'Password (optional)',
                  helperText: 'At least $backupPasswordMinLength characters',
                ),
                const SizedBox(height: 12),
                PasswordTextField(
                  controller: confirmController,
                  autofillHints: const [AutofillHints.newPassword],
                  labelText: 'Type the password again',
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
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                final password = passwordController.text;
                if (password.isEmpty && confirmController.text.isEmpty) {
                  Navigator.of(dialogContext).pop('');
                } else if (password.length < backupPasswordMinLength) {
                  setDialogState(
                    () => error =
                        'Use at least $backupPasswordMinLength characters, or leave both '
                        'fields empty for no password.',
                  );
                } else if (password != confirmController.text) {
                  setDialogState(
                    () => error = 'The two passwords do not match.',
                  );
                } else {
                  Navigator.of(dialogContext).pop(password);
                }
              },
              child: const Text('Export'),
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
        title: const Text('This backup is locked'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Type the password you set when you exported this backup.',
            ),
            const SizedBox(height: 12),
            PasswordTextField(
              controller: controller,
              autofocus: true,
              autofillHints: const [AutofillHints.password],
              labelText: 'Backup password',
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
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (controller.text.isNotEmpty) {
                Navigator.of(dialogContext).pop(controller.text);
              }
            },
            child: const Text('Unlock'),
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
        title: const Text('Restore this backup?'),
        content: Text(
          'This will DELETE all data now in the app and replace it with '
          'the data from:\n\n$displayName\n'
          'Exported: ${_dateLabel(preview.exportedAt.toLocal())}\n'
          'Records inside: ${preview.totalRows}\n\n'
          'A safety backup of your current data is saved first, so you '
          'can undo this by restoring that file.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
              foregroundColor: Theme.of(dialogContext).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Replace my data'),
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
      _showMessage(
        'Restore finished. ${backup.totalRows} records are now in the app.',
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
        title: const Text('Share this backup?'),
        content: Text(
          isPasswordProtected
              ? 'This file contains ALL your money data: accounts, '
                    'expenses, remittances, work and tasks. It is '
                    'locked with your password, so nobody can read it '
                    'without the password — keep the password to '
                    'yourself and never send it with the file.\n\n'
                    'Share it only to your own Google Drive, your own '
                    'email, or your own other phone.'
              : 'This file contains ALL your money data: accounts, '
                    'expenses, remittances, work and tasks. It is not '
                    'locked with a password — anyone who gets it can '
                    'read everything.\n\n'
                    'Share it only to your own Google Drive, your own '
                    'email, or your own other phone. Never send it to '
                    'another person.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Share'),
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
        BackupShareOutcome.shared =>
          'Backup shared. Check it arrived in your Drive/email.',
        BackupShareOutcome.dismissed => 'Sharing cancelled.',
        BackupShareOutcome.unavailable =>
          'Sharing is not available on this phone. The backup file '
              'is still in the backup folder below.',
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
        _showMessage('Import cancelled. Nothing changed.');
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
        title: const Text('Delete this backup?'),
        content: Text(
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
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
              foregroundColor: Theme.of(dialogContext).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete'),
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
      _showMessage('Backup deleted: ${info.name}');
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
        title: const Text('Delete old backups?'),
        content: Text(
          'You have ${files.length} backups in the folder.\n\n'
          'This keeps the latest $keepLatest '
          '(newest: ${_dateLabel(files.first.modifiedAt)}) and '
          'permanently deletes the other $deleteCount older '
          'backup(s). This cannot be undone.\n\n'
          'Make sure a recent backup is also shared to your Drive '
          'or email.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
              foregroundColor: Theme.of(dialogContext).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete older backups'),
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
        'Deleted ${deleted.length} old backup(s). '
        'The latest $keepLatest are kept.',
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
      appBar: AppBar(title: const Text('Backup')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'Your data lives only on this phone. Export a backup file '
            'regularly and share a copy to your own Google Drive or '
            'email, so it survives losing this phone.\n\n'
            'Keep the backup file private. You can lock it with a '
            'password when you export; without a password, anyone '
            'who gets the file can read your accounts, expenses and '
            'remittances.',
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: _busy ? null : _export,
            icon: const Icon(Icons.file_download_outlined),
            label: const Text('Export backup now'),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _busy ? null : _import,
            icon: const Icon(Icons.file_upload_outlined),
            label: const Text('Import backup file'),
          ),
          const SizedBox(height: 4),
          Text(
            'Import picks a backup from anywhere — Google Drive, '
            'Downloads, WhatsApp files. You will see what is inside '
            'before anything is replaced.',
            style: theme.textTheme.bodySmall,
          ),
          if (_busy) ...[
            const SizedBox(height: 12),
            const LinearProgressIndicator(),
          ],
          if (_lastExport != null) ...[
            const SizedBox(height: 12),
            Text(
              'Last export: ${_lastExport!.file.path.split('/').last}\n'
              'Saved in the backup folder below '
              '(${_lastExport!.totalRows} records'
              '${_lastExport!.isPasswordProtected ? ', password protected' : ''}).',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: _busy
                  ? null
                  : () => _share(
                      _lastExport!.file,
                      isPasswordProtected: _lastExport!.isPasswordProtected,
                    ),
              icon: const Icon(Icons.share_outlined),
              label: const Text('Share this backup'),
            ),
          ],
          const SizedBox(height: 24),
          Text(
            'Backup folder',
            style: theme.textTheme.titleSmall?.copyWith(
              color: theme.colorScheme.primary,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'In your file manager: Android > data > '
            'app.nazrul.mylifeos > files > backups',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 4),
          folderPath.when(
            data: (path) =>
                SelectableText(path, style: theme.textTheme.bodySmall),
            loading: () => const LinearProgressIndicator(),
            error: (_, _) => const Text('Could not find the backup folder.'),
          ),
          const SizedBox(height: 8),
          Text(
            'You do not need to find this folder yourself: backups '
            'saved here are listed below, and Share sends a copy to '
            'your Drive or email. Or put a backup file in this folder '
            'and tap Restore below.',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 24),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Backup files found',
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: theme.colorScheme.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Refresh list',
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
                return const Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: Text('No backup files yet. Export one above.'),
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
                        'Keep latest 3, delete ${files.length - 3} older',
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
                        '${_dateLabel(files[index].modifiedAt)} · '
                        '${_sizeLabel(files[index].sizeBytes)}'
                        '${files[index].isPasswordProtected
                            ? ' · Password protected'
                            : files[index].recordCount == null
                            ? ''
                            : ' · ${files[index].recordCount} records'}'
                        '${index == 0 ? ' · Latest' : ''}',
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: 'Share backup',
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
                            tooltip: 'Delete backup',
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
                            child: const Text('Restore'),
                          ),
                        ],
                      ),
                    ),
                ],
              );
            },
            loading: () => const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: Text('Looking for backup files...'),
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
