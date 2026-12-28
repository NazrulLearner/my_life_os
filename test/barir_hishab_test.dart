import 'package:flutter_test/flutter_test.dart';
import 'package:my_life_os/features/dashboard/domain/home_alerts.dart';
import 'package:my_life_os/features/documents/domain/life_document.dart';
import 'package:my_life_os/features/finance/domain/bill.dart';
import 'package:my_life_os/features/finance/domain/budget_month.dart';
import 'package:my_life_os/features/finance/domain/home_ledger.dart';
import 'package:my_life_os/features/work/domain/salary_slip.dart';

// Barir hishab rules: the home (BDT) book derives its balance
// (opening + income − expense), carry-forward is everything
// before the month, an opening entry is balance but never
// income, category/member totals and budget-vs-actual are
// exact, future dates are refused, and a remittance can be
// mirrored only once with its received amount/date/member.

HomeEntry entry({
  int id = 1,
  HomeEntryKind kind = HomeEntryKind.expense,
  String categoryCode = 'bazar',
  String memberName = 'Ammu',
  int amountMinor = 100000,
  String occurredOn = '2026-12-10',
  String? note,
  int? remittanceId,
}) {
  return HomeEntry(
    id: id,
    kind: kind,
    categoryCode: categoryCode,
    memberName: memberName,
    amountMinor: amountMinor,
    occurredOn: occurredOn,
    note: note,
    remittanceId: remittanceId,
  );
}

void main() {
  group('monthly summary and carry-forward', () {
    final entries = [
      // November: opening 50,000.00, income 20,000.00,
      // expense 30,000.00 -> carry into December 40,000.00.
      entry(
        id: 1,
        kind: HomeEntryKind.opening,
        categoryCode: 'opening_balance',
        amountMinor: 5000000,
        occurredOn: '2026-11-01',
      ),
      entry(
        id: 2,
        kind: HomeEntryKind.income,
        categoryCode: 'remittance',
        amountMinor: 2000000,
        occurredOn: '2026-11-05',
        remittanceId: 7,
      ),
      entry(id: 3, amountMinor: 3000000, occurredOn: '2026-11-20'),
      // December: income 25,000.00, bazar 8,000.00, rent 12,000.00.
      entry(
        id: 4,
        kind: HomeEntryKind.income,
        categoryCode: 'remittance',
        amountMinor: 2500000,
        occurredOn: '2026-12-03',
        remittanceId: 8,
      ),
      entry(id: 5, amountMinor: 800000, occurredOn: '2026-12-10'),
      entry(
        id: 6,
        categoryCode: 'rent',
        amountMinor: 1200000,
        occurredOn: '2026-12-01',
      ),
      // January must not leak into December.
      entry(id: 7, amountMinor: 99900, occurredOn: '2027-01-02'),
    ];

    test('carry-forward, income, expense, closing are exact', () {
      final december = HomeMonthSummary.from(entries, BudgetMonth(2026, 12));
      expect(december.carryForwardMinor, 4000000);
      expect(december.incomeMinor, 2500000);
      expect(december.expenseMinor, 2000000);
      expect(december.openingMinor, 0);
      expect(december.netMinor, 500000);
      expect(december.closingMinor, 4500000);
      expect(december.entries.map((e) => e.id), [5, 4, 6]);
    });

    test('first month carries zero and opening is not income', () {
      final november = HomeMonthSummary.from(entries, BudgetMonth(2026, 11));
      expect(november.carryForwardMinor, 0);
      expect(november.openingMinor, 5000000);
      expect(november.incomeMinor, 2000000);
      expect(november.closingMinor, 4000000);
    });

    test('empty month keeps the carried balance', () {
      final february = HomeMonthSummary.from(entries, BudgetMonth(2027, 2));
      expect(february.incomeMinor, 0);
      expect(february.expenseMinor, 0);
      // 40,000.00 + 5,000.00 net December − 999.00 January.
      expect(february.carryForwardMinor, 4400100);
      expect(february.closingMinor, 4400100);
    });

    test('overspending makes the balance negative, never hidden', () {
      final summary = HomeMonthSummary.from([
        entry(amountMinor: 500000, occurredOn: '2026-12-10'),
      ], BudgetMonth(2026, 12));
      expect(summary.closingMinor, -500000);
    });
  });

  group('category and member totals', () {
    final monthEntries = [
      entry(id: 1, amountMinor: 800000, memberName: 'Ammu'),
      entry(id: 2, amountMinor: 200000, memberName: 'ammu'),
      entry(
        id: 3,
        categoryCode: 'rent',
        amountMinor: 1200000,
        memberName: 'Abbu',
      ),
      entry(
        id: 4,
        kind: HomeEntryKind.income,
        categoryCode: 'remittance',
        amountMinor: 2500000,
        memberName: 'Ammu',
        remittanceId: 8,
      ),
      entry(
        id: 5,
        kind: HomeEntryKind.opening,
        categoryCode: 'opening_balance',
        amountMinor: 500000,
        memberName: '',
      ),
    ];

    test('expense by category, biggest first, income excluded', () {
      final breakdown = HomeMonthBreakdown.from(monthEntries);
      expect(
        breakdown.expenseByCategory.map((t) => (t.categoryCode, t.totalMinor)),
        [('rent', 1200000), ('bazar', 1000000)],
      );
    });

    test('member totals merge case-insensitively, keep spelling', () {
      final breakdown = HomeMonthBreakdown.from(monthEntries);
      final ammu = breakdown.byMember.firstWhere((t) => t.memberName == 'Ammu');
      expect(ammu.incomeMinor, 2500000);
      expect(ammu.expenseMinor, 1000000);
      expect(ammu.netMinor, 1500000);
      final noMember = breakdown.byMember.firstWhere(
        (t) => t.memberName.isEmpty,
      );
      expect(noMember.openingMinor, 500000);
      expect(noMember.netMinor, 500000);
    });
  });

  group('budget vs actual', () {
    final budgets = [
      const HomeBudget(
        id: 1,
        categoryCode: 'bazar',
        month: '2026-12',
        amountMinor: 1500000,
      ),
      const HomeBudget(
        id: 2,
        categoryCode: 'rent',
        month: '2026-12',
        amountMinor: 1200000,
      ),
      const HomeBudget(
        id: 3,
        categoryCode: 'gas',
        month: '2026-11',
        amountMinor: 100000,
      ),
    ];
    final monthEntries = [
      entry(id: 1, amountMinor: 1800000), // bazar over budget
      entry(id: 2, categoryCode: 'medicine', amountMinor: 300000),
      entry(
        id: 3,
        kind: HomeEntryKind.income,
        categoryCode: 'remittance',
        amountMinor: 2500000,
      ),
    ];

    test('over-budget, unspent budget and unbudgeted spending', () {
      final lines = homeBudgetLines(
        budgets: budgets,
        monthEntries: monthEntries,
        monthKey: '2026-12',
      );
      // Budgeted first in preset order (bazar, rent), then
      // unbudgeted medicine. November's gas budget is absent.
      expect(lines.map((l) => l.categoryCode), ['bazar', 'rent', 'medicine']);
      final bazar = lines[0];
      expect(bazar.isOverBudget, isTrue);
      expect(bazar.remainingMinor, -300000);
      expect(bazar.fractionUsed, closeTo(1.2, 0.0001));
      final rent = lines[1];
      expect(rent.spentMinor, 0);
      expect(rent.remainingMinor, 1200000);
      expect(rent.isOverBudget, isFalse);
      final medicine = lines[2];
      expect(medicine.hasBudget, isFalse);
      expect(medicine.remainingMinor, isNull);
      expect(medicine.fractionUsed, isNull);
    });

    test('exactly at budget is not over', () {
      final lines = homeBudgetLines(
        budgets: budgets,
        monthEntries: [entry(amountMinor: 1500000)],
        monthKey: '2026-12',
      );
      expect(lines.first.isOverBudget, isFalse);
      expect(lines.first.remainingMinor, 0);
    });
  });

  group('entry input validation', () {
    HomeEntryInput checked({
      HomeEntryKind kind = HomeEntryKind.expense,
      String categoryCode = 'bazar',
      int amountMinor = 1000,
      String occurredOn = '2026-12-28',
    }) {
      return HomeEntryInput.checked(
        kind: kind,
        categoryCode: categoryCode,
        memberName: '  Ammu  ',
        amountMinor: amountMinor,
        occurredOn: occurredOn,
        note: '  weekly  ',
        today: '2026-12-28',
      );
    }

    test('valid input is cleaned', () {
      final input = checked();
      expect(input.memberName, 'Ammu');
      expect(input.note, 'weekly');
    });

    test('future date refused, today allowed', () {
      expect(() => checked(occurredOn: '2026-12-29'), throwsArgumentError);
      expect(checked(occurredOn: '2026-12-28').occurredOn, '2026-12-28');
    });

    test('category must belong to the kind', () {
      expect(() => checked(categoryCode: 'remittance'), throwsArgumentError);
      expect(
        checked(
          kind: HomeEntryKind.income,
          categoryCode: 'remittance',
        ).categoryCode,
        'remittance',
      );
      expect(
        checked(
          kind: HomeEntryKind.opening,
          categoryCode: 'opening_balance',
        ).kind,
        HomeEntryKind.opening,
      );
    });

    test('zero amount and unreal date refused', () {
      expect(() => checked(amountMinor: 0), throwsArgumentError);
      expect(() => checked(occurredOn: '2026-02-30'), throwsArgumentError);
    });
  });

  group('remittance link guard', () {
    HomeRemittanceCandidate candidate({
      int amountReceivedMinor = 2500000,
      String sentOn = '2026-12-01',
      String? receivedOn = '2026-12-03',
      bool isReceived = true,
    }) {
      return HomeRemittanceCandidate(
        remittanceId: 8,
        receiverName: 'Ammu',
        amountReceivedMinor: amountReceivedMinor,
        sentOn: sentOn,
        receivedOn: receivedOn,
        isReceived: isReceived,
      );
    }

    test('entry date is received, else sent', () {
      expect(candidate().entryDate, '2026-12-03');
      expect(
        candidate(receivedOn: null, isReceived: false).entryDate,
        '2026-12-01',
      );
    });

    test('normal candidate can be added', () {
      expect(
        HomeRemittanceLink.refusalReason(candidate(), '2026-12-28'),
        isNull,
      );
      // Not marked received is a warning in the picker, not a
      // refusal: the money may have reached home already.
      expect(
        HomeRemittanceLink.refusalReason(
          candidate(receivedOn: null, isReceived: false),
          '2026-12-28',
        ),
        isNull,
      );
    });

    test('future-dated remittance refused until it arrives', () {
      expect(
        HomeRemittanceLink.refusalReason(
          candidate(sentOn: '2026-12-30', receivedOn: null),
          '2026-12-28',
        ),
        contains('future'),
      );
      expect(
        HomeRemittanceLink.refusalReason(
          candidate(receivedOn: '2027-01-02'),
          '2026-12-28',
        ),
        contains('future'),
      );
    });

    test('mirror change detection covers amount, member, date', () {
      final linked = entry(
        kind: HomeEntryKind.income,
        categoryCode: 'remittance',
        amountMinor: 2500000,
        occurredOn: '2026-12-03',
        remittanceId: 8,
      );
      bool changed({
        int amount = 2500000,
        String receiver = 'Ammu',
        String date = '2026-12-03',
      }) {
        return HomeRemittanceLink.mirrorChanged(
          linked: linked,
          amountReceivedMinor: amount,
          receiverName: receiver,
          entryDate: date,
        );
      }

      expect(changed(), isFalse);
      expect(changed(amount: 2400000), isTrue);
      expect(changed(receiver: 'Abbu'), isTrue);
      expect(changed(date: '2026-12-04'), isTrue);
    });
  });

  group('search and filter', () {
    final entries = [
      entry(id: 1, note: 'Weekly bazar'),
      entry(
        id: 2,
        categoryCode: 'rent',
        memberName: 'Abbu',
        note: 'December rent',
      ),
      entry(
        id: 3,
        kind: HomeEntryKind.income,
        categoryCode: 'remittance',
        memberName: 'Ammu',
      ),
    ];

    test('query matches member, note and category label', () {
      expect(filterHomeEntries(entries, query: 'weekly').single.id, 1);
      expect(filterHomeEntries(entries, query: 'abbu').single.id, 2);
      expect(filterHomeEntries(entries, query: 'rent').single.id, 2);
      expect(filterHomeEntries(entries, query: 'nothing'), isEmpty);
    });

    test('member and category filters narrow exactly', () {
      expect(filterHomeEntries(entries, member: 'ammu').map((e) => e.id), [
        1,
        3,
      ]);
      expect(filterHomeEntries(entries, categoryCode: 'rent').single.id, 2);
    });
  });

  group('home alerts summary', () {
    LifeDocument document(String? expiryOn) {
      return LifeDocument(
        id: 1,
        title: 'QID',
        type: DocumentType.qid,
        holderName: 'Mohammed',
        remindDaysBefore: 30,
        expiryOn: expiryOn,
      );
    }

    test('counts expired/expiring, overdue/due-soon, overdue slips', () {
      final alerts = HomeAlerts.from(
        documents: [
          document('2026-12-01'), // expired
          document('2027-01-10'), // within 30 days
          document('2027-06-01'), // fine
          document(null), // no expiry
        ],
        bills: const BillOverview(bills: [], payments: []),
        salarySlips: [
          const SalarySlip(
            id: 1,
            period: '2026-11',
            employerName: 'ABC',
            expectedMinor: 250000,
            status: SalarySlipStatus.expected,
          ),
          const SalarySlip(
            id: 2,
            period: '2026-12',
            employerName: 'ABC',
            expectedMinor: 250000,
            status: SalarySlipStatus.expected,
          ),
          const SalarySlip(
            id: 3,
            period: '2026-10',
            employerName: 'ABC',
            expectedMinor: 250000,
            actualReceivedMinor: 250000,
            receivedOn: '2026-11-05',
            status: SalarySlipStatus.received,
          ),
        ],
        today: '2026-12-28',
      );
      expect(alerts.documentsExpired, 1);
      expect(alerts.documentsExpiringSoon, 1);
      expect(alerts.billsAttention, 0);
      expect(alerts.salarySlipsOverdue, 1);
      expect(alerts.hasAny, isTrue);
      expect(alerts.totalAttention, 3);
    });

    test('calm day has no alerts', () {
      final alerts = HomeAlerts.from(
        documents: [document('2027-06-01')],
        bills: const BillOverview(bills: [], payments: []),
        salarySlips: const [],
        today: '2026-12-28',
      );
      expect(alerts.hasAny, isFalse);
    });
  });
}
