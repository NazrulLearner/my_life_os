import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/i18n/language_scope.dart';
import '../../../../core/utils/app_dates.dart';
import '../../../../core/utils/error_text.dart';
import '../../../../routing/app_routes.dart';
import '../../data/document_repository.dart';
import '../../domain/life_document.dart';
import '../providers/document_provider.dart';
import '../widgets/document_widgets.dart';
import '../widgets/renew_document_sheet.dart';

/// One document: its details (number masked), renew / edit /
/// delete, and the renewal history.
class DocumentDetailScreen extends ConsumerWidget {
  const DocumentDetailScreen({super.key, required this.documentId});

  final int documentId;

  Future<void> _edit(
    BuildContext context,
    WidgetRef ref,
    LifeDocument document,
  ) async {
    await context.push(AppRoutes.documentForm, extra: document);
    if (context.mounted) refreshDocumentsData(ref);
  }

  Future<void> _renew(
    BuildContext context,
    WidgetRef ref,
    LifeDocument document,
  ) async {
    final saved = await showRenewDocumentSheet(context, document);
    if (saved && context.mounted) {
      refreshDocumentsData(ref);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.tr('Renewal saved', 'নবায়ন সেভ হয়েছে')),
        ),
      );
    }
  }

  Future<void> _confirmDelete(
    BuildContext context,
    WidgetRef ref,
    DocumentDetail detail,
  ) async {
    final document = detail.document;
    final renewalCount = detail.renewals.length;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          dialogContext.tr('Delete this document?', 'এই নথি মুছবেন?'),
        ),
        content: Text(
          dialogContext.tr(
            'This permanently deletes "${document.title}" '
                '(${document.holderName})'
                '${renewalCount > 0 ? ' and its $renewalCount renewal(s)' : ''}. '
                'The expiry reminder will stop. This cannot be undone. '
                'Tip: export a backup first (Settings > Backup).',
            '"${document.title}" (${document.holderName})'
                '${renewalCount > 0 ? ' এবং তার $renewalCountটি নবায়ন' : ''} '
                'স্থায়ীভাবে মুছে যাবে। মেয়াদের রিমাইন্ডার বন্ধ হয়ে যাবে। '
                'এটা আর ফেরানো যাবে না। '
                'পরামর্শ: আগে ব্যাকআপ নিন (সেটিংস > ব্যাকআপ)।',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(dialogContext.tr('Cancel', 'বাতিল')),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
              foregroundColor: Theme.of(dialogContext).colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(dialogContext.tr('Delete', 'মুছুন')),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    try {
      await ref.read(documentRepositoryProvider).delete(document.id);
      refreshDocumentsData(ref);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.tr('Document deleted', 'নথি মুছে গেছে')),
        ),
      );
      context.pop();
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.tr(
              error is InvalidDocumentException
                  ? error.message
                  : ErrorText.friendly(error, action: 'delete the document'),
              'নথি মোছা যায়নি। আবার চেষ্টা করুন।',
            ),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final detail = ref.watch(documentDetailProvider(documentId));
    return Scaffold(
      appBar: AppBar(
        title: Text(context.tr('Document', 'নথি')),
        actions: [
          if (detail.value != null) ...[
            IconButton(
              icon: const Icon(Icons.edit_outlined),
              tooltip: context.tr('Edit', 'বদলান'),
              onPressed: () => _edit(context, ref, detail.value!.document),
            ),
            IconButton(
              icon: const Icon(Icons.delete_outline),
              tooltip: context.tr('Delete', 'মুছুন'),
              onPressed: () => _confirmDelete(context, ref, detail.value!),
            ),
          ],
        ],
      ),
      body: detail.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  context.tr(
                    ErrorText.friendly(error, action: 'load the document'),
                    'নথি লোড করা যায়নি। আবার চেষ্টা করুন।',
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                OutlinedButton(
                  onPressed: () =>
                      ref.invalidate(documentDetailProvider(documentId)),
                  child: Text(context.tr('Try again', 'আবার চেষ্টা করুন')),
                ),
              ],
            ),
          ),
        ),
        data: (value) {
          if (value == null) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Text(
                  context.tr(
                    'This document no longer exists.',
                    'এই নথি আর নেই।',
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }
          final document = value.document;
          final today = AppDates.today();
          final theme = Theme.of(context);
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          CircleAvatar(
                            backgroundColor: theme.colorScheme.primaryContainer,
                            foregroundColor:
                                theme.colorScheme.onPrimaryContainer,
                            child: Icon(documentTypeIcon(document.type)),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  document.title,
                                  style: theme.textTheme.titleLarge?.copyWith(
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                Text(
                                  '${documentTypeLabel(context, document)}'
                                  ' · ${document.holderName}',
                                  style: theme.textTheme.bodyMedium,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      DocumentStatusChip(document: document, today: today),
                      const Divider(height: 32),
                      _DetailRow(
                        label: context.tr('Document number', 'নথির নম্বর'),
                        // Masked here too: the full number only
                        // ever appears inside the edit form.
                        value:
                            document.maskedNumber ??
                            context.tr('Not recorded', 'লেখা নেই'),
                      ),
                      _DetailRow(
                        label: context.tr('Issued', 'ইস্যু তারিখ'),
                        value: documentDateText(context, document.issuedOn),
                      ),
                      _DetailRow(
                        label: context.tr('Expires', 'মেয়াদ শেষ'),
                        value: document.expiryOn == null
                            ? context.tr(
                                'No expiry date',
                                'মেয়াদ শেষের তারিখ নেই',
                              )
                            : documentDateText(context, document.expiryOn),
                      ),
                      if (document.expiryOn != null)
                        _DetailRow(
                          label: context.tr('Reminder', 'রিমাইন্ডার'),
                          value: document.remindDaysBefore == 0
                              ? context.tr(
                                  'On the expiry day',
                                  'মেয়াদ শেষের দিনে',
                                )
                              : context.tr(
                                  '${document.remindDaysBefore} day(s) '
                                      'before expiry',
                                  'মেয়াদ শেষের '
                                      '${document.remindDaysBefore} দিন আগে',
                                ),
                        ),
                      if (document.note != null)
                        _DetailRow(
                          label: context.tr('Note', 'নোট'),
                          value: document.note!,
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () => _renew(context, ref, document),
                icon: const Icon(Icons.autorenew),
                label: Text(context.tr('Renew', 'নবায়ন করুন')),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () => _edit(context, ref, document),
                icon: const Icon(Icons.edit_outlined),
                label: Text(context.tr('Edit details', 'বিবরণ বদলান')),
              ),
              const SizedBox(height: 24),
              Text(
                context.tr('Renewal history', 'নবায়নের ইতিহাস'),
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 8),
              if (value.renewals.isEmpty)
                Text(
                  context.tr(
                    'No renewals recorded yet. When you renew this '
                        'document, the old and new expiry dates will '
                        'be kept here.',
                    'এখনো কোনো নবায়ন লেখা নেই। নবায়ন করলে পুরনো ও '
                        'নতুন মেয়াদ শেষের তারিখ এখানে থাকবে।',
                  ),
                  style: theme.textTheme.bodyMedium,
                )
              else
                for (final renewal in value.renewals) ...[
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.autorenew),
                      title: Text(
                        context.tr(
                          'Renewed '
                              '${documentDateText(context, renewal.renewedOn)}',
                          'নবায়ন '
                              '${documentDateText(context, renewal.renewedOn)}',
                        ),
                      ),
                      subtitle: Text(
                        [
                          context.tr(
                            '${renewal.previousExpiryOn == null ? 'No expiry' : documentDateText(context, renewal.previousExpiryOn)}'
                                ' → '
                                '${documentDateText(context, renewal.newExpiryOn)}',
                            '${renewal.previousExpiryOn == null ? 'মেয়াদ ছিল না' : documentDateText(context, renewal.previousExpiryOn)}'
                                ' → '
                                '${documentDateText(context, renewal.newExpiryOn)}',
                          ),
                          if (renewal.note != null) renewal.note!,
                        ].join('\n'),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
            ],
          );
        },
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 140,
            child: Text(
              label,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.outline,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
