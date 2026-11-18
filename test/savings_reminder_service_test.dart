import 'package:flutter_test/flutter_test.dart';
import 'package:my_life_os/features/finance/data/savings_reminder_service.dart';
import 'package:my_life_os/features/finance/domain/savings_goal.dart';
import 'package:my_life_os/features/finance/domain/savings_reminder_plan.dart';
import 'package:my_life_os/features/settings/domain/savings_reminder_settings.dart';
import 'package:my_life_os/shared/services/reminder_scheduler.dart';

class FakeStore implements SavingsReminderSettingsStore {
  SavingsReminderSettings value = const SavingsReminderSettings();
  @override
  Future<SavingsReminderSettings> getSavingsReminders() async => value;
  @override
  Future<void> saveSavingsRemindersEnabled(bool enabled) async =>
      value = value.copyWith(enabled: enabled);
  @override
  Future<void> saveSavingsReminderTime(int hour, int minute) async =>
      value = value.copyWith(hour: hour, minute: minute);
}

class FakeScheduler implements ReminderScheduler {
  ReminderPermission current = ReminderPermission.granted;
  ReminderPermission onRequest = ReminderPermission.granted;
  final Map<int, ReminderRequest> scheduled = {};

  @override
  Future<void> initialize() async {}
  @override
  Future<ReminderPermission> permission() async => current;
  @override
  Future<ReminderPermission> requestPermission() async {
    current = onRequest;
    return current;
  }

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
  late FakeStore store;
  late FakeScheduler scheduler;
  late List<SavingsGoal> goals;
  late SavingsReminderService service;

  setUp(() {
    store = FakeStore();
    scheduler = FakeScheduler();
    goals = [
      const SavingsGoal(
        id: 1,
        name: 'House',
        targetMinor: 30000,
        savedMinor: 0,
        targetDate: '2026-12-31',
      ),
    ];
    service = SavingsReminderService(
      settings: store,
      loadGoals: () async => goals,
      scheduler: scheduler,
      now: () => DateTime(2026, 11, 17, 8, 0),
    );
  });

  test('turning ON schedules the reminders at the saved time', () async {
    final result = await service.setEnabled(true);
    expect(result, ReminderSyncResult.scheduled);
    expect(store.value.enabled, isTrue);
    expect(scheduler.scheduled, isNotEmpty);
    expect(scheduler.scheduled.values.every((r) => r.hour == 9 && r.minute == 0), isTrue);
  });

  test('turning OFF cancels every savings reminder', () async {
    await service.setEnabled(true);
    final result = await service.setEnabled(false);
    expect(result, ReminderSyncResult.off);
    expect(store.value.enabled, isFalse);
    expect(scheduler.scheduled, isEmpty);
  });

  test('permission denied keeps the setting OFF and schedules nothing', () async {
    scheduler.current = ReminderPermission.denied;
    scheduler.onRequest = ReminderPermission.denied;
    final result = await service.setEnabled(true);
    expect(result, ReminderSyncResult.permissionDenied);
    expect(store.value.enabled, isFalse);
    expect(scheduler.scheduled, isEmpty);
  });

  test('changing the time reschedules without duplicates', () async {
    await service.setEnabled(true);
    final countBefore = scheduler.scheduled.length;
    await service.setTime(20, 30);
    expect(scheduler.scheduled.length, countBefore);
    expect(scheduler.scheduled.values.every((r) => r.hour == 20 && r.minute == 30), isTrue);
    expect(store.value.timeKey, '20:30');
  });

  test('sync many times never creates duplicates', () async {
    await service.setEnabled(true);
    final count = scheduler.scheduled.length;
    await Future.wait([service.sync(), service.sync(), service.sync()]);
    expect(scheduler.scheduled.length, count);
  });

  test('a goal change updates the amount in the reminder', () async {
    await service.setEnabled(true);
    final before = scheduler.scheduled[SavingsReminderPlanner.baseId]!.title;
    goals = [
      const SavingsGoal(
        id: 1,
        name: 'House',
        targetMinor: 30000,
        savedMinor: 20000,
        targetDate: '2026-12-31',
      ),
    ];
    await service.sync();
    final after = scheduler.scheduled[SavingsReminderPlanner.baseId]!.title;
    expect(after, isNot(before));
  });

  test('when no goal needs saving, nothing stays scheduled', () async {
    await service.setEnabled(true);
    goals = [
      const SavingsGoal(
        id: 1,
        name: 'House',
        targetMinor: 30000,
        savedMinor: 30000,
        targetDate: '2026-12-31',
      ),
    ];
    await service.sync();
    expect(scheduler.scheduled, isEmpty);
  });

  test('permission taken away later cancels the reminders', () async {
    await service.setEnabled(true);
    scheduler.current = ReminderPermission.denied;
    final result = await service.sync();
    expect(result, ReminderSyncResult.permissionDenied);
    expect(scheduler.scheduled, isEmpty);
  });
}
