import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_life_os/features/finance/domain/account.dart';
import 'package:my_life_os/features/finance/domain/account_type.dart';
import 'package:my_life_os/features/finance/presentation/providers/account_provider.dart';
import 'package:my_life_os/features/work/domain/salary_slip.dart';
import 'package:my_life_os/features/work/domain/work_entry.dart';
import 'package:my_life_os/features/work/domain/work_job.dart';
import 'package:my_life_os/features/work/presentation/providers/salary_slip_provider.dart';
import 'package:my_life_os/features/work/presentation/providers/work_provider.dart';
import 'package:my_life_os/features/work/presentation/screens/salary_slip_form_screen.dart';

/// Regression test for the duplicate-keys red screen Mohammed hit:
/// the job and account dropdowns both used ValueKey(nullableId) as
/// siblings in one Column, so with nothing selected both keys were
/// ValueKey(null) — and with job id == account id they collided too.
void main() {
  Future<void> pumpForm(
    WidgetTester tester, {
    SalarySlip? slip,
    List<WorkJob> jobs = const [],
    List<AccountWithBalance> accounts = const [],
  }) async {
    tester.view.physicalSize = const Size(400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          workJobsProvider.overrideWith((ref) async => jobs),
          workEntriesProvider.overrideWith((ref) async => const <WorkEntry>[]),
          salarySlipsProvider.overrideWith((ref) async => const <SalarySlip>[]),
          accountsProvider.overrideWith((ref) async => accounts),
        ],
        child: MaterialApp(home: SalarySlipFormScreen(slip: slip)),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  testWidgets('add form with no job and no account selected', (tester) async {
    await pumpForm(tester);
    expect(find.text('Add salary slip'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('edit form where job id equals account id', (tester) async {
    await pumpForm(
      tester,
      slip: const SalarySlip(
        id: 9,
        period: '2026-12',
        jobId: 1,
        employerName: 'Acme',
        expectedMinor: 300000,
        accountId: 1,
        status: SalarySlipStatus.expected,
      ),
      jobs: const [WorkJob(id: 1, company: 'Acme', startDate: '2026-01-01')],
      accounts: const [
        AccountWithBalance(
          account: Account(
            id: 1,
            name: 'Cash',
            type: AccountType.cash,
            currencyCode: 'QAR',
            openingBalanceMinor: 0,
          ),
          balanceMinor: 0,
        ),
      ],
    );
    expect(find.text('Edit salary slip'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
