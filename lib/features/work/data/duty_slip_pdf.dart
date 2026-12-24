import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../../core/utils/money.dart';
import '../domain/duty_slip.dart';
import '../domain/slip_formats.dart';
import '../domain/work_entry.dart';

/// Builds a one-page A4 PDF for a duty slip, matching the on-screen
/// preview colours/layout. One builder per format id in the registry
/// (domain/slip_formats.dart); adding Format 4 = one entry there +
/// one builder here + one preview builder.
Future<Uint8List> buildDutySlipPdf(
  DutySlipData data,
  SlipFormatDef format,
) async {
  final doc = pw.Document();
  final page = switch (format.id) {
    'salary_card' => _salaryCard(data),
    'work_summary' => _workSummary(data),
    _ => _monthlyDutySlip(data),
  };
  doc.addPage(
    pw.Page(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(28),
      build: (context) => page,
    ),
  );
  return doc.save();
}

const _maroon = PdfColor.fromInt(0xFF8A1538);
const _maroonDark = PdfColor.fromInt(0xFF5C0E26);
const _maroonSoft = PdfColor.fromInt(0xFFF7E8EC);
const _navy = PdfColor.fromInt(0xFF12263F);
const _goldSoft = PdfColor.fromInt(0xFFFDF3D7);
const _green = PdfColor.fromInt(0xFF0B6E4F);
const _grey = PdfColor.fromInt(0xFF666666);
const _line = PdfColor.fromInt(0xFFCCCCCC);

String _qr(int? minor) =>
    minor == null ? '—' : Money.format(minor).replaceFirst('QAR ', '');
String _ot(int minutes) => minutes == 0 ? '—' : WorkMath.formatMinutes(minutes);

pw.Widget _header(String title, String sub, PdfColor color) {
  return pw.Container(
    width: double.infinity,
    color: color,
    padding: const pw.EdgeInsets.symmetric(horizontal: 14, vertical: 10),
    child: pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Text(
          title,
          style: pw.TextStyle(
            color: PdfColors.white,
            fontSize: 16,
            fontWeight: pw.FontWeight.bold,
          ),
        ),
        pw.Text(
          sub,
          style: const pw.TextStyle(color: PdfColors.white, fontSize: 10),
        ),
      ],
    ),
  );
}

pw.Widget _infoGrid(List<(String, String)> pairs) {
  pw.Widget cell((String, String) pair) => pw.Expanded(
    child: pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 2),
      child: pw.RichText(
        text: pw.TextSpan(
          children: [
            pw.TextSpan(
              text: '${pair.$1}: ',
              style: const pw.TextStyle(color: _grey, fontSize: 10),
            ),
            pw.TextSpan(
              text: pair.$2,
              style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold),
            ),
          ],
        ),
      ),
    ),
  );
  final rows = <pw.Widget>[];
  for (var i = 0; i < pairs.length; i += 2) {
    rows.add(
      pw.Row(
        children: [
          cell(pairs[i]),
          if (i + 1 < pairs.length)
            cell(pairs[i + 1])
          else
            pw.Expanded(child: pw.SizedBox()),
        ],
      ),
    );
  }
  return pw.Padding(
    padding: const pw.EdgeInsets.symmetric(horizontal: 14, vertical: 8),
    child: pw.Column(children: rows),
  );
}

List<(String, String)> _infoPairs(DutySlipData data) {
  final job = data.job;
  return [
    ('Name', data.employeeName),
    ('Month', data.monthLabel),
    ('Company', job?.company ?? '—'),
    ('Site', job?.site ?? '—'),
    ('Through', job?.contactName ?? '—'),
    ('Rate', data.rateLabel),
    ('Pay schedule', data.payScheduleLabel),
    if (job?.contactPhone != null) ('Contact', job!.contactPhone!),
  ];
}

pw.Widget _signatures(String left, String right) {
  return pw.Padding(
    padding: const pw.EdgeInsets.fromLTRB(14, 18, 14, 4),
    child: pw.Row(
      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
      children: [
        pw.Text(
          '$left ____________',
          style: const pw.TextStyle(color: _grey, fontSize: 10),
        ),
        pw.Text(
          '$right ____________',
          style: const pw.TextStyle(color: _grey, fontSize: 10),
        ),
      ],
    ),
  );
}

pw.Widget _boxed(pw.Widget child) => pw.Container(
  decoration: pw.BoxDecoration(
    border: pw.Border.all(color: _line),
    borderRadius: pw.BorderRadius.circular(8),
  ),
  child: pw.ClipRRect(horizontalRadius: 8, verticalRadius: 8, child: child),
);

// --- Format 1: Monthly Duty Slip (two columns, owner split rule) ---

pw.Widget _monthlyDutySlip(DutySlipData data) {
  pw.Widget dayCells(SlipDay? d, {bool divider = false}) {
    final style = pw.TextStyle(
      fontSize: 9,
      color: d?.status == SlipDayStatus.holiday ? _grey : PdfColors.black,
    );
    pw.Widget c(String text, {bool bold = false}) => pw.Expanded(
      child: pw.Container(
        padding: const pw.EdgeInsets.symmetric(vertical: 3),
        decoration: const pw.BoxDecoration(
          border: pw.Border(bottom: pw.BorderSide(color: _line, width: 0.5)),
        ),
        child: pw.Text(
          text,
          textAlign: pw.TextAlign.center,
          style: bold ? style.copyWith(fontWeight: pw.FontWeight.bold) : style,
        ),
      ),
    );
    if (d == null) {
      return pw.Expanded(
        flex: 4,
        child: pw.Row(children: [c(''), c(''), c(''), c('')]),
      );
    }
    return pw.Expanded(
      flex: 4,
      child: pw.Container(
        decoration: divider
            ? const pw.BoxDecoration(
                border: pw.Border(left: pw.BorderSide(color: _line, width: 2)),
              )
            : null,
        child: pw.Row(
          children: [
            c('${d.day}', bold: true),
            c(d.statusLabel),
            c(_ot(d.overtimeMinutes)),
            c(_qr(d.amountMinor)),
          ],
        ),
      ),
    );
  }

  pw.Widget headCells({bool divider = false}) {
    pw.Widget c(String text) => pw.Expanded(
      child: pw.Text(
        text,
        textAlign: pw.TextAlign.center,
        style: pw.TextStyle(
          color: PdfColors.white,
          fontSize: 9,
          fontWeight: pw.FontWeight.bold,
        ),
      ),
    );
    return pw.Expanded(
      flex: 4,
      child: pw.Container(
        decoration: divider
            ? const pw.BoxDecoration(
                border: pw.Border(
                  left: pw.BorderSide(color: PdfColors.white, width: 2),
                ),
              )
            : null,
        child: pw.Row(children: [c('Date'), c('Status'), c('OT'), c('QR')]),
      ),
    );
  }

  final left = data.leftDays;
  final right = data.rightDays;
  final rows = <pw.Widget>[
    pw.Container(
      color: _maroon,
      padding: const pw.EdgeInsets.symmetric(vertical: 5),
      child: pw.Row(children: [headCells(), headCells(divider: true)]),
    ),
    for (var i = 0; i < left.length; i++)
      pw.Row(
        children: [
          dayCells(left[i]),
          dayCells(i < right.length ? right[i] : null, divider: true),
        ],
      ),
  ];

  return _boxed(
    pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        _header(
          'MONTHLY DUTY SLIP',
          '${data.monthLabel} • ${data.daysInMonth} Days',
          _maroonDark,
        ),
        _infoGrid(_infoPairs(data)),
        ...rows,
        pw.Container(
          color: _maroonSoft,
          padding: const pw.EdgeInsets.symmetric(vertical: 10),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceAround,
            children: [
              _bigNumber('${data.dutyDays}', 'Duty Days', _maroonDark),
              _bigNumber(_ot(data.overtimeMinutes), 'Overtime', _maroonDark),
              _bigNumber(
                '${_qr(data.promisedMinor)} QR',
                'Total Payable',
                _maroonDark,
              ),
            ],
          ),
        ),
        if (data.hasReceipts)
          pw.Padding(
            padding: const pw.EdgeInsets.fromLTRB(14, 8, 14, 0),
            child: pw.Text(
              'Paid: ${_qr(data.receivedMinor)} QR    '
              'Balance due: ${_qr(data.owedMinor)} QR',
              style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold),
            ),
          ),
        if (data.extraEntries.isNotEmpty)
          pw.Padding(
            padding: const pw.EdgeInsets.fromLTRB(14, 6, 14, 0),
            child: pw.Text(
              'Extra work this month: ${data.extraEntries.length} job(s), '
              'promised ${_qr(data.extraEntries.fold<int>(0, (s, e) => s + (e.promisedMinor ?? 0)))} QR',
              style: const pw.TextStyle(fontSize: 9, color: _grey),
            ),
          ),
        _signatures('Employee Signature', 'Supervisor'),
      ],
    ),
  );
}

pw.Widget _bigNumber(String value, String label, PdfColor color) {
  return pw.Column(
    children: [
      pw.Text(
        value,
        style: pw.TextStyle(
          fontSize: 16,
          fontWeight: pw.FontWeight.bold,
          color: color,
        ),
      ),
      pw.Text(label, style: const pw.TextStyle(fontSize: 9, color: _grey)),
    ],
  );
}

// --- Format 2: Salary Card ---

pw.Widget _salaryCard(DutySlipData data) {
  pw.Widget row(String label, String qty, String amount, {bool bold = false}) {
    final style = pw.TextStyle(
      fontSize: 10,
      fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
    );
    return pw.Container(
      padding: const pw.EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      decoration: const pw.BoxDecoration(
        border: pw.Border(bottom: pw.BorderSide(color: _line, width: 0.5)),
      ),
      child: pw.Row(
        children: [
          pw.Expanded(flex: 3, child: pw.Text(label, style: style)),
          pw.Expanded(
            child: pw.Text(qty, textAlign: pw.TextAlign.center, style: style),
          ),
          pw.Expanded(
            child: pw.Text(amount, textAlign: pw.TextAlign.right, style: style),
          ),
        ],
      ),
    );
  }

  final extraPromised = data.extraEntries.fold<int>(
    0,
    (s, e) => s + (e.promisedMinor ?? 0),
  );
  return _boxed(
    pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        _header('SALARY CARD', data.monthLabel, _navy),
        _infoGrid(_infoPairs(data)),
        pw.Container(
          color: _navy,
          padding: const pw.EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          child: pw.Row(
            children: [
              pw.Expanded(
                flex: 3,
                child: pw.Text(
                  'Description',
                  style: pw.TextStyle(
                    color: PdfColors.white,
                    fontSize: 10,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
              ),
              pw.Expanded(
                child: pw.Text(
                  'Qty',
                  textAlign: pw.TextAlign.center,
                  style: pw.TextStyle(
                    color: PdfColors.white,
                    fontSize: 10,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
              ),
              pw.Expanded(
                child: pw.Text(
                  'Amount QR',
                  textAlign: pw.TextAlign.right,
                  style: pw.TextStyle(
                    color: PdfColors.white,
                    fontSize: 10,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
        ),
        row(
          'Basic Duty',
          '${data.dutyDays} days',
          _qr(data.promisedMinor - extraPromised),
        ),
        row('Overtime', _ot(data.overtimeMinutes), 'included'),
        if (data.extraEntries.isNotEmpty)
          row(
            'Extra Work',
            '${data.extraEntries.length} job(s)',
            _qr(extraPromised),
          ),
        row('Total Earnings', '', _qr(data.promisedMinor), bold: true),
        row('Advance / Paid', '', '- ${_qr(data.receivedMinor)}'),
        pw.Container(
          color: _goldSoft,
          padding: const pw.EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text(
                'Balance Due',
                style: pw.TextStyle(
                  fontSize: 13,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
              pw.Text(
                '${_qr(data.owedMinor)} QR',
                style: pw.TextStyle(
                  fontSize: 13,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
            ],
          ),
        ),
        _signatures('Received By', 'Paid By'),
      ],
    ),
  );
}

// --- Format 3: Work Summary ---

pw.Widget _workSummary(DutySlipData data) {
  pw.Widget tile(String value, String label) => pw.Expanded(
    child: pw.Container(
      margin: const pw.EdgeInsets.all(4),
      padding: const pw.EdgeInsets.symmetric(vertical: 12),
      decoration: pw.BoxDecoration(
        color: const PdfColor.fromInt(0xFFE8F3EE),
        borderRadius: pw.BorderRadius.circular(8),
      ),
      child: pw.Column(
        children: [
          pw.Text(
            value,
            style: pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold),
          ),
          pw.Text(label, style: const pw.TextStyle(fontSize: 9, color: _grey)),
        ],
      ),
    ),
  );
  return _boxed(
    pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        _header('WORK SUMMARY', data.monthLabel, _green),
        pw.Padding(
          padding: const pw.EdgeInsets.all(8),
          child: pw.Row(
            children: [
              tile('${data.dutyDays}', 'Duty Days'),
              tile(_ot(data.overtimeMinutes), 'Overtime'),
              tile(_qr(data.promisedMinor), 'Total QR'),
            ],
          ),
        ),
        _infoGrid([
          ('Name', data.employeeName),
          ('Company', data.job?.company ?? '—'),
          ('Site', data.job?.site ?? '—'),
          ('Through', data.job?.contactName ?? '—'),
          ('Paid', '${_qr(data.receivedMinor)} QR'),
          ('Balance due', '${_qr(data.owedMinor)} QR'),
          if (data.extraEntries.isNotEmpty)
            ('Extra work', '${data.extraEntries.length} job(s)'),
        ]),
        _signatures('Signature', 'Date'),
      ],
    ),
  );
}
