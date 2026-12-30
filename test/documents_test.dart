import 'package:flutter_test/flutter_test.dart';
import 'package:my_life_os/features/documents/data/document_reminder_service.dart';
import 'package:my_life_os/features/documents/domain/document_reminder_plan.dart';
import 'package:my_life_os/features/documents/domain/life_document.dart';
import 'package:my_life_os/shared/services/reminder_scheduler.dart';

// Document & expiry rules: status is derived from the expiry
// date (never stored), numbers are masked to the last 4, the
// list sorts soonest-expiry first with no-expiry last, renewals
// must move the expiry forward, and reminders land at 9 AM on
// expiry minus remind-days (or the next 9 AM when that day has
// already passed but the document has not expired yet).

const today = '2026-12-28';

LifeDocument doc({
  int id = 1,
  String title = 'My QID',
  DocumentType type = DocumentType.qid,
  String? typeLabel,
  String holder = 'Mohammed',
  String? number,
  String? issuedOn,
  String? expiryOn,
  int remindDays = 30,
}) {
  return LifeDocument(
    id: id,
    title: title,
    type: type,
    typeLabel: typeLabel,
    holderName: holder,
    documentNumber: number,
    issuedOn: issuedOn,
    expiryOn: expiryOn,
    remindDaysBefore: remindDays,
  );
}

class FakeScheduler implements ReminderScheduler {
  ReminderPermission current = ReminderPermission.granted;
  final Map<int, ReminderRequest> scheduled = {};

  @override
  Future<void> initialize() async {}
  @override
  Future<ReminderPermission> permission() async => current;
  @override
  Future<ReminderPermission> requestPermission() async => current;

  @override
  Future<void> cancel(Iterable<int> ids) async {
    for (final id in ids) {
      scheduled.remove(id);
    }
  }

  @override
  Future<void> schedule(List<ReminderRequest> requests) async {
    for (final request in requests) {
      scheduled[request.id] = request; // same id replaces
    }
  }
}

void main() {
  group('status derivation', () {
    test('expired is before today, boundaries are inclusive', () {
      expect(documentStatus('2026-12-27', today), DocumentStatus.expired);
      expect(documentStatus('2026-12-28', today), DocumentStatus.dueWithin7);
      expect(documentStatus('2027-01-04', today), DocumentStatus.dueWithin7);
      expect(documentStatus('2027-01-05', today), DocumentStatus.dueWithin30);
      expect(documentStatus('2027-01-27', today), DocumentStatus.dueWithin30);
      expect(documentStatus('2027-01-28', today), DocumentStatus.ok);
      expect(documentStatus(null, today), DocumentStatus.noExpiry);
    });

    test('days until expiry and attention flag', () {
      final expired = doc(expiryOn: '2026-12-20');
      expect(expired.daysUntilExpiry(today), -8);
      expect(expired.needsAttentionOn(today), isTrue);
      expect(doc(expiryOn: '2027-06-01').needsAttentionOn(today), isFalse);
      expect(doc().daysUntilExpiry(today), isNull);
      expect(doc().needsAttentionOn(today), isFalse);
    });
  });

  group('masking', () {
    test('only the last 4 are shown', () {
      expect(maskDocumentNumber('28212345678'), '•••• 5678');
      expect(maskDocumentNumber('AB12345'), '•••• 2345');
    });

    test('short numbers are fully hidden, blank is null', () {
      expect(maskDocumentNumber('1234'), '••••');
      expect(maskDocumentNumber('12'), '••••');
      expect(maskDocumentNumber(''), isNull);
      expect(maskDocumentNumber('   '), isNull);
      expect(maskDocumentNumber(null), isNull);
      expect(doc(number: ' 28212345678 ').maskedNumber, '•••• 5678');
    });
  });

  group('sorting, search and filter', () {
    final items = [
      doc(id: 1, title: 'No expiry paper'),
      doc(id: 2, title: 'Passport', expiryOn: '2028-01-01'),
      doc(id: 3, title: 'Old QID', expiryOn: '2026-01-01'),
      doc(
        id: 4,
        title: 'Wife health card',
        type: DocumentType.healthCard,
        holder: 'Fatema',
        expiryOn: '2027-01-10',
      ),
    ];

    test('expired first, then soonest, no-expiry last', () {
      expect(sortDocuments(items).map((d) => d.id), [3, 4, 2, 1]);
    });

    test('search matches title, holder and type', () {
      expect(
        visibleDocuments(items, today: today, query: 'fatema').map((d) => d.id),
        [4],
      );
      expect(
        visibleDocuments(items, today: today, query: 'health').map((d) => d.id),
        [4],
      );
      expect(
        visibleDocuments(
          items,
          today: today,
          query: 'passport',
        ).map((d) => d.id),
        [2],
      );
      expect(visibleDocuments(items, today: today, query: 'zzz'), isEmpty);
    });

    test('status filter combines with sorting', () {
      expect(
        visibleDocuments(
          items,
          today: today,
          status: DocumentStatus.expired,
        ).map((d) => d.id),
        [3],
      );
      expect(
        visibleDocuments(
          items,
          today: today,
          status: DocumentStatus.ok,
        ).map((d) => d.id),
        [2],
      );
    });

    test('summary counts and badge attention count', () {
      final summary = DocumentSummary.from(items, today);
      expect(summary.expired, 1);
      expect(summary.dueWithin7, 0);
      expect(summary.dueWithin30, 1);
      expect(summary.ok, 1);
      expect(summary.noExpiry, 1);
      expect(summary.total, 4);
      expect(summary.attentionCount, 2);
    });
  });

  group('input validation', () {
    DocumentInput check({
      String title = 'My QID',
      DocumentType type = DocumentType.qid,
      String? typeLabel,
      String holder = 'Mohammed',
      String? issuedOn,
      String? expiryOn,
      int remindDays = 30,
    }) {
      return DocumentInput.check(
        title: title,
        type: type,
        typeLabel: typeLabel,
        holderName: holder,
        issuedOn: issuedOn,
        expiryOn: expiryOn,
        remindDaysBefore: remindDays,
      );
    }

    test('title and holder are required, values are cleaned', () {
      expect(() => check(title: '  '), throwsArgumentError);
      expect(() => check(holder: ''), throwsArgumentError);
      final input = check(title: '  My QID ', holder: ' Mohammed ');
      expect(input.title, 'My QID');
      expect(input.holderName, 'Mohammed');
    });

    test('other needs a label; presets store no label', () {
      expect(() => check(type: DocumentType.other), throwsArgumentError);
      final custom = check(
        type: DocumentType.other,
        typeLabel: ' Birth certificate ',
      );
      expect(custom.typeLabel, 'Birth certificate');
      expect(check(typeLabel: 'ignored').typeLabel, isNull);
    });

    test('expiry cannot be before issue; dates must be real', () {
      expect(
        () => check(issuedOn: '2026-01-10', expiryOn: '2026-01-09'),
        throwsArgumentError,
      );
      expect(
        check(issuedOn: '2026-01-10', expiryOn: '2026-01-10').expiryOn,
        '2026-01-10',
      );
      expect(() => check(expiryOn: '2026-02-30'), throwsArgumentError);
      expect(() => check(issuedOn: 'not-a-date'), throwsArgumentError);
    });

    test('remind days range is 0..365', () {
      expect(() => check(remindDays: -1), throwsArgumentError);
      expect(() => check(remindDays: 366), throwsArgumentError);
      expect(check(remindDays: 0).remindDaysBefore, 0);
      expect(check(remindDays: 365).remindDaysBefore, 365);
    });
  });

  group('renewal validation', () {
    test('new expiry must be after the previous expiry', () {
      expect(
        () => DocumentInput.checkRenewal(
          previousExpiryOn: '2027-01-01',
          issuedOn: null,
          newExpiryOn: '2027-01-01',
        ),
        throwsArgumentError,
      );
      expect(
        () => DocumentInput.checkRenewal(
          previousExpiryOn: '2027-01-01',
          issuedOn: null,
          newExpiryOn: '2026-06-01',
        ),
        throwsArgumentError,
      );
      expect(
        DocumentInput.checkRenewal(
          previousExpiryOn: '2027-01-01',
          issuedOn: null,
          newExpiryOn: '2028-01-01',
          note: '  renewed at office ',
        ),
        'renewed at office',
      );
    });

    test('renewing a no-expiry document and issue-date guard', () {
      expect(
        DocumentInput.checkRenewal(
          previousExpiryOn: null,
          issuedOn: '2026-01-01',
          newExpiryOn: '2027-01-01',
        ),
        isNull,
      );
      expect(
        () => DocumentInput.checkRenewal(
          previousExpiryOn: null,
          issuedOn: '2026-01-01',
          newExpiryOn: '2025-01-01',
        ),
        throwsArgumentError,
      );
    });
  });

  group('reminder plan', () {
    final now = DateTime(2026, 12, 28, 8, 0);

    test('schedules at 9 AM, remind-days before expiry', () {
      final requests = DocumentReminderPlanner.plan(
        documents: [doc(expiryOn: '2027-02-15', remindDays: 30)],
        now: now,
      );
      expect(requests, hasLength(1));
      expect(requests.single.id, DocumentReminderPlanner.baseId);
      expect(requests.single.date, '2027-01-16');
      expect(requests.single.hour, 9);
      expect(requests.single.channelId, 'document_reminders');
      expect(requests.single.body, contains('My QID'));
      expect(requests.single.body, contains('15 Feb 2027'));
    });

    test('never includes the document number', () {
      final requests = DocumentReminderPlanner.plan(
        documents: [doc(number: '28212345678', expiryOn: '2027-02-15')],
        now: now,
      );
      expect(requests.single.body, isNot(contains('5678')));
      expect(requests.single.body, isNot(contains('2821')));
    });

    test('reminder day passed but not expired: next 9 AM', () {
      // Added 10 days before expiry with a 30-day reminder:
      // the reminder day is gone, so remind tomorrow 9 AM
      // (now is after 9 AM today in this case).
      final requests = DocumentReminderPlanner.plan(
        documents: [doc(expiryOn: '2027-01-07', remindDays: 30)],
        now: DateTime(2026, 12, 28, 15, 0),
      );
      expect(requests.single.date, '2026-12-29');
      // Before 9 AM, the reminder is today 9 AM.
      final morning = DocumentReminderPlanner.plan(
        documents: [doc(expiryOn: '2027-01-07', remindDays: 30)],
        now: now,
      );
      expect(morning.single.date, '2026-12-28');
    });

    test('expired and no-expiry documents get no reminder', () {
      final requests = DocumentReminderPlanner.plan(
        documents: [
          doc(id: 1, expiryOn: '2026-12-01'),
          doc(id: 2),
          // Expires today and 9 AM has passed: nothing after
          // the expiry date is scheduled.
          doc(id: 3, expiryOn: today, remindDays: 0),
        ],
        now: DateTime(2026, 12, 28, 15, 0),
      );
      expect(requests, isEmpty);
    });

    test('soonest first, ids stay inside the document range', () {
      final requests = DocumentReminderPlanner.plan(
        documents: [
          doc(id: 1, expiryOn: '2027-06-01', remindDays: 30),
          doc(id: 2, expiryOn: '2027-02-01', remindDays: 30),
        ],
        now: now,
      );
      expect(requests.map((r) => r.date), ['2027-01-02', '2027-05-02']);
      expect(
        requests.every(
          (r) =>
              r.id >= DocumentReminderPlanner.baseId &&
              r.id <
                  DocumentReminderPlanner.baseId +
                      DocumentReminderPlanner.maxScheduled,
        ),
        isTrue,
      );
      expect(
        DocumentReminderPlanner.allIds.first,
        DocumentReminderPlanner.baseId,
      );
      expect(
        DocumentReminderPlanner.allIds.last,
        DocumentReminderPlanner.baseId +
            DocumentReminderPlanner.maxScheduled -
            1,
      );
    });
  });

  group('reminder service', () {
    test('sync replaces stale reminders; denied cancels all', () async {
      final scheduler = FakeScheduler();
      var documents = [doc(expiryOn: '2027-02-15', remindDays: 30)];
      final service = DocumentReminderService(
        loadDocuments: () async => documents,
        scheduler: scheduler,
        now: () => DateTime(2026, 12, 28, 8, 0),
      );
      await service.sync();
      expect(scheduler.scheduled, hasLength(1));

      // Renewed far into the future: the old reminder date is
      // replaced, not duplicated.
      documents = [doc(expiryOn: '2028-02-15', remindDays: 30)];
      await service.sync();
      expect(scheduler.scheduled, hasLength(1));
      expect(scheduler.scheduled.values.single.date, '2028-01-16');

      // Deleted: nothing remains scheduled.
      documents = [];
      await service.sync();
      expect(scheduler.scheduled, isEmpty);

      // Permission denied: old reminders are cancelled.
      documents = [doc(expiryOn: '2027-02-15', remindDays: 30)];
      await service.sync();
      expect(scheduler.scheduled, hasLength(1));
      scheduler.current = ReminderPermission.denied;
      await service.sync();
      expect(scheduler.scheduled, isEmpty);
    });
  });
}
