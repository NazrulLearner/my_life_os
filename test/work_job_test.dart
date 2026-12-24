import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_life_os/core/database/migration_checks.dart';
import 'package:my_life_os/core/database/migrations.dart';
import 'package:my_life_os/features/backup/domain/backup_file.dart';
import 'package:my_life_os/features/finance/presentation/providers/account_provider.dart';
import 'package:my_life_os/features/work/domain/work_entry.dart';
import 'package:my_life_os/features/work/domain/work_job.dart';
import 'package:my_life_os/features/work/presentation/providers/work_provider.dart';
import 'package:my_life_os/features/work/presentation/screens/work_entry_form_screen.dart';
import 'package:my_life_os/features/work/presentation/screens/work_job_form_screen.dart';

WorkJob job({
  WorkPayType payType = WorkPayType.hourly,
  int? rate = 1000, // QAR 10.00
  int? overtimeRate,
  WorkPaySchedule schedule = WorkPaySchedule.daily,
  int? payDay,
  String start = '2026-12-01',
  bool active = true,
}) => WorkJob(
  id: 1,
  company: 'ACME',
  payType: payType,
  rateMinor: rate,
  overtimeRateMinor: overtimeRate,
  paySchedule: schedule,
  payDay: payDay,
  startDate: start,
  isActive: active,
);

void main() {
  group('suggested promised', () {
    test('hourly: basic + overtime at plain rate', () {
      expect(
        WorkJobMath.suggestedPromisedMinor(
          job(),
          basicMinutes: 600,
          overtimeMinutes: 60,
        ),
        11000,
      );
    });
    test('hourly: separate overtime rate applies to OT only', () {
      expect(
        WorkJobMath.suggestedPromisedMinor(
          job(overtimeRate: 1500),
          basicMinutes: 600,
          overtimeMinutes: 30,
        ),
        10000 + 750,
      );
    });
    test('daily: daily rate, OT only with an overtime rate', () {
      final daily = job(payType: WorkPayType.daily, rate: 11000);
      expect(
        WorkJobMath.suggestedPromisedMinor(
          daily,
          basicMinutes: 600,
          overtimeMinutes: 120,
        ),
        11000,
      );
      expect(
        WorkJobMath.suggestedPromisedMinor(
          job(payType: WorkPayType.daily, rate: 11000, overtimeRate: 1000),
          basicMinutes: 600,
          overtimeMinutes: 60,
        ),
        12000,
      );
    });
    test('monthly and unknown rate: no per-day suggestion', () {
      expect(
        WorkJobMath.suggestedPromisedMinor(
          job(payType: WorkPayType.monthly, rate: 200000),
          basicMinutes: 600,
          overtimeMinutes: 0,
        ),
        isNull,
      );
      expect(
        WorkJobMath.suggestedPromisedMinor(
          job(rate: null),
          basicMinutes: 600,
          overtimeMinutes: 0,
        ),
        isNull,
      );
    });
  });

  group('next pay date', () {
    test('daily: today, or start date before starting', () {
      expect(WorkJobMath.nextPayDate(job(), '2026-12-22'), '2026-12-22');
      expect(WorkJobMath.nextPayDate(job(), '2026-11-20'), '2026-12-01');
    });
    test('weekly: next chosen weekday, default start weekday', () {
      // 1 Dec 2026 is a Tuesday; pay Friday (5).
      final weekly = job(schedule: WorkPaySchedule.weekly, payDay: 5);
      expect(WorkJobMath.nextPayDate(weekly, '2026-12-22'), '2026-12-25');
      expect(WorkJobMath.nextPayDate(weekly, '2026-12-25'), '2026-12-25');
      final byStart = job(schedule: WorkPaySchedule.weekly);
      expect(WorkJobMath.nextPayDate(byStart, '2026-12-22'), '2026-12-22');
    });
    test('every 15 days: anchored on start, first pay start+15', () {
      final j = job(schedule: WorkPaySchedule.every15Days);
      expect(WorkJobMath.nextPayDate(j, '2026-12-01'), '2026-12-16');
      expect(WorkJobMath.nextPayDate(j, '2026-12-16'), '2026-12-16');
      expect(WorkJobMath.nextPayDate(j, '2026-12-17'), '2026-12-31');
      expect(WorkJobMath.nextPayDate(j, '2027-01-20'), '2027-01-30');
    });
    test('monthly: chosen day clamped to short month', () {
      final j = job(schedule: WorkPaySchedule.monthlyDate, payDay: 31);
      expect(WorkJobMath.nextPayDate(j, '2027-02-01'), '2027-02-28');
      expect(WorkJobMath.nextPayDate(j, '2027-02-28'), '2027-02-28');
      expect(WorkJobMath.nextPayDate(j, '2027-03-01'), '2027-03-31');
      final tenth = job(schedule: WorkPaySchedule.monthlyDate, payDay: 10);
      expect(WorkJobMath.nextPayDate(tenth, '2026-12-22'), '2027-01-10');
    });
    test('pay due only when reached, owed, and active', () {
      final weekly = job(schedule: WorkPaySchedule.weekly, payDay: 5);
      expect(
        WorkJobMath.isPayDue(weekly, '2026-12-03', owedMinor: 500),
        isFalse,
      );
      expect(
        WorkJobMath.isPayDue(weekly, '2026-12-04', owedMinor: 500),
        isTrue,
      );
      expect(WorkJobMath.isPayDue(weekly, '2026-12-04', owedMinor: 0), isFalse);
      expect(
        WorkJobMath.isPayDue(
          job(schedule: WorkPaySchedule.weekly, payDay: 5, active: false),
          '2026-12-04',
          owedMinor: 500,
        ),
        isFalse,
      );
      final fifteen = job(schedule: WorkPaySchedule.every15Days);
      expect(
        WorkJobMath.isPayDue(fifteen, '2026-12-15', owedMinor: 1),
        isFalse,
      );
      expect(WorkJobMath.isPayDue(fifteen, '2026-12-16', owedMinor: 1), isTrue);
    });
  });

  test('job summary counts only linked entries', () {
    WorkEntry entry(int id, int? jobId, {int? promised, int received = 0}) =>
        WorkEntry(
          id: id,
          kind: WorkKind.duty,
          workDate: '2026-12-0$id',
          basicMinutes: 600,
          overtimeMinutes: 30,
          promisedMinor: promised,
          receivedMinor: received,
          jobId: jobId,
        );
    final summary = WorkJobSummary.from([
      entry(1, 1, promised: 11000, received: 6000),
      entry(2, 1, promised: 11000),
      entry(3, null, promised: 99900),
      entry(4, 2, promised: 99900),
    ], 1);
    expect(summary.dutyDays, 2);
    expect(summary.overtimeMinutes, 60);
    expect(summary.promisedMinor, 22000);
    expect(summary.receivedMinor, 6000);
    expect(summary.owedMinor, 16000);
  });

  test('phone validation accepts global format, refuses junk', () {
    expect(WorkJobMath.isValidPhone('+974 5555 1234'), isTrue);
    expect(WorkJobMath.isValidPhone('+8801712345678'), isTrue);
    expect(WorkJobMath.isValidPhone(''), isTrue);
    expect(WorkJobMath.isValidPhone('abc'), isFalse);
    expect(WorkJobMath.isValidPhone('12'), isFalse);
  });

  test('migration v9 shape check accepts the real SQL, refuses broken', () {
    final v9 = Migrations.all.firstWhere((m) => m.version == 9);
    expect(v9.version, 9);
    final jobsSql = v9.statements.first;
    const entriesSql =
        'CREATE TABLE work_entries (id INTEGER, '
        'job_id INTEGER REFERENCES work_jobs (id) ON DELETE RESTRICT)';
    expect(MigrationChecks.isWorkJobsV9Shape(jobsSql, entriesSql), isTrue);
    expect(
      MigrationChecks.isWorkJobsV9Shape(
        jobsSql,
        'CREATE TABLE work_entries (id INTEGER)',
      ),
      isFalse,
    );
    expect(
      MigrationChecks.isWorkJobsV9Shape(
        jobsSql.replaceAll("'every_15_days'", "'sometimes'"),
        entriesSql,
      ),
      isFalse,
    );
  });

  group('backup with jobs', () {
    Map<String, List<Map<String, Object?>>> tables({int schema = 9}) => {
      'app_settings': [
        {'key': 'currency', 'value': 'QAR', 'updated_at': '2026-12-22'},
      ],
      'accounts': [],
      'categories': [],
      'transactions': [],
      'budgets': [],
      'savings_goals': [],
      'savings_allocations': [],
      'remittances': [],
      'tasks': [],
      if (schema >= 9)
        'work_jobs': [
          {
            'id': 1,
            'company': 'ACME',
            'site': 'Site A',
            'contact_name': 'Foreman',
            'contact_phone': '+974 5555 1234',
            'pay_type': 'daily',
            'rate_minor': 11000,
            'overtime_rate_minor': null,
            'pay_schedule': 'weekly',
            'pay_day': 5,
            'start_date': '2026-12-01',
            'end_date': null,
            'is_active': 1,
            'note': null,
            'created_at': '2026-12-22',
            'updated_at': '2026-12-22',
          },
        ],
      'work_entries': [
        {
          'id': 1,
          'kind': 'duty',
          'work_date': '2026-12-22',
          'basic_minutes': 600,
          'overtime_minutes': 0,
          'title': null,
          'person_name': null,
          'promised_minor': 11000,
          'received_minor': 0,
          if (schema >= 9) 'job_id': 1,
          'currency_code': 'QAR',
          'note': null,
          'created_at': '2026-12-22',
          'updated_at': '2026-12-22',
        },
      ],
      'work_receipts': [],
      'recurring_rules': [],
      'recurring_occurrences': [],
    };

    String encode(Map<String, List<Map<String, Object?>>> t, int schema) =>
        BackupFile.encode(
          exportedAt: DateTime.utc(2026, 12, 22),
          databaseSchemaVersion: schema,
          tables: t,
        );

    test('v9 round-trip keeps job and link', () {
      final backup = BackupFile.decode(
        encode(tables(), 9),
        appSchemaVersion: 9,
      );
      expect(backup.tables['work_jobs']!.single['company'], 'ACME');
      expect(backup.tables['work_entries']!.single['job_id'], 1);
      // Jobs restore before entries so the link target exists.
      expect(
        BackupFile.tablesInRestoreOrder.indexOf('work_jobs'),
        lessThan(BackupFile.tablesInRestoreOrder.indexOf('work_entries')),
      );
    });

    test('older v8 backup restores with jobs empty', () {
      final backup = BackupFile.decode(
        encode(tables(schema: 8), 8),
        appSchemaVersion: 9,
      );
      expect(backup.tables['work_jobs'], isNull);
      expect(backup.tables['work_entries']!.single['job_id'], isNull);
    });

    test('poisoned job rows are refused', () {
      for (final mutate in [
        (Map<String, Object?> r) => r['pay_type'] = 'yearly',
        (Map<String, Object?> r) => r['rate_minor'] = -5,
        (Map<String, Object?> r) => r['pay_day'] = 9, // weekly max 7
        (Map<String, Object?> r) => r['company'] = '  ',
        (Map<String, Object?> r) => r['contact_phone'] = 'call me',
        (Map<String, Object?> r) => r['end_date'] = '2026-11-01',
      ]) {
        final t = tables();
        mutate(t['work_jobs']!.single);
        expect(
          () => BackupFile.decode(encode(t, 9), appSchemaVersion: 9),
          throwsA(isA<BackupException>()),
        );
      }
      // A v9 backup missing the jobs table would wipe jobs: refused.
      final missing = tables()..remove('work_jobs');
      final text = jsonEncode({
        'app': 'My Life OS',
        'backup_format_version': 1,
        'exported_at': '2026-12-22T00:00:00.000Z',
        'database_schema_version': 9,
        'tables': missing,
      });
      expect(
        () => BackupFile.decode(text, appSchemaVersion: 9),
        throwsA(isA<BackupException>()),
      );
    });
  });

  group('widgets', () {
    Future<void> pump(
      WidgetTester tester,
      Widget child, {
      bool dark = false,
      double textScale = 1,
    }) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            workJobsProvider.overrideWith((ref) async => [job()]),
            accountsProvider.overrideWith((ref) async => []),
            pastWorkPeopleProvider.overrideWith((ref) async => []),
          ],
          child: MaterialApp(
            theme: dark ? ThemeData.dark() : ThemeData.light(),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(textScale)),
              child: child!,
            ),
            home: child,
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('job form: only company required, choices visible', (
      tester,
    ) async {
      await pump(tester, const WorkJobFormScreen());
      expect(find.text('Company / job name'), findsOneWidget);
      expect(find.text('Per hour'), findsOneWidget);
      expect(find.text('Every 15 days'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('duty form defaults to job and auto-fills promised', (
      tester,
    ) async {
      await pump(tester, const WorkEntryFormScreen(initialKind: WorkKind.duty));
      expect(find.text('ACME'), findsOneWidget);
      // 10 h x QAR 10.00 auto-filled.
      expect(find.text('100.00'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('job form at 360px, dark, large font: no overflow', (
      tester,
    ) async {
      await pump(tester, const WorkJobFormScreen(), dark: true, textScale: 1.6);
      expect(find.text('Save job'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
