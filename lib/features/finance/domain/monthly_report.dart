import 'dart:convert';

import '../../../core/utils/money.dart';
import '../../work/domain/work_entry.dart';
import 'budget_month.dart';
import 'remittance.dart';
import 'transaction_type.dart';

/// One transaction as the monthly report needs it: with the currency of
/// its account (the plain transaction model has none, and currencies
/// must never be added together).
class ReportTransaction {
  const ReportTransaction({
    required this.date,
    required this.type,
    required this.amountMinor,
    required this.currency,
    required this.accountName,
    this.categoryName,
    this.toAccountName,
    this.note,
  });

  /// 'YYYY-MM-DD'.
  final String date;
  final TransactionType type;
  final int amountMinor;
  final String currency;
  final String accountName;
  final String? categoryName;
  final String? toAccountName;
  final String? note;
}

/// One recurring rule's state in the report month.
class ReportRecurringLine {
  const ReportRecurringLine({
    required this.title,
    required this.kind,
    required this.status,
    this.confirmedAmountMinor,
    this.confirmedOn,
    this.currency,
  });

  final String title;
  final TransactionType kind;

  /// 'pending' / 'confirmed' / 'skipped'.
  final String status;
  final int? confirmedAmountMinor;

  /// 'YYYY-MM-DD' of the confirmed transaction.
  final String? confirmedOn;
  final String? currency;
}

/// One savings allocation (set aside / taken back) in the month.
class ReportSavingsLine {
  const ReportSavingsLine({
    required this.goalName,
    required this.amountMinor,
    required this.currency,
  });

  final String goalName;

  /// Positive = set aside, negative = taken back.
  final int amountMinor;
  final String currency;
}

/// Income / expense / net for ONE currency. Currencies are never summed.
class CurrencyTotals {
  const CurrencyTotals({
    required this.currency,
    required this.incomeMinor,
    required this.expenseMinor,
  });

  final String currency;
  final int incomeMinor;
  final int expenseMinor;

  int get netMinor => incomeMinor - expenseMinor;
  bool get isEmpty => incomeMinor == 0 && expenseMinor == 0;
}

/// One category's total within one currency, with its share.
class ReportCategoryTotal {
  const ReportCategoryTotal({
    required this.categoryName,
    required this.currency,
    required this.amountMinor,
    required this.percentTenths,
  });

  final String categoryName;
  final String currency;
  final int amountMinor;

  /// Share of that currency's income (or expense) total, 0-100,
  /// one decimal kept as tenths (253 = 25.3%).
  final int percentTenths;

  double get percent => percentTenths / 10;
}

/// Change vs the previous month for one currency.
class CurrencyChange {
  const CurrencyChange({
    required this.currency,
    required this.incomeDeltaMinor,
    required this.expenseDeltaMinor,
    required this.netDeltaMinor,
    this.incomePercentTenths,
    this.expensePercentTenths,
    this.netPercentTenths,
  });

  final String currency;
  final int incomeDeltaMinor;
  final int expenseDeltaMinor;
  final int netDeltaMinor;

  /// Null when the previous month's figure was zero (no honest %).
  final int? incomePercentTenths;
  final int? expensePercentTenths;
  final int? netPercentTenths;
}

/// The whole month in one place. Pure aggregation: the repository only
/// fetches rows, everything counted here is unit-tested.
///
/// Rules match the dashboard/reports: transfers are never income or
/// expense, future-dated rows do not count yet, and a remittance's
/// money out is its ONE linked expense transaction (counted once);
/// the remittance section only reads remittance records.
class MonthlyReport {
  const MonthlyReport({
    required this.month,
    required this.today,
    required this.totals,
    required this.expenseByCategory,
    required this.incomeByCategory,
    required this.work,
    required this.remittanceCount,
    required this.remittanceSentMinor,
    required this.remittanceFeeMinor,
    required this.remittanceReceivedMinor,
    required this.remittancePendingCount,
    required this.foodSpentByCurrency,
    required this.foodBudgetMinor,
    required this.recurring,
    required this.savingsByCurrency,
    required this.changes,
    required this.previousMonthLabel,
    required this.transactions,
  });

  final BudgetMonth month;

  /// 'YYYY-MM-DD' the report was built for.
  final String today;

  final List<CurrencyTotals> totals;
  final List<ReportCategoryTotal> expenseByCategory;
  final List<ReportCategoryTotal> incomeByCategory;
  final WorkMonthSummary work;

  final int remittanceCount;

  /// QAR sent, fees excluded (like the Remittances screen).
  final int remittanceSentMinor;
  final int remittanceFeeMinor;

  /// BDT received at home for this month's sends.
  final int remittanceReceivedMinor;
  final int remittancePendingCount;

  /// Food expense per currency (category named "Food").
  final List<({String currency, int spentMinor})> foodSpentByCurrency;

  /// The month's Food budget amount, or null when none was set.
  /// Budgets carry no currency in this app; they are read as QAR,
  /// exactly like the Budgets and Recurring screens show them.
  final int? foodBudgetMinor;

  final List<ReportRecurringLine> recurring;

  /// Net savings allocated (set aside minus taken back) per currency.
  final List<({String currency, int netMinor, int count})> savingsByCurrency;

  /// Vs previous month; empty when that month had no money data.
  final List<CurrencyChange> changes;
  final String? previousMonthLabel;

  /// The month's transactions (all types, up to today), oldest first,
  /// for the CSV export.
  final List<ReportTransaction> transactions;

  bool get hasMoneyData => totals.any((t) => !t.isEmpty);
  bool get hasWork =>
      work.dutyDays > 0 || work.extraJobs > 0 || work.receivedMinor > 0;
  bool get hasRemittance => remittanceCount > 0;
  bool get hasFood => foodBudgetMinor != null || foodSpentByCurrency.isNotEmpty;
  bool get hasSavings => savingsByCurrency.isNotEmpty;

  static MonthlyReport build({
    required BudgetMonth month,
    required String today,
    required List<ReportTransaction> transactions,
    required List<ReportTransaction> previousTransactions,
    required List<WorkEntry> workEntries,
    required List<Remittance> remittances,
    required int? foodBudgetMinor,
    required List<ReportRecurringLine> recurring,
    required List<ReportSavingsLine> savings,
  }) {
    final inMonth = [
      for (final t in transactions)
        if (t.date.startsWith(month.key) && t.date.compareTo(today) <= 0) t,
    ]..sort((a, b) => a.date.compareTo(b.date));

    List<CurrencyTotals> totalsOf(List<ReportTransaction> rows) {
      final income = <String, int>{};
      final expense = <String, int>{};
      for (final t in rows) {
        switch (t.type) {
          case TransactionType.income:
            income[t.currency] = (income[t.currency] ?? 0) + t.amountMinor;
          case TransactionType.expense:
            expense[t.currency] = (expense[t.currency] ?? 0) + t.amountMinor;
          case TransactionType.transfer:
          case TransactionType.loanOut:
          case TransactionType.loanIn:
          case TransactionType.adjustmentIn:
          case TransactionType.adjustmentOut:
            // Loan and Cash milano money is not income or expense.
            break;
        }
      }
      final currencies = {...income.keys, ...expense.keys}.toList()
        ..sort(_currencyOrder);
      return [
        for (final c in currencies)
          CurrencyTotals(
            currency: c,
            incomeMinor: income[c] ?? 0,
            expenseMinor: expense[c] ?? 0,
          ),
      ];
    }

    final totals = totalsOf(inMonth);

    List<ReportCategoryTotal> byCategory(TransactionType type) {
      final sums = <(String, String), int>{};
      final currencyTotal = <String, int>{};
      for (final t in inMonth) {
        if (t.type != type) continue;
        final name = t.categoryName ?? 'Uncategorised';
        sums[(t.currency, name)] =
            (sums[(t.currency, name)] ?? 0) + t.amountMinor;
        currencyTotal[t.currency] =
            (currencyTotal[t.currency] ?? 0) + t.amountMinor;
      }
      final rows =
          [
            for (final e in sums.entries)
              ReportCategoryTotal(
                categoryName: e.key.$2,
                currency: e.key.$1,
                amountMinor: e.value,
                percentTenths: currencyTotal[e.key.$1]! <= 0
                    ? 0
                    : (e.value * 1000 / currencyTotal[e.key.$1]!).round(),
              ),
          ]..sort((a, b) {
            final byCurrency = _currencyOrder(a.currency, b.currency);
            if (byCurrency != 0) return byCurrency;
            final byAmount = b.amountMinor.compareTo(a.amountMinor);
            return byAmount != 0
                ? byAmount
                : a.categoryName.toLowerCase().compareTo(
                    b.categoryName.toLowerCase(),
                  );
          });
      return rows;
    }

    // Previous month comparison, only when it actually has money data.
    final previous = month.previous;
    final prevRows = previous == null
        ? const <ReportTransaction>[]
        : [
            for (final t in previousTransactions)
              if (t.date.startsWith(previous.key) &&
                  t.date.compareTo(today) <= 0)
                t,
          ];
    final prevTotals = totalsOf(prevRows);
    final changes = <CurrencyChange>[];
    if (prevTotals.any((t) => !t.isEmpty)) {
      final prevByCurrency = {for (final t in prevTotals) t.currency: t};
      final nowByCurrency = {for (final t in totals) t.currency: t};
      final currencies = {
        ...prevByCurrency.keys,
        ...nowByCurrency.keys,
      }.toList()..sort(_currencyOrder);
      int? percent(int delta, int before) =>
          before == 0 ? null : (delta * 1000 / before.abs()).round();
      for (final c in currencies) {
        final before = prevByCurrency[c];
        final now = nowByCurrency[c];
        final incomeDelta =
            (now?.incomeMinor ?? 0) - (before?.incomeMinor ?? 0);
        final expenseDelta =
            (now?.expenseMinor ?? 0) - (before?.expenseMinor ?? 0);
        final netDelta = (now?.netMinor ?? 0) - (before?.netMinor ?? 0);
        changes.add(
          CurrencyChange(
            currency: c,
            incomeDeltaMinor: incomeDelta,
            expenseDeltaMinor: expenseDelta,
            netDeltaMinor: netDelta,
            incomePercentTenths: percent(incomeDelta, before?.incomeMinor ?? 0),
            expensePercentTenths: percent(
              expenseDelta,
              before?.expenseMinor ?? 0,
            ),
            netPercentTenths: percent(netDelta, before?.netMinor ?? 0),
          ),
        );
      }
    }

    // Remittances sent in the month (future sends have not moved yet).
    var remitCount = 0;
    var remitSent = 0;
    var remitFee = 0;
    var remitReceived = 0;
    var remitPending = 0;
    for (final r in remittances) {
      if (!r.sentOn.startsWith(month.key)) continue;
      if (r.sentOn.compareTo(today) > 0) continue;
      remitCount++;
      remitSent += r.amountSentMinor;
      remitFee += r.feeMinor;
      if (r.isReceived) {
        remitReceived += r.amountReceivedMinor;
      } else {
        remitPending++;
      }
    }

    // Food spent per currency.
    final food = <String, int>{};
    for (final t in inMonth) {
      if (t.type != TransactionType.expense) continue;
      if ((t.categoryName ?? '').trim().toLowerCase() != 'food') continue;
      food[t.currency] = (food[t.currency] ?? 0) + t.amountMinor;
    }
    final foodRows = [
      for (final e in food.entries) (currency: e.key, spentMinor: e.value),
    ]..sort((a, b) => _currencyOrder(a.currency, b.currency));

    // Savings allocated that month, net per currency.
    final savingsNet = <String, int>{};
    final savingsCount = <String, int>{};
    for (final s in savings) {
      savingsNet[s.currency] = (savingsNet[s.currency] ?? 0) + s.amountMinor;
      savingsCount[s.currency] = (savingsCount[s.currency] ?? 0) + 1;
    }
    final savingsRows = [
      for (final e in savingsNet.entries)
        (currency: e.key, netMinor: e.value, count: savingsCount[e.key] ?? 0),
    ]..sort((a, b) => _currencyOrder(a.currency, b.currency));

    return MonthlyReport(
      month: month,
      today: today,
      totals: totals,
      expenseByCategory: byCategory(TransactionType.expense),
      incomeByCategory: byCategory(TransactionType.income),
      work: WorkMonthSummary.from(workEntries, month.key),
      remittanceCount: remitCount,
      remittanceSentMinor: remitSent,
      remittanceFeeMinor: remitFee,
      remittanceReceivedMinor: remitReceived,
      remittancePendingCount: remitPending,
      foodSpentByCurrency: foodRows,
      foodBudgetMinor: foodBudgetMinor,
      recurring: recurring,
      savingsByCurrency: savingsRows,
      changes: changes,
      previousMonthLabel: changes.isEmpty ? null : previous?.label,
      transactions: inMonth,
    );
  }

  /// QAR first, then alphabetical.
  static int _currencyOrder(String a, String b) {
    if (a == 'QAR' && b != 'QAR') return -1;
    if (b == 'QAR' && a != 'QAR') return 1;
    return a.compareTo(b);
  }
}

/// Plain-text version of the report, for the share sheet (WhatsApp,
/// email, notes). Same numbers as the screen, nothing added.
String monthlyReportText(MonthlyReport report) {
  final lines = <String>[
    'My Life OS — Monthly report: ${report.month.label}',
    '',
  ];

  lines.add('Money in and out');
  if (!report.hasMoneyData) {
    lines.add('Nothing recorded this month.');
  } else {
    for (final t in report.totals) {
      lines
        ..add(
          'Income (${t.currency}): '
          '${Money.format(t.incomeMinor, currency: t.currency)}',
        )
        ..add(
          'Expense (${t.currency}): '
          '${Money.format(t.expenseMinor, currency: t.currency)}',
        )
        ..add(
          'Net (${t.currency}): '
          '${Money.format(t.netMinor, currency: t.currency)}',
        );
    }
  }

  void categories(String title, List<ReportCategoryTotal> rows) {
    lines
      ..add('')
      ..add(title);
    if (rows.isEmpty) {
      lines.add('Nothing recorded.');
      return;
    }
    for (final row in rows) {
      lines.add(
        '- ${row.categoryName}: '
        '${Money.format(row.amountMinor, currency: row.currency)} '
        '(${row.percent.toStringAsFixed(1)}%)',
      );
    }
  }

  categories('Expense by category', report.expenseByCategory);
  categories('Income by category', report.incomeByCategory);

  lines
    ..add('')
    ..add('Work');
  if (!report.hasWork) {
    lines.add('Nothing recorded.');
  } else {
    final w = report.work;
    lines
      ..add(
        'Duty days: ${w.dutyDays} '
        '(basic ${WorkMath.formatMinutes(w.basicMinutes)}, '
        'overtime ${WorkMath.formatMinutes(w.overtimeMinutes)})',
      )
      ..add('Extra jobs: ${w.extraJobs}')
      ..add('Promised: ${Money.format(w.promisedMinor)}')
      ..add('Received: ${Money.format(w.receivedMinor)}')
      ..add('Still owed: ${Money.format(w.owedMinor)}');
  }

  lines
    ..add('')
    ..add('Remittance sent home');
  if (!report.hasRemittance) {
    lines.add('Nothing recorded.');
  } else {
    lines
      ..add('Times sent: ${report.remittanceCount}')
      ..add('Sent: ${Money.format(report.remittanceSentMinor)}')
      ..add('Fee: ${Money.format(report.remittanceFeeMinor)}')
      ..add(
        'Received at home: '
        '${Money.format(report.remittanceReceivedMinor, currency: 'BDT')}',
      );
    if (report.remittancePendingCount > 0) {
      lines.add(
        'Still marked sent (not received yet): '
        '${report.remittancePendingCount}',
      );
    }
  }

  lines
    ..add('')
    ..add('Food');
  if (!report.hasFood) {
    lines.add('Nothing recorded.');
  } else {
    for (final row in report.foodSpentByCurrency) {
      lines.add(
        'Spent (${row.currency}): '
        '${Money.format(row.spentMinor, currency: row.currency)}',
      );
    }
    final budget = report.foodBudgetMinor;
    lines.add(
      budget == null
          ? 'No Food budget set this month.'
          : 'Budget: ${Money.format(budget)}',
    );
  }

  lines
    ..add('')
    ..add('Recurring');
  if (report.recurring.isEmpty) {
    lines.add('Nothing recorded.');
  } else {
    for (final line in report.recurring) {
      final amount = line.confirmedAmountMinor;
      lines.add(
        amount == null
            ? '- ${line.title}: ${line.status}'
            : '- ${line.title}: ${line.status}, '
                  '${Money.format(amount, currency: line.currency ?? 'QAR')}'
                  '${line.confirmedOn == null ? '' : ' on ${line.confirmedOn}'}',
      );
    }
  }

  lines
    ..add('')
    ..add('Savings set aside');
  if (!report.hasSavings) {
    lines.add('Nothing recorded.');
  } else {
    for (final row in report.savingsByCurrency) {
      lines.add(
        'Net (${row.currency}): '
        '${Money.format(row.netMinor, currency: row.currency)} '
        '(${row.count} ${row.count == 1 ? 'entry' : 'entries'})',
      );
    }
  }

  if (report.changes.isNotEmpty) {
    lines
      ..add('')
      ..add('Compared with ${report.previousMonthLabel}');
    for (final change in report.changes) {
      lines
        ..add(
          'Income (${change.currency}): '
          '${_delta(change.incomeDeltaMinor, change.currency, change.incomePercentTenths)}',
        )
        ..add(
          'Expense (${change.currency}): '
          '${_delta(change.expenseDeltaMinor, change.currency, change.expensePercentTenths)}',
        )
        ..add(
          'Net (${change.currency}): '
          '${_delta(change.netDeltaMinor, change.currency, change.netPercentTenths)}',
        );
    }
  }

  return lines.join('\n');
}

String _delta(int deltaMinor, String currency, int? percentTenths) {
  final sign = deltaMinor > 0 ? '+' : '';
  final amount = '$sign${Money.format(deltaMinor, currency: currency)}';
  if (percentTenths == null) return amount;
  final percentSign = percentTenths > 0 ? '+' : '';
  return '$amount ($percentSign${(percentTenths / 10).toStringAsFixed(1)}%)';
}

/// The month's transactions as CSV for Excel: UTF-8 BOM first so
/// Bangla text opens correctly, CRLF line ends, every field quoted
/// when it needs it (comma, quote, or line break inside).
List<int> monthlyTransactionsCsv(MonthlyReport report) {
  String field(String value) {
    if (value.contains(',') ||
        value.contains('"') ||
        value.contains('\n') ||
        value.contains('\r')) {
      return '"${value.replaceAll('"', '""')}"';
    }
    return value;
  }

  final lines = <String>['date,type,category,account,amount,currency,note'];
  for (final t in report.transactions) {
    final account =
        t.type == TransactionType.transfer && t.toAccountName != null
        ? '${t.accountName} -> ${t.toAccountName}'
        : t.accountName;
    lines.add(
      [
        field(t.date),
        field(t.type.name),
        field(t.categoryName ?? ''),
        field(account),
        Money.toPlainText(t.amountMinor),
        field(t.currency),
        field(t.note ?? ''),
      ].join(','),
    );
  }
  return [0xEF, 0xBB, 0xBF, ...utf8.encode('${lines.join('\r\n')}\r\n')];
}

/// File name for the CSV share, e.g. my_life_os_2026-12.csv.
String monthlyCsvFileName(BudgetMonth month) => 'my_life_os_${month.key}.csv';
