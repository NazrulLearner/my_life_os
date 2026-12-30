import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_life_os/core/database/app_database.dart';
import 'package:my_life_os/features/dashboard/domain/home_alerts.dart';
import 'package:my_life_os/features/dashboard/presentation/widgets/home_alerts_card.dart';
import 'package:my_life_os/features/documents/domain/life_document.dart';
import 'package:my_life_os/features/documents/presentation/providers/document_provider.dart';
import 'package:my_life_os/features/documents/presentation/screens/document_detail_screen.dart';
import 'package:my_life_os/features/documents/presentation/screens/document_form_screen.dart';
import 'package:my_life_os/features/documents/presentation/screens/documents_screen.dart';
import 'package:my_life_os/features/documents/presentation/widgets/renew_document_sheet.dart';
import 'package:my_life_os/features/finance/domain/account.dart';
import 'package:my_life_os/features/finance/domain/account_type.dart';
import 'package:my_life_os/features/finance/domain/bill.dart';
import 'package:my_life_os/features/finance/domain/budget_month.dart';
import 'package:my_life_os/features/finance/domain/cash_reconciliation.dart';
import 'package:my_life_os/features/finance/domain/category.dart';
import 'package:my_life_os/features/finance/domain/home_ledger.dart';
import 'package:my_life_os/features/finance/domain/transaction_type.dart';
import 'package:my_life_os/features/finance/presentation/providers/account_provider.dart';
import 'package:my_life_os/features/finance/presentation/providers/bill_provider.dart';
import 'package:my_life_os/features/finance/presentation/providers/cash_reconciliation_provider.dart';
import 'package:my_life_os/features/finance/presentation/providers/category_provider.dart';
import 'package:my_life_os/features/finance/presentation/providers/home_ledger_provider.dart';
import 'package:my_life_os/features/finance/presentation/screens/barir_hishab_screen.dart';
import 'package:my_life_os/features/finance/presentation/screens/bill_detail_screen.dart';
import 'package:my_life_os/features/finance/presentation/screens/bill_form_screen.dart';
import 'package:my_life_os/features/finance/presentation/screens/bills_screen.dart';
import 'package:my_life_os/features/finance/presentation/screens/cash_milano_screen.dart';
import 'package:my_life_os/features/finance/presentation/screens/home_entry_form_screen.dart';
import 'package:my_life_os/features/finance/presentation/widgets/home_ledger_widgets.dart';
import 'package:my_life_os/features/finance/presentation/widgets/mark_bill_paid_sheet.dart';
import 'package:my_life_os/features/work/data/salary_slip_repository.dart';
import 'package:my_life_os/features/work/domain/salary_slip.dart';
import 'package:my_life_os/features/work/presentation/providers/salary_slip_provider.dart';
import 'package:my_life_os/features/work/presentation/screens/salary_slip_detail_screen.dart';
import 'package:my_life_os/features/work/presentation/screens/salary_slips_screen.dart';
import 'package:my_life_os/features/work/presentation/widgets/mark_salary_received_sheet.dart';

/// Pre-test render audit for the five modules added on the
/// five-modules branch (Cash milano, Documents, Bill calendar,
/// Salary slips, Barir hishab) plus the Home "Needs attention"
/// card. Every new screen/form/sheet is pumped empty and
/// populated; a duplicate key, null crash or throwing overflow
/// fails here instead of on Mohammed's phone. (The salary slip
/// form has its own regression test file.)
void main() {
  final now = DateTime.now();
  String db(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';
  String daysFromNow(int days) => db(now.add(Duration(days: days)));
  final thisPeriod =
      '${now.year.toString().padLeft(4, '0')}-'
      '${now.month.toString().padLeft(2, '0')}';

  Future<void> pump(
    WidgetTester tester,
    Widget child, {
    List<Override> overrides = const [],
  }) async {
    tester.view.physicalSize = const Size(400, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: overrides,
        child: MaterialApp(home: child),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  Future<void> pumpSheet(
    WidgetTester tester,
    Future<void> Function(BuildContext) open, {
    List<Override> overrides = const [],
  }) async {
    await pump(
      tester,
      Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: FilledButton(
              onPressed: () => open(context),
              child: const Text('open sheet'),
            ),
          ),
        ),
      ),
      overrides: overrides,
    );
    await tester.tap(find.text('open sheet'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  void expectClean(WidgetTester tester, String title) {
    expect(find.text(title), findsWidgets, reason: 'title "$title" renders');
    expect(tester.takeException(), isNull);
  }

  // ---- shared fixtures -------------------------------------------------
  const cashAccount = AccountWithBalance(
    account: Account(
      id: 1,
      name: 'Cash',
      type: AccountType.cash,
      currencyCode: 'QAR',
      openingBalanceMinor: 0,
    ),
    balanceMinor: 50000,
  );
  const categories = [
    Category(id: 1, name: 'Bills', kind: TransactionType.expense),
    Category(id: 2, name: 'Salary', kind: TransactionType.income),
  ];

  LifeDocument document({int id = 1, String? expiryOn}) => LifeDocument(
    id: id,
    title: 'QID card',
    type: DocumentType.qid,
    holderName: 'Mohammed',
    remindDaysBefore: 30,
    documentNumber: '12345678901',
    issuedOn: daysFromNow(-365),
    expiryOn: expiryOn ?? daysFromNow(10),
  );

  Bill bill({int id = 1, String? anchorDate, bool isVariable = false}) => Bill(
    id: id,
    name: 'Electricity',
    isVariable: isVariable,
    amountMinor: isVariable ? null : 15000,
    accountId: 1,
    accountName: 'Cash',
    currencyCode: 'QAR',
    categoryId: 1,
    categoryName: 'Bills',
    frequency: BillFrequency.monthly,
    anchorDate: anchorDate ?? daysFromNow(3),
    remindDaysBefore: 3,
    isActive: true,
  );

  SalarySlip slip({
    int id = 1,
    SalarySlipStatus status = SalarySlipStatus.expected,
  }) => SalarySlip(
    id: id,
    period: thisPeriod,
    employerName: 'Acme',
    expectedMinor: 300000,
    actualReceivedMinor: status == SalarySlipStatus.received ? 295000 : null,
    receivedOn: status == SalarySlipStatus.received ? daysFromNow(-1) : null,
    accountId: 1,
    accountName: 'Cash',
    status: status,
    deductions: const [SalaryDeduction(id: 1, name: 'Food', amountMinor: 5000)],
  );

  HomeEntry homeEntry({
    int id = 1,
    HomeEntryKind kind = HomeEntryKind.expense,
    String categoryCode = 'bazar',
  }) => HomeEntry(
    id: id,
    kind: kind,
    categoryCode: categoryCode,
    memberName: 'Amma',
    amountMinor: 250000,
    occurredOn: db(DateTime(now.year, now.month, 2)),
  );

  // ---- Cash milano ------------------------------------------------------
  group('Cash milano', () {
    testWidgets('empty: no accounts', (tester) async {
      await pump(
        tester,
        const CashMilanoScreen(),
        overrides: [
          cashMilanoAccountsProvider.overrideWith((ref) async => const []),
        ],
      );
      expectClean(tester, 'Cash milano');
    });

    testWidgets('populated: accounts, count form and history', (tester) async {
      await pump(
        tester,
        const CashMilanoScreen(),
        overrides: [
          cashMilanoAccountsProvider.overrideWith(
            (ref) async => [
              CashMilanoAccount(
                accountId: 1,
                accountName: 'Cash',
                currencyCode: 'QAR',
                balanceMinor: 50000,
                lastReconciledOn: daysFromNow(-2),
                lastDifferenceMinor: -500,
                lastAdjusted: true,
              ),
              const CashMilanoAccount(
                accountId: 2,
                accountName: 'Bank',
                currencyCode: 'QAR',
                balanceMinor: 900000,
              ),
            ],
          ),
          cashHistoryProvider.overrideWith(
            (ref, accountId) async => [
              CashReconciliation(
                id: 1,
                accountId: accountId,
                accountName: 'Cash',
                currencyCode: 'QAR',
                countedMinor: 49500,
                appBalanceMinor: 50000,
                differenceMinor: -500,
                adjusted: true,
                reconciledOn: daysFromNow(-2),
                reason: 'Tea money',
              ),
            ],
          ),
        ],
      );
      expectClean(tester, 'Cash milano');
      expect(find.textContaining('Cash (QAR)'), findsWidgets);
    });
  });

  // ---- Documents --------------------------------------------------------
  group('Documents', () {
    testWidgets('list empty', (tester) async {
      await pump(
        tester,
        const DocumentsScreen(),
        overrides: [documentsProvider.overrideWith((ref) async => const [])],
      );
      expectClean(tester, 'Documents');
    });

    testWidgets('list populated (expired + expiring + no expiry)', (
      tester,
    ) async {
      await pump(
        tester,
        const DocumentsScreen(),
        overrides: [
          documentsProvider.overrideWith(
            (ref) async => [
              document(id: 1, expiryOn: daysFromNow(-5)),
              document(id: 2, expiryOn: daysFromNow(10)),
              LifeDocument(
                id: 3,
                title: 'Contract',
                type: DocumentType.contract,
                holderName: 'Mohammed',
                remindDaysBefore: 30,
              ),
            ],
          ),
        ],
      );
      expectClean(tester, 'Documents');
      expect(find.text('QID card'), findsWidgets);
    });

    testWidgets('detail populated with renewal history', (tester) async {
      await pump(
        tester,
        const DocumentDetailScreen(documentId: 1),
        overrides: [
          documentDetailProvider.overrideWith(
            (ref, id) async => DocumentDetail(
              document: document(),
              renewals: [
                DocumentRenewal(
                  id: 1,
                  documentId: 1,
                  previousExpiryOn: daysFromNow(-365),
                  newExpiryOn: daysFromNow(10),
                  renewedOn: daysFromNow(-355),
                ),
              ],
            ),
          ),
        ],
      );
      expectClean(tester, 'Document');
      expect(find.text('QID card'), findsWidgets);
    });

    testWidgets('detail missing (deleted)', (tester) async {
      await pump(
        tester,
        const DocumentDetailScreen(documentId: 99),
        overrides: [
          documentDetailProvider.overrideWith((ref, id) async => null),
        ],
      );
      expectClean(tester, 'Document');
    });

    testWidgets('add form', (tester) async {
      await pump(tester, const DocumentFormScreen());
      expectClean(tester, 'Add document');
    });

    testWidgets('edit form (other type with label)', (tester) async {
      await pump(
        tester,
        DocumentFormScreen(
          document: LifeDocument(
            id: 4,
            title: 'Trade licence',
            type: DocumentType.other,
            typeLabel: 'Licence',
            holderName: 'Mohammed',
            remindDaysBefore: 14,
            expiryOn: daysFromNow(90),
          ),
        ),
      );
      expectClean(tester, 'Edit document');
    });

    testWidgets('renew sheet', (tester) async {
      await pumpSheet(
        tester,
        (context) => showRenewDocumentSheet(context, document()),
      );
      expectClean(tester, 'Renew document');
    });
  });

  // ---- Bill calendar ----------------------------------------------------
  group('Bill calendar', () {
    testWidgets('list empty', (tester) async {
      await pump(
        tester,
        const BillsScreen(),
        overrides: [
          billsOverviewProvider.overrideWith(
            (ref) async => const BillOverview(bills: [], payments: []),
          ),
        ],
      );
      expectClean(tester, 'Bill calendar');
    });

    testWidgets('list populated (overdue + upcoming + variable)', (
      tester,
    ) async {
      await pump(
        tester,
        const BillsScreen(),
        overrides: [
          billsOverviewProvider.overrideWith(
            (ref) async => BillOverview(
              bills: [
                bill(id: 1, anchorDate: daysFromNow(-40)),
                bill(id: 2, anchorDate: daysFromNow(3)),
                bill(id: 3, anchorDate: daysFromNow(5), isVariable: true),
              ],
              payments: const [],
            ),
          ),
        ],
      );
      expectClean(tester, 'Bill calendar');
      expect(find.text('Electricity'), findsWidgets);
    });

    testWidgets('detail populated with payment history', (tester) async {
      await pump(
        tester,
        const BillDetailScreen(billId: 1),
        overrides: [
          billDetailProvider.overrideWith(
            (ref, id) async => BillDetail(
              bill: bill(),
              payments: [
                BillPayment(
                  id: 1,
                  billId: 1,
                  periodKey: thisPeriod,
                  dueOn: daysFromNow(-27),
                  amountMinor: 15000,
                  accountId: 1,
                  accountName: 'Cash',
                  transactionId: 7,
                  paidOn: daysFromNow(-27),
                ),
              ],
            ),
          ),
        ],
      );
      expectClean(tester, 'Bill');
      expect(find.text('Electricity'), findsWidgets);
    });

    testWidgets('detail missing (deleted)', (tester) async {
      await pump(
        tester,
        const BillDetailScreen(billId: 99),
        overrides: [billDetailProvider.overrideWith((ref, id) async => null)],
      );
      expectClean(tester, 'Bill');
    });

    testWidgets('add form (no account/category selected)', (tester) async {
      await pump(
        tester,
        const BillFormScreen(),
        overrides: [
          accountsProvider.overrideWith((ref) async => const []),
          categoriesProvider.overrideWith((ref) async => const []),
        ],
      );
      expectClean(tester, 'Add bill');
    });

    testWidgets('edit form where account id equals category id', (
      tester,
    ) async {
      await pump(
        tester,
        BillFormScreen(bill: bill()),
        overrides: [
          accountsProvider.overrideWith((ref) async => const [cashAccount]),
          categoriesProvider.overrideWith((ref) async => categories),
        ],
      );
      expectClean(tester, 'Edit bill');
    });

    testWidgets('mark paid sheet (fixed amount)', (tester) async {
      await pumpSheet(
        tester,
        (context) => showMarkBillPaidSheet(
          context,
          BillOccurrence(
            bill: bill(),
            dueOn: daysFromNow(3),
            periodKey: thisPeriod,
          ),
        ),
        overrides: [
          accountsProvider.overrideWith((ref) async => const [cashAccount]),
        ],
      );
      expectClean(tester, 'Save payment');
    });

    testWidgets('mark paid sheet (variable, no estimate, no account)', (
      tester,
    ) async {
      await pumpSheet(
        tester,
        (context) => showMarkBillPaidSheet(
          context,
          BillOccurrence(
            bill: bill(isVariable: true),
            dueOn: daysFromNow(-1),
            periodKey: thisPeriod,
          ),
        ),
        overrides: [accountsProvider.overrideWith((ref) async => const [])],
      );
      expectClean(tester, 'Save payment');
    });
  });

  // ---- Salary slips -----------------------------------------------------
  group('Salary slips', () {
    testWidgets('list empty', (tester) async {
      await pump(
        tester,
        const SalarySlipsScreen(),
        overrides: [salarySlipsProvider.overrideWith((ref) async => const [])],
      );
      expectClean(tester, 'Salary slips');
    });

    testWidgets('list populated (expected + received)', (tester) async {
      await pump(
        tester,
        const SalarySlipsScreen(),
        overrides: [
          salarySlipsProvider.overrideWith(
            (ref) async => [
              slip(id: 1),
              slip(id: 2, status: SalarySlipStatus.received),
            ],
          ),
        ],
      );
      expectClean(tester, 'Salary slips');
      expect(find.textContaining('Acme'), findsWidgets);
    });

    testWidgets('detail expected', (tester) async {
      await pump(
        tester,
        const SalarySlipDetailScreen(slipId: 1),
        overrides: [
          salarySlipDetailProvider.overrideWith((ref, id) async => slip()),
        ],
      );
      expectClean(tester, 'Salary slip');
    });

    testWidgets('detail received', (tester) async {
      await pump(
        tester,
        const SalarySlipDetailScreen(slipId: 2),
        overrides: [
          salarySlipDetailProvider.overrideWith(
            (ref, id) async => slip(id: 2, status: SalarySlipStatus.received),
          ),
        ],
      );
      expectClean(tester, 'Salary slip');
    });

    testWidgets('detail missing (deleted)', (tester) async {
      await pump(
        tester,
        const SalarySlipDetailScreen(slipId: 99),
        overrides: [
          salarySlipDetailProvider.overrideWith((ref, id) async => null),
        ],
      );
      expectClean(tester, 'Salary slip');
    });

    testWidgets('mark received sheet with link candidate', (tester) async {
      await pumpSheet(
        tester,
        (context) => showMarkSalaryReceivedSheet(context, slip()),
        overrides: [
          accountsProvider.overrideWith((ref) async => const [cashAccount]),
          salarySlipRepositoryProvider.overrideWith(
            (ref) => _FakeSalarySlipRepository(
              SalaryReceiveContext(
                candidates: [
                  SalaryIncomeCandidate(
                    transactionId: 11,
                    amountMinor: 295000,
                    occurredOn: daysFromNow(-1),
                    accountId: 1,
                    accountName: 'Cash',
                    categoryName: 'Salary',
                  ),
                ],
                alreadyRecorded: const SalaryAlreadyRecorded(),
              ),
            ),
          ),
        ],
      );
      expectClean(tester, 'Date received');
    });

    testWidgets('mark received sheet, context load fails, no account', (
      tester,
    ) async {
      await pumpSheet(
        tester,
        (context) => showMarkSalaryReceivedSheet(context, slip()),
        overrides: [
          accountsProvider.overrideWith((ref) async => const []),
          salarySlipRepositoryProvider.overrideWith(
            (ref) => _FakeSalarySlipRepository(null),
          ),
        ],
      );
      expectClean(tester, 'Date received');
    });
  });

  // ---- Barir hishab -----------------------------------------------------
  group('Barir hishab', () {
    HomeLedgerOverview overview({
      List<HomeEntry> entries = const [],
      List<HomeBudget> budgets = const [],
      List<HomeRemittanceCandidate> unlinked = const [],
    }) => HomeLedgerOverview(
      entries: entries,
      budgets: budgets,
      unlinkedRemittances: unlinked,
    );

    testWidgets('empty month', (tester) async {
      await pump(
        tester,
        const BarirHishabScreen(),
        overrides: [
          homeLedgerOverviewProvider.overrideWith((ref) async => overview()),
        ],
      );
      expectClean(tester, 'Barir hishab');
    });

    testWidgets('populated: entries, budget, unlinked remittance', (
      tester,
    ) async {
      await pump(
        tester,
        const BarirHishabScreen(),
        overrides: [
          homeLedgerOverviewProvider.overrideWith(
            (ref) async => overview(
              entries: [
                homeEntry(id: 1),
                homeEntry(
                  id: 2,
                  kind: HomeEntryKind.income,
                  categoryCode: 'remittance',
                ),
                homeEntry(
                  id: 3,
                  kind: HomeEntryKind.opening,
                  categoryCode: 'opening',
                ),
              ],
              budgets: [
                HomeBudget(
                  id: 1,
                  categoryCode: 'bazar',
                  month: thisPeriod,
                  amountMinor: 300000,
                ),
              ],
              unlinked: [
                HomeRemittanceCandidate(
                  remittanceId: 5,
                  receiverName: 'Amma',
                  amountReceivedMinor: 500000,
                  sentOn: daysFromNow(-3),
                  receivedOn: daysFromNow(-2),
                  isReceived: true,
                ),
              ],
            ),
          ),
        ],
      );
      expectClean(tester, 'Barir hishab');
    });

    testWidgets('add menu sheet from FAB', (tester) async {
      await pump(
        tester,
        const BarirHishabScreen(),
        overrides: [
          homeLedgerOverviewProvider.overrideWith((ref) async => overview()),
        ],
      );
      await tester.tap(find.text('Add'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expectClean(tester, 'Add expense');
      expect(find.text('Add from remittance'), findsWidgets);
    });

    testWidgets('add entry form (expense)', (tester) async {
      await pump(
        tester,
        const HomeEntryFormScreen(initialKind: HomeEntryKind.expense),
        overrides: [
          homeLedgerOverviewProvider.overrideWith((ref) async => overview()),
        ],
      );
      expectClean(tester, 'Add home entry');
    });

    testWidgets('edit entry form', (tester) async {
      await pump(
        tester,
        HomeEntryFormScreen(entry: homeEntry()),
        overrides: [
          homeLedgerOverviewProvider.overrideWith(
            (ref) async => overview(entries: [homeEntry()]),
          ),
        ],
      );
      expectClean(tester, 'Edit home entry');
    });

    testWidgets('remittance picker sheet', (tester) async {
      await pumpSheet(
        tester,
        (context) => showHomeRemittancePicker(context, [
          HomeRemittanceCandidate(
            remittanceId: 5,
            receiverName: 'Amma',
            amountReceivedMinor: 500000,
            sentOn: daysFromNow(-3),
            isReceived: false,
          ),
        ]),
      );
      expect(find.textContaining('Amma'), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('budget sheet (new and existing)', (tester) async {
      await pumpSheet(
        tester,
        (context) => showHomeBudgetSheet(
          context,
          month: BudgetMonth(now.year, now.month),
          categoryCode: 'bazar',
          currentMinor: 300000,
        ),
      );
      expectClean(tester, 'Save budget');
    });
  });

  // ---- Home Needs-attention card ---------------------------------------
  group('Home alerts card', () {
    testWidgets('all alert lines', (tester) async {
      await pump(
        tester,
        Scaffold(
          body: HomeAlertsCard(
            alerts: const HomeAlerts(
              documentsExpired: 1,
              documentsExpiringSoon: 2,
              billsOverdue: 1,
              billsDueSoon: 3,
              salarySlipsOverdue: 1,
            ),
            onOpen: (_) {},
          ),
        ),
      );
      expectClean(tester, 'Needs attention');
    });

    testWidgets('error state, and calm state renders nothing', (tester) async {
      await pump(
        tester,
        Scaffold(
          body: HomeAlertsCard(
            alerts: const HomeAlerts(
              documentsExpired: 0,
              documentsExpiringSoon: 0,
              billsOverdue: 0,
              billsDueSoon: 0,
              salarySlipsOverdue: 0,
            ),
            onOpen: (_) {},
            hasError: true,
          ),
        ),
      );
      expectClean(tester, 'Needs attention');

      await pump(
        tester,
        Scaffold(
          body: HomeAlertsCard(
            alerts: const HomeAlerts(
              documentsExpired: 0,
              documentsExpiringSoon: 0,
              billsOverdue: 0,
              billsDueSoon: 0,
              salarySlipsOverdue: 0,
            ),
            onOpen: (_) {},
          ),
        ),
      );
      expect(find.text('Needs attention'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });
}

/// Only getReceiveContext is exercised (the sheet loads it on
/// open); a null context simulates the load failing, which the
/// sheet must survive by defaulting to "already recorded".
class _FakeSalarySlipRepository extends SalarySlipRepository {
  _FakeSalarySlipRepository(this._context) : super(AppDatabase.instance);

  final SalaryReceiveContext? _context;

  @override
  Future<SalaryReceiveContext> getReceiveContext(SalarySlip slip) async {
    final context = _context;
    if (context == null) throw StateError('no database in test');
    return context;
  }
}
