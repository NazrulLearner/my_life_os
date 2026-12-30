import '../../../core/utils/app_dates.dart';
import '../../../core/utils/money.dart';
import '../../../shared/services/reminder_scheduler.dart';
import 'bill.dart';

/// Decides WHAT the bill due notifications say and WHEN.
///
/// One reminder per active bill, for its earliest unpaid period
/// (the one Mark paid offers first), at 9 AM on
/// (due date - remind_days_before). When that day has already
/// passed — the bill was added inside its reminder window, or it
/// is already overdue — the reminder is planned for the next
/// 9 AM instead of never: each app-open sync re-plans it, so it
/// repeats daily until the period is paid or the bill is
/// deactivated. Paying the earliest period moves the reminder to
/// the next period on the next sync. Inactive bills and paid
/// periods never remind.
///
/// Like the other reminder kinds this uses a fixed id range
/// (950000-950049; savings 910000+, tasks 920000+, recurring
/// 930000+, documents 940000+): every sync cancels the whole
/// range and schedules again, so adding, editing, paying,
/// deactivating, deleting or restoring a backup can never leave
/// a stale reminder behind.
class BillReminderPlanner {
  BillReminderPlanner._();

  static const int baseId = 950000;
  static const int maxScheduled = 50;
  static const int reminderHour = 9;

  static const String channelId = 'bill_reminders';
  static const String channelName = 'Bill due reminders';
  static const String channelDescription =
      'A reminder before a bill (rent, internet, ...) is due.';

  static List<int> get allIds => [
    for (var i = 0; i < maxScheduled; i++) baseId + i,
  ];

  /// The notifications to schedule as of [now], soonest first.
  static List<ReminderRequest> plan({
    required BillOverview overview,
    required DateTime now,
  }) {
    final today = AppDates.toDb(now);
    final upcoming = <({Bill bill, BillOccurrence occurrence, DateTime at})>[];
    for (final bill in overview.bills) {
      final occurrence = earliestUnpaidOccurrence(
        bill,
        overview.payments,
        today,
      );
      if (occurrence == null) continue; // inactive bill
      final remindOn = AppDates.addDays(
        occurrence.dueOn,
        -bill.remindDaysBefore,
      );
      var day = AppDates.fromDb(remindOn);
      var at = DateTime(day.year, day.month, day.day, reminderHour);
      if (!at.isAfter(now)) {
        // The reminder day already passed: remind at the next
        // 9 AM (today if still ahead, else tomorrow). Unlike a
        // document expiry, an overdue bill can still be paid, so
        // there is no cut-off at the due date.
        at = now.hour < reminderHour
            ? DateTime(now.year, now.month, now.day, reminderHour)
            : DateTime(now.year, now.month, now.day + 1, reminderHour);
        day = at;
      }
      upcoming.add((bill: bill, occurrence: occurrence, at: at));
    }
    upcoming.sort((a, b) {
      final byTime = a.at.compareTo(b.at);
      return byTime != 0 ? byTime : a.bill.id.compareTo(b.bill.id);
    });
    return [
      for (final (index, entry) in upcoming.take(maxScheduled).indexed)
        ReminderRequest(
          id: baseId + index,
          date: AppDates.toDb(entry.at),
          hour: reminderHour,
          minute: 0,
          title: 'Bill due reminder',
          body: _body(entry.bill, entry.occurrence, today),
          channelId: channelId,
          channelName: channelName,
          channelDescription: channelDescription,
        ),
    ];
  }

  static String _body(Bill bill, BillOccurrence occurrence, String today) {
    final dueText = AppDates.display(AppDates.fromDb(occurrence.dueOn));
    final amount = bill.expectedMinor;
    final amountText = amount == null
        ? ''
        : ' of ${Money.format(amount, currency: bill.currencyCode)}';
    final overdue = occurrence.dueOn.compareTo(today) < 0;
    return overdue
        ? '${bill.name} bill$amountText was due $dueText and is '
              'still unpaid. Open My Life OS to mark it paid.'
        : '${bill.name} bill$amountText is due $dueText. '
              'Open My Life OS to mark it paid.';
  }
}
