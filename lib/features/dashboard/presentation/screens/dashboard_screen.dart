import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/constants/app_constants.dart';
import '../providers/database_status_provider.dart';
import '../widgets/status_card.dart';

/// Home screen. For now it only proves that the database works.
/// In later phases it will show your real finance, tasks and goals.
class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(databaseStatusProvider);

    return Scaffold(
      appBar: AppBar(title: const Text(AppConstants.appName)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          status.when(
            loading: () => const Padding(
              padding: EdgeInsets.all(32),
              child: Center(child: CircularProgressIndicator()),
            ),
            error: (error, _) => StatusCard(
              title: 'Database problem',
              icon: Icons.error_outline,
              lines: ['$error'],
            ),
            data: (data) => StatusCard(
              title: 'Foundation ready',
              icon: Icons.check_circle_outline,
              lines: [
                'Database version: ${data.schemaVersion}',
                'Currency: ${data.currency}',
                'Categories loaded: ${data.categoryCount}',
                'Accounts: ${data.accountCount}',
              ],
            ),
          ),
        ],
      ),
    );
  }
}
