import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/i18n/language_scope.dart';
import '../../../../core/theme/finance_colors.dart';
import '../../../../core/utils/app_dates.dart';
import '../../../../core/utils/error_text.dart';
import '../../../../routing/app_routes.dart';
import '../../domain/life_document.dart';
import '../providers/document_provider.dart';
import '../widgets/document_widgets.dart';
import '../widgets/renew_document_sheet.dart';

/// Documents: QID, passport, health card and other papers, with
/// expiry status, search and status filters. Sorted by expiry,
/// so whatever needs attention is at the top. Document numbers
/// are only ever shown masked (last 4).
class DocumentsScreen extends ConsumerStatefulWidget {
  const DocumentsScreen({super.key});

  @override
  ConsumerState<DocumentsScreen> createState() => _DocumentsScreenState();
}

class _DocumentsScreenState extends ConsumerState<DocumentsScreen> {
  final _searchController = TextEditingController();
  String _query = '';
  DocumentStatus? _filter;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _open(String route, {Object? extra}) async {
    await context.push(route, extra: extra);
    if (mounted) refreshDocumentsData(ref);
  }

  Future<void> _renew(LifeDocument document) async {
    final saved = await showRenewDocumentSheet(context, document);
    if (!mounted) return;
    if (saved) {
      refreshDocumentsData(ref);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.tr('Renewal saved', 'নবায়ন সেভ হয়েছে')),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final documents = ref.watch(documentsProvider);
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('Documents', 'নথিপত্র'))),
      body: documents.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => _ErrorState(
          message: context.tr(
            ErrorText.friendly(error, action: 'load your documents'),
            'নথিপত্র লোড করা যায়নি। আবার চেষ্টা করুন।',
          ),
          onRetry: () => ref.invalidate(documentsProvider),
        ),
        data: (items) {
          if (items.isEmpty) {
            return _EmptyState(onAdd: () => _open(AppRoutes.documentForm));
          }
          final today = AppDates.today();
          final summary = DocumentSummary.from(items, today);
          final visible = visibleDocuments(
            items,
            today: today,
            query: _query,
            status: _filter,
          );
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
            children: [
              _SummaryCard(summary: summary),
              const SizedBox(height: 12),
              TextField(
                controller: _searchController,
                decoration: InputDecoration(
                  hintText: context.tr(
                    'Search title, holder or type',
                    'শিরোনাম, নাম বা ধরন খুঁজুন',
                  ),
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: _query.isEmpty
                      ? null
                      : IconButton(
                          icon: const Icon(Icons.close),
                          tooltip: context.tr('Clear search', 'খোঁজা মুছুন'),
                          onPressed: () {
                            _searchController.clear();
                            setState(() => _query = '');
                          },
                        ),
                  border: const OutlineInputBorder(),
                ),
                onChanged: (value) => setState(() => _query = value),
              ),
              const SizedBox(height: 12),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _FilterChip(
                      label: context.tr('All', 'সব'),
                      selected: _filter == null,
                      onSelected: () => setState(() => _filter = null),
                    ),
                    _FilterChip(
                      label: context.tr('Expired', 'মেয়াদ শেষ'),
                      count: summary.expired,
                      selected: _filter == DocumentStatus.expired,
                      onSelected: () =>
                          setState(() => _filter = DocumentStatus.expired),
                    ),
                    _FilterChip(
                      label: context.tr('Within 7 days', '৭ দিনের মধ্যে'),
                      count: summary.dueWithin7,
                      selected: _filter == DocumentStatus.dueWithin7,
                      onSelected: () =>
                          setState(() => _filter = DocumentStatus.dueWithin7),
                    ),
                    _FilterChip(
                      label: context.tr('Within 30 days', '৩০ দিনের মধ্যে'),
                      count: summary.dueWithin30,
                      selected: _filter == DocumentStatus.dueWithin30,
                      onSelected: () =>
                          setState(() => _filter = DocumentStatus.dueWithin30),
                    ),
                    _FilterChip(
                      label: context.tr('OK', 'ঠিক আছে'),
                      count: summary.ok,
                      selected: _filter == DocumentStatus.ok,
                      onSelected: () =>
                          setState(() => _filter = DocumentStatus.ok),
                    ),
                    _FilterChip(
                      label: context.tr('No expiry', 'মেয়াদ নেই'),
                      count: summary.noExpiry,
                      selected: _filter == DocumentStatus.noExpiry,
                      onSelected: () =>
                          setState(() => _filter = DocumentStatus.noExpiry),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              if (visible.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 32, 16, 16),
                  child: Column(
                    children: [
                      Icon(
                        Icons.search_off_outlined,
                        size: 48,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        context.tr('Nothing matches', 'কিছু মেলেনি'),
                        style: Theme.of(context).textTheme.titleLarge,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        context.tr(
                          'No document matches this search and filter.',
                          'এই খোঁজা ও ফিল্টারে কোনো নথি মেলেনি।',
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                )
              else
                for (final document in visible) ...[
                  _DocumentTile(
                    document: document,
                    today: today,
                    onTap: () =>
                        _open(AppRoutes.documentDetail, extra: document.id),
                    onRenew: document.expiryOn == null
                        ? null
                        : () => _renew(document),
                  ),
                  const SizedBox(height: 8),
                ],
            ],
          );
        },
      ),
      floatingActionButton: FloatingActionButton(
        shape: const CircleBorder(),
        tooltip: context.tr('Add document', 'নথি যোগ করুন'),
        onPressed: () => _open(AppRoutes.documentForm),
        child: const Icon(Icons.add),
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.selected,
    required this.onSelected,
    this.count,
  });

  final String label;
  final int? count;
  final bool selected;
  final VoidCallback onSelected;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: FilterChip(
        label: Text(count == null ? label : '$label ($count)'),
        selected: selected,
        onSelected: (_) => onSelected(),
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({required this.summary});

  final DocumentSummary summary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FinanceColors.of(context);
    final attention = summary.attentionCount;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Icon(
              attention > 0
                  ? Icons.warning_amber_outlined
                  : Icons.check_circle_outline,
              color: attention > 0 ? colors.upcoming : colors.income,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                attention > 0
                    ? context.tr(
                        '$attention document(s) expired or expiring '
                            'within 30 days'
                            '${summary.expired > 0 ? ' (${summary.expired} already expired)' : ''}.',
                        '$attentionটি নথির মেয়াদ শেষ বা ৩০ দিনের মধ্যে '
                            'শেষ হবে'
                            '${summary.expired > 0 ? ' (${summary.expired}টির ইতিমধ্যে শেষ)' : ''}।',
                      )
                    : context.tr(
                        'All ${summary.total} document(s) are fine. '
                            'Nothing expires within 30 days.',
                        'সব ${summary.total}টি নথি ঠিক আছে। '
                            '৩০ দিনের মধ্যে কোনোটির মেয়াদ শেষ হবে না।',
                      ),
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DocumentTile extends StatelessWidget {
  const _DocumentTile({
    required this.document,
    required this.today,
    required this.onTap,
    required this.onRenew,
  });

  final LifeDocument document;
  final String today;
  final VoidCallback onTap;
  final VoidCallback? onRenew;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final masked = document.maskedNumber;
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CircleAvatar(
                backgroundColor: theme.colorScheme.primaryContainer,
                foregroundColor: theme.colorScheme.onPrimaryContainer,
                child: Icon(documentTypeIcon(document.type)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      document.title,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${documentTypeLabel(context, document)} · '
                      '${document.holderName}',
                      style: theme.textTheme.bodyMedium,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      document.expiryOn == null
                          ? context.tr(
                              'No expiry date',
                              'মেয়াদ শেষের তারিখ নেই',
                            )
                          : context.tr(
                              'Expires '
                                  '${documentDateText(context, document.expiryOn)}',
                              'মেয়াদ শেষ '
                                  '${documentDateText(context, document.expiryOn)}',
                            ),
                      style: theme.textTheme.bodySmall,
                    ),
                    if (masked != null)
                      Text(
                        masked,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.outline,
                        ),
                      ),
                    const SizedBox(height: 8),
                    DocumentStatusChip(document: document, today: today),
                  ],
                ),
              ),
              if (onRenew != null)
                IconButton(
                  icon: const Icon(Icons.autorenew),
                  tooltip: context.tr('Renew', 'নবায়ন করুন'),
                  onPressed: onRenew,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.onAdd});

  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.badge_outlined,
              size: 56,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(height: 16),
            Text(
              context.tr('No documents yet', 'এখনো কোনো নথি নেই'),
              style: theme.textTheme.titleLarge,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              context.tr(
                'QID, passport, health card, driving licence, '
                    'contract, visa — keep their expiry dates here '
                    'and the app will remind you before they expire. '
                    'Document numbers are shown masked.',
                'কিউআইডি, পাসপোর্ট, হেলথ কার্ড, ড্রাইভিং লাইসেন্স, '
                    'চুক্তি, ভিসা — মেয়াদ শেষের তারিখ এখানে রাখুন, '
                    'মেয়াদ শেষের আগে অ্যাপ মনে করিয়ে দেবে। '
                    'নথির নম্বর ঢাকা অবস্থায় দেখানো হয়।',
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: onAdd,
              icon: const Icon(Icons.add),
              label: Text(context.tr('Add document', 'নথি যোগ করুন')),
            ),
          ],
        ),
      ),
    );
  }
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            OutlinedButton(
              onPressed: onRetry,
              child: Text(context.tr('Try again', 'আবার চেষ্টা করুন')),
            ),
          ],
        ),
      ),
    );
  }
}
