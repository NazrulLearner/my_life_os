import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/i18n/language_scope.dart';
import '../../../../core/theme/finance_colors.dart';
import '../../../../core/utils/app_dates.dart';
import '../../../../routing/app_routes.dart';
import '../../../documents/domain/life_document.dart';
import '../../../documents/presentation/providers/document_provider.dart';

/// The "More" tab: a short list of places that do not need their own tab.
class MoreScreen extends ConsumerWidget {
  const MoreScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Expiring-soon summary for the Documents tile. While it
    // loads (or if it fails) the tile simply shows its normal
    // subtitle; the Documents screen itself reports errors.
    final documents = ref.watch(documentsProvider).value;
    final summary = documents == null
        ? null
        : DocumentSummary.from(documents, AppDates.today());
    final attention = summary?.attentionCount ?? 0;
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('More', 'আরও'))),
      body: ListView(
        children: [
          ListTile(
            leading: const Icon(Icons.badge_outlined),
            title: Text(context.tr('Documents', 'নথিপত্র')),
            subtitle: Text(
              summary == null || summary.total == 0
                  ? context.tr(
                      'QID, passport and expiry dates',
                      'কিউআইডি, পাসপোর্ট ও মেয়াদ শেষের তারিখ',
                    )
                  : attention > 0
                  ? context.tr(
                      '$attention expired or expiring within 30 days',
                      '$attentionটির মেয়াদ শেষ বা ৩০ দিনের মধ্যে শেষ হবে',
                    )
                  : context.tr(
                      '${summary.total} document(s), all fine',
                      '${summary.total}টি নথি, সব ঠিক আছে',
                    ),
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (attention > 0)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: FinanceColors.of(context).expense,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '$attention',
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                const Icon(Icons.chevron_right),
              ],
            ),
            onTap: () async {
              await context.push(AppRoutes.documents);
              if (context.mounted) refreshDocumentsData(ref);
            },
          ),
          ListTile(
            leading: const Icon(Icons.settings_outlined),
            title: Text(context.tr('Settings', 'সেটিংস')),
            subtitle: Text(
              context.tr('Notifications and preferences', 'নোটিফিকেশন ও পছন্দ'),
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push(AppRoutes.settings),
          ),
        ],
      ),
    );
  }
}
