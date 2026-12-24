import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_life_os/features/work/data/duty_slip_pdf.dart';
import 'package:my_life_os/features/work/domain/duty_slip.dart';
import 'package:my_life_os/features/work/domain/slip_formats.dart';
import 'package:my_life_os/features/work/domain/work_entry.dart';
import 'package:my_life_os/features/work/domain/work_job.dart';
import 'package:my_life_os/features/work/presentation/widgets/slip_preview.dart';

WorkEntry duty(
  String date, {
  int? promised,
  int received = 0,
  int overtime = 0,
  int? jobId = 1,
  int receipts = 0,
}) => WorkEntry(
  id: date.hashCode,
  kind: WorkKind.duty,
  workDate: date,
  basicMinutes: 600,
  overtimeMinutes: overtime,
  promisedMinor: promised,
  receivedMinor: received,
  jobId: jobId,
  receiptCount: receipts,
);

const job = WorkJob(
  id: 1,
  company: 'ABC Contracting',
  site: 'Al Wakrah',
  contactName: 'Mohsin Bhai',
  payType: WorkPayType.daily,
  rateMinor: 10000,
  overtimeRateMinor: 1000,
  paySchedule: WorkPaySchedule.monthlyDate,
  payDay: 5,
  startDate: '2026-12-01',
);

void main() {
  group('column split rule', () {
    test('31 -> 16+15, 30 -> 15+15, 29 -> 15+14, 28 -> 15+13', () {
      expect(DutySlipData.columnSplit(31), (left: 16, right: 15));
      expect(DutySlipData.columnSplit(30), (left: 15, right: 15));
      expect(DutySlipData.columnSplit(29), (left: 15, right: 14));
      expect(DutySlipData.columnSplit(28), (left: 15, right: 13));
    });
  });

  group('slip data', () {
    // Dec 2026: Fridays are 4, 11, 18, 25.
    final entries = [
      duty('2026-12-01', promised: 10000, received: 10000, receipts: 1),
      duty('2026-12-02', overtime: 120), // promised from rate: 100 + 20
      duty('2026-12-03', promised: 9000, received: 4000, receipts: 1),
      duty('2026-12-04'), // Friday WITH entry -> Present, not Holiday
      duty('2026-12-07', promised: 10000, jobId: 2), // other job
      const WorkEntry(
        id: 99,
        kind: WorkKind.extra,
        workDate: '2026-12-10',
        basicMinutes: 0,
        overtimeMinutes: 0,
        title: 'Plumbing',
        personName: 'Karim',
        promisedMinor: 5000,
        receivedMinor: 5000,
        jobId: 1,
        receiptCount: 1,
      ),
    ];

    test('status, amounts and totals from real entries only', () {
      final data = DutySlipData.build(
        entries: entries,
        job: job,
        noJobOnly: false,
        monthKey: '2026-12',
        employeeName: 'Nazrul',
      );
      expect(data.daysInMonth, 31);
      expect(data.leftDays.length, 16);
      expect(data.rightDays.length, 15);
      expect(data.days[0].status, SlipDayStatus.present);
      expect(data.days[1].amountMinor, 12000); // rate fallback + OT
      expect(data.days[3].status, SlipDayStatus.present); // Friday entry
      expect(data.days[10].status, SlipDayStatus.holiday); // Fri 11th
      expect(data.days[4].status, SlipDayStatus.none); // Sat 5th, no entry
      expect(data.days[4].amountMinor, isNull); // never invented
      expect(data.dutyDays, 4);
      expect(data.overtimeMinutes, 120);
      // 100 + 120 + 90 + 100 (rate) + 50 extra = 460
      expect(data.promisedMinor, 46000);
      expect(data.receivedMinor, 19000);
      expect(data.owedMinor, 27000);
      expect(data.hasReceipts, isTrue);
      expect(data.extraEntries.length, 1);
      expect(data.rateLabel, contains('/ day'));
    });

    test('February 2027 splits 15+13', () {
      final data = DutySlipData.build(
        entries: const [],
        job: null,
        noJobOnly: false,
        monthKey: '2027-02',
        employeeName: '',
      );
      expect(data.daysInMonth, 28);
      expect(data.leftDays.length, 15);
      expect(data.rightDays.length, 13);
      expect(data.employeeName, 'Nazrul'); // default
      expect(data.promisedMinor, 0);
    });
  });

  group('registry', () {
    test('three named, numbered formats', () {
      expect(slipFormats.length, 3);
      expect(slipFormats.map((f) => f.number), [1, 2, 3]);
      expect(slipFormats[0].name, 'Monthly Duty Slip');
      expect(slipFormats[1].name, 'Salary Card');
      expect(slipFormats[2].name, 'Work Summary');
      expect(slipFormatById('salary_card').number, 2);
    });
  });

  group('exports', () {
    final data = DutySlipData.build(
      entries: [duty('2026-12-01', promised: 10000)],
      job: job,
      noJobOnly: false,
      monthKey: '2026-12',
      employeeName: 'Nazrul',
    );

    test('CSV has BOM, day rows and totals', () {
      final bytes = dutySlipCsv(data, slipFormats.first.pickerLabel);
      expect(bytes.sublist(0, 3), [0xEF, 0xBB, 0xBF]);
      final text = utf8.decode(bytes.sublist(3));
      expect(text, contains('2026-12-01,Present,,100.00'));
      expect(text, contains('2026-12-04,Holiday,,0.00'));
      expect(text, contains('Total payable QR,100.00'));
      expect(text, contains('\r\n'));
    });

    test('PDF bytes generated for all three formats', () async {
      for (final format in slipFormats) {
        final bytes = await buildDutySlipPdf(data, format);
        expect(bytes.length, greaterThan(1000), reason: format.name);
        expect(String.fromCharCodes(bytes.sublist(0, 4)), '%PDF');
      }
    });

    test('filenames', () {
      expect(
        dutySlipFileName('2026-12', 1, 'pdf'),
        'duty-slip_2026-12_format1.pdf',
      );
      expect(
        dutySlipFileName('2026-12', 2, 'csv'),
        'duty-slip_2026-12_format2.csv',
      );
    });
  });

  group('preview widget', () {
    final data = DutySlipData.build(
      entries: [duty('2026-12-01', promised: 10000, overtime: 60)],
      job: job,
      noJobOnly: false,
      monthKey: '2026-12',
      employeeName: 'Nazrul',
    );

    for (final format in slipFormats) {
      testWidgets('${format.pickerLabel} preview at 360px', (tester) async {
        tester.view.physicalSize = const Size(360, 1400);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: SlipPreview(data: data, format: format),
              ),
            ),
          ),
        );
        expect(find.textContaining('Nazrul', findRichText: true), findsWidgets);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('format 1 preview dark + large font, no overflow', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.6)),
            child: Scaffold(
              body: SingleChildScrollView(
                child: SlipPreview(data: data, format: slipFormats.first),
              ),
            ),
          ),
        ),
      );
      expect(find.text('MONTHLY DUTY SLIP'), findsOneWidget);
      expect(find.text('Present'), findsWidgets);
      expect(find.text('Holiday'), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  });
}
