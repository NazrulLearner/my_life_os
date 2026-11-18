import 'package:flutter_test/flutter_test.dart';
import 'package:my_life_os/features/finance/domain/account.dart';
import 'package:my_life_os/features/finance/domain/account_type.dart';
import 'package:my_life_os/features/finance/domain/savings_goal.dart';

SavingsGoal _goal(int target, int saved, {String? date}) {
  return SavingsGoal(
    id: 1,
    name: 'Emergency fund',
    targetMinor: target,
    savedMinor: saved,
    targetDate: date,
  );
}

void main() {
  group('SavingsGoal progress', () {
    test('remaining, percent and progress', () {
      final goal = _goal(2000000, 500000);
      expect(goal.remainingMinor, 1500000);
      expect(goal.percent, 25);
      expect(goal.progress, closeTo(0.25, 1e-9));
      expect(goal.isCompleted, isFalse);
    });

    test('exactly on target is completed', () {
      final goal = _goal(1000, 1000);
      expect(goal.isCompleted, isTrue);
      expect(goal.remainingMinor, 0);
      expect(goal.percent, 100);
    });

    test('over the target: completed, bar stays full, percent above 100', () {
      final goal = _goal(1000, 1500);
      expect(goal.isCompleted, isTrue);
      expect(goal.remainingMinor, 0);
      expect(goal.progress, 1.0);
      expect(goal.percent, 150);
    });

    test('nothing saved', () {
      final goal = _goal(1000, 0);
      expect(goal.progress, 0.0);
      expect(goal.percent, 0);
      expect(goal.isCompleted, isFalse);
    });

    test('percent uses whole numbers without floating point drift', () {
      expect(_goal(300, 100).percent, 33);
      expect(_goal(300, 200).percent, 66);
    });
  });

  group('SavingsGoal deadline (today = 2026-11-15)', () {
    const today = '2026-11-15';

    test('no date: no days and no label', () {
      final goal = _goal(1000, 0);
      expect(goal.daysLeft(today), isNull);
      expect(goal.deadlineLabel(today), isNull);
      expect(goal.isOverdue(today), isFalse);
    });

    test('days left', () {
      expect(_goal(1000, 0, date: '2026-11-27').deadlineLabel(today), '12 days left');
      expect(_goal(1000, 0, date: '2026-11-16').deadlineLabel(today), '1 day left');
      expect(_goal(1000, 0, date: '2027-01-01').daysLeft(today), 47);
    });

    test('due today', () {
      final goal = _goal(1000, 0, date: today);
      expect(goal.deadlineLabel(today), 'Due today');
      expect(goal.isOverdue(today), isFalse);
    });

    test('overdue', () {
      expect(_goal(1000, 0, date: '2026-11-14').deadlineLabel(today), 'Overdue by 1 day');
      expect(_goal(1000, 0, date: '2026-11-05').deadlineLabel(today), 'Overdue by 10 days');
      expect(_goal(1000, 0, date: '2026-11-05').isOverdue(today), isTrue);
    });

    test('a completed goal is never overdue and has no label', () {
      final goal = _goal(1000, 1000, date: '2026-11-05');
      expect(goal.deadlineLabel(today), isNull);
      expect(goal.isOverdue(today), isFalse);
    });
  });

  group('SavingsAllocation', () {
    test('plus is set aside, minus is taken out', () {
      const setAside = SavingsAllocation(
        id: 1, goalId: 1, accountId: 1, accountName: 'QNB',
        amountMinor: 5000, occurredOn: '2026-11-01',
      );
      const release = SavingsAllocation(
        id: 2, goalId: 1, accountId: 1, accountName: 'QNB',
        amountMinor: -2000, occurredOn: '2026-11-02',
      );
      expect(setAside.isRelease, isFalse);
      expect(setAside.absoluteMinor, 5000);
      expect(release.isRelease, isTrue);
      expect(release.absoluteMinor, 2000);
    });
  });

  group('AccountWithBalance set-aside money', () {
    const account = Account(
      id: 1,
      name: 'QNB',
      type: AccountType.bank,
      currencyCode: 'QAR',
      openingBalanceMinor: 0,
    );

    test('available = balance - set aside', () {
      const item = AccountWithBalance(
        account: account,
        balanceMinor: 100000,
        setAsideMinor: 30000,
      );
      expect(item.availableMinor, 70000);
      expect(item.isOverAllocated, isFalse);
    });

    test('with nothing set aside, available equals the balance', () {
      const item = AccountWithBalance(account: account, balanceMinor: 5000);
      expect(item.setAsideMinor, 0);
      expect(item.availableMinor, 5000);
      expect(item.isOverAllocated, isFalse);
    });

    test('more set aside than the balance is flagged (not blocked)', () {
      const item = AccountWithBalance(
        account: account,
        balanceMinor: 10000,
        setAsideMinor: 25000,
      );
      expect(item.availableMinor, -15000);
      expect(item.isOverAllocated, isTrue);
    });

    test('a negative balance with nothing set aside is not "over-allocated"', () {
      const item = AccountWithBalance(account: account, balanceMinor: -500);
      expect(item.isOverAllocated, isFalse);
    });
  });
}
