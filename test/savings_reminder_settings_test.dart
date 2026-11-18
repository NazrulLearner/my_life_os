import 'package:flutter_test/flutter_test.dart';
import 'package:my_life_os/features/settings/domain/savings_reminder_settings.dart';

void main() {
  test('defaults are off at 9:00 AM', () {
    final settings = SavingsReminderSettings.fromSaved();
    expect(settings.enabled, isFalse);
    expect(settings.timeKey, '09:00');
    expect(settings.timeLabel, '9:00 AM');
  });

  test('reads saved values', () {
    final settings = SavingsReminderSettings.fromSaved(
      enabledText: '1',
      timeText: '21:05',
    );
    expect(settings.enabled, isTrue);
    expect(settings.hour, 21);
    expect(settings.minute, 5);
    expect(settings.timeLabel, '9:05 PM');
  });

  test('broken saved times fall back to the default', () {
    for (final bad in ['24:00', '9:00', '09:60', 'abc', '', '09:0']) {
      expect(SavingsReminderSettings.parseTime(bad), isNull, reason: bad);
      expect(SavingsReminderSettings.fromSaved(timeText: bad).timeKey, '09:00');
    }
  });

  test('12-hour display edge cases', () {
    expect(SavingsReminderSettings.displayTime(0, 5), '12:05 AM');
    expect(SavingsReminderSettings.displayTime(12, 0), '12:00 PM');
    expect(SavingsReminderSettings.displayTime(13, 30), '1:30 PM');
  });
}
