import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/database/database_providers.dart';
import '../../../finance/presentation/providers/savings_reminder_provider.dart';
import '../../data/document_reminder_service.dart';
import '../../data/document_repository.dart';
import '../../domain/life_document.dart';

/// Gives screens the documents repository.
final documentRepositoryProvider = Provider<DocumentRepository>((ref) {
  return DocumentRepository(ref.watch(appDatabaseProvider));
});

/// All documents, soonest expiry first. autoDispose: read fresh
/// every time a screen (or the More badge) opens.
final documentsProvider = FutureProvider.autoDispose<List<LifeDocument>>((ref) {
  return ref.watch(documentRepositoryProvider).getDocuments();
});

/// One document with its renewal history, by document id.
final documentDetailProvider = FutureProvider.autoDispose
    .family<DocumentDetail?, int>((ref, id) {
      return ref.watch(documentRepositoryProvider).getDetail(id);
    });

final documentReminderServiceProvider = Provider<DocumentReminderService>((
  ref,
) {
  final repository = ref.watch(documentRepositoryProvider);
  return DocumentReminderService(
    loadDocuments: repository.getDocuments,
    // The one shared notification system (also used by
    // savings/tasks/recurring).
    scheduler: ref.watch(reminderSchedulerProvider),
  );
});

/// Call after ANY document change: reload the list/detail and
/// re-plan the expiry reminder notifications. Reminder sync
/// runs in the background and NEVER throws: a notification
/// problem must not break saving a document.
void refreshDocumentsData(WidgetRef ref) {
  ref.invalidate(documentsProvider);
  ref.invalidate(documentDetailProvider);
  syncDocumentReminders(ref.read(documentReminderServiceProvider));
}

void syncDocumentReminders(DocumentReminderService service) {
  service.sync().catchError((Object error) {
    debugPrint('Document reminder sync failed: $error');
  });
}
