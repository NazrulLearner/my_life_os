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
import '../../../finance/presentation/providers/finance_report_provider.dart';
import '../../../finance/presentation/providers/savings_provider.dart';
import '../../../finance/presentation/providers/transaction_provider.dart';
import '../../../planner/presentation/providers/task_provider.dart';
import '../../../recurring/presentation/providers/recurring_provider.dart';
import '../../../work/presentation/providers/work_provider.dart';
import '../../../settings/presentation/providers/settings_provider.dart';
import '../../data/backup_repository.dart';
import '../../domain/backup_file.dart';
import '../providers/backup_provider.dart';

/// Settings > Backup.
///
/// Export writes all data to one JSON file in the backup folder. To
/// restore on another phone, copy a backup file into that phone's backup
/// folder, then pick it here. Restoring replaces everything, so it asks
/// first and only runs after a clear confirmation.
class BackupScreen extends ConsumerStatefulWidget {
  const BackupScreen({super.key});

  @override
  ConsumerState<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends ConsumerState<BackupScreen> {
  bool _busy = false;
  String? _lastExportPath;

  Future<void> _export() async {
    setState(() => _busy = true);
    try {
      final result = await ref.read(backupRepositoryProvider).exportBackup();
      if (!mounted) return;
      setState(() => _lastExportPath = result.file.path);
      ref.invalidate(backupFilesProvider);
      _showMessage(
        'Backup saved (${result.totalRows} records).\n${result.file.path}',
      );
    } catch (error) {
      if (!mounted) return;
      _showMessage(ErrorText.friendly(error, action: 'save the backup'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _restore(BackupFileInfo info) async {
    // Check the file and show what is inside BEFORE asking, so an old
    // or wrong file cannot hide behind a familiar name.
    final BackupData preview;
    try {
      preview = await ref
          .read(backupRepositoryProvider)
          .previewBackup(info.file);
    } catch (error) {
      if (!mounted) return;
      _showMessage(ErrorText.friendly(error, action: 'read this backup'));
      return;
    }
    if (!mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Restore this backup?'),
        content: Text(
          'This will DELETE all data now in the app and replace it with '
          'the data from:\n\n${info.name}\n'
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
          .restoreBackup(info.file);
      if (!mounted) return;
      // Everything on screen may now be showing old data. Reload it all.
      ref.invalidate(accountsProvider);
      ref.invalidate(transactionsProvider);
      ref.invalidate(categoriesProvider);
      ref.invalidate(budgetSummaryProvider);
      ref.invalidate(savingsGoalsProvider);
      ref.invalidate(savingsGoalDetailProvider);
      ref.invalidate(financeReportProvider);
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
            'regularly and keep a copy somewhere safe (computer, cloud '
            'drive, or another phone).\n\n'
            'Keep the backup file private: it is not locked with a '
            'password, so anyone who gets the file can read your '
            'accounts, expenses and remittances.',
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: _busy ? null : _export,
            icon: const Icon(Icons.file_download_outlined),
            label: const Text('Export backup now'),
          ),
          if (_busy) ...[
            const SizedBox(height: 12),
            const LinearProgressIndicator(),
          ],
          if (_lastExportPath != null) ...[
            const SizedBox(height: 12),
            Text(
              'Last export:\n$_lastExportPath',
              style: theme.textTheme.bodySmall,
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
          folderPath.when(
            data: (path) =>
                SelectableText(path, style: theme.textTheme.bodySmall),
            loading: () => const LinearProgressIndicator(),
            error: (_, _) => const Text('Could not find the backup folder.'),
          ),
          const SizedBox(height: 8),
          Text(
            'To restore on this phone, put a backup file in this folder, '
            'then tap it below.',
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
                children: [
                  for (final info in files)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.description_outlined),
                      title: Text(
                        info.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        '${_dateLabel(info.modifiedAt)} · '
                        '${_sizeLabel(info.sizeBytes)}',
                      ),
                      trailing: TextButton(
                        onPressed: _busy ? null : () => _restore(info),
                        child: const Text('Restore'),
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
