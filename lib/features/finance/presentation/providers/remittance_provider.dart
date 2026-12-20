import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/database/database_providers.dart';
import '../../data/remittance_repository.dart';
import '../../domain/remittance.dart';

/// Gives screens the remittance repository.
final remittanceRepositoryProvider = Provider<RemittanceRepository>((ref) {
  return RemittanceRepository(ref.watch(appDatabaseProvider));
});

/// All remittances, newest sent first.
/// autoDispose: read fresh every time the screen opens.
final remittancesProvider = FutureProvider.autoDispose<List<Remittance>>((ref) {
  return ref.watch(remittanceRepositoryProvider).getRemittances();
});

/// Names sent to before, for suggestions in the form.
final pastReceiversProvider = FutureProvider.autoDispose<List<String>>((ref) {
  return ref.watch(remittanceRepositoryProvider).getPastReceivers();
});
