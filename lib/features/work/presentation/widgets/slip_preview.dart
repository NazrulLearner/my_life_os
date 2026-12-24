import 'package:flutter/material.dart';

import '../../../../core/utils/money.dart';
import '../../domain/duty_slip.dart';
import '../../domain/slip_formats.dart';
import '../../domain/work_entry.dart';

/// Live preview of a duty slip, matching the exported PDF design.
/// One builder per format id in the registry
/// (domain/slip_formats.dart); adding Format 4 = one entry there +
/// one builder here + one PDF builder.
class SlipPreview extends StatelessWidget {
  const SlipPreview({super.key, required this.data, required this.format});

  final DutySlipData data;
  final SlipFormatDef format;

  @override
  Widget build(BuildContext context) {
    return switch (format.id) {
      'salary_card' => _SalaryCardPreview(data),
      'work_summary' => _WorkSummaryPreview(data),
      _ => _MonthlyDutySlipPreview(data),
    };
  }
}

const _maroon = Color(0xFF8A1538);
const _maroonDark = Color(0xFF5C0E26);
const _maroonSoft = Color(0xFFF7E8EC);
const _navy = Color(0xFF12263F);
const _goldSoft = Color(0xFFFDF3D7);
const _green = Color(0xFF0B6E4F);

String _qr(int? minor) =>
    minor == null ? '—' : Money.format(minor).replaceFirst('QAR ', '');
String _ot(int minutes) => minutes == 0 ? '—' : WorkMath.formatMinutes(minutes);

class _SlipCard extends StatelessWidget {
  const _SlipCard({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Card(
      clipBehavior: Clip.antiAlias,
      margin: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }
}

class _SlipHeader extends StatelessWidget {
  const _SlipHeader(this.title, this.sub, this.color);
  final String title;
  final String sub;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: color,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 16,
              fontWeight: FontWeight.bold,
            ),
          ),
          Text(
            sub,
            style: const TextStyle(color: Colors.white70, fontSize: 11),
          ),
        ],
      ),
    );
  }
}

class _InfoGrid extends StatelessWidget {
  const _InfoGrid(this.pairs);
  final List<(String, String)> pairs;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    Widget cell((String, String) pair) => Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: RichText(
          text: TextSpan(
            style: DefaultTextStyle.of(context).style.copyWith(fontSize: 12),
            children: [
              TextSpan(
                text: '${pair.$1}: ',
                style: TextStyle(color: muted),
              ),
              TextSpan(
                text: pair.$2,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ],
          ),
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      child: Column(
        children: [
          for (var i = 0; i < pairs.length; i += 2)
            Row(
              children: [
                cell(pairs[i]),
                if (i + 1 < pairs.length)
                  cell(pairs[i + 1])
                else
                  const Expanded(child: SizedBox()),
              ],
            ),
        ],
      ),
    );
  }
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

class _Signatures extends StatelessWidget {
  const _Signatures(this.left, this.right);
  final String left;
  final String right;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      fontSize: 11,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 18, 14, 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(child: Text('$left ____________', style: style)),
          Flexible(
            child: Text(
              '$right ____________',
              style: style,
              textAlign: TextAlign.right,
            ),
          ),
        ],
      ),
    );
  }
}

class _BigNumber extends StatelessWidget {
  const _BigNumber(this.value, this.label, this.color);
  final String value;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Flexible(
      child: Column(
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.bold,
                color: color,
              ),
            ),
          ),
          Text(
            label,
            style: const TextStyle(fontSize: 10, color: Colors.black54),
          ),
        ],
      ),
    );
  }
}

// --- Format 1: Monthly Duty Slip ---

class _MonthlyDutySlipPreview extends StatelessWidget {
  const _MonthlyDutySlipPreview(this.data);
  final DutySlipData data;

  @override
  Widget build(BuildContext context) {
    Widget dayCells(SlipDay? d, {bool divider = false}) {
      final holiday = d?.status == SlipDayStatus.holiday;
      final style = TextStyle(
        fontSize: 11,
        color: holiday ? Theme.of(context).colorScheme.onSurfaceVariant : null,
      );
      Widget c(String text, {bool bold = false}) => Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 4),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: Theme.of(context).dividerColor,
                width: 0.5,
              ),
            ),
          ),
          child: Text(
            text,
            textAlign: TextAlign.center,
            style: bold ? style.copyWith(fontWeight: FontWeight.bold) : style,
          ),
        ),
      );
      return Expanded(
        flex: 4,
        child: Container(
          decoration: divider
              ? BoxDecoration(
                  border: Border(
                    left: BorderSide(
                      color: Theme.of(context).dividerColor,
                      width: 2,
                    ),
                  ),
                )
              : null,
          child: Row(
            children: d == null
                ? [c(''), c(''), c(''), c('')]
                : [
                    c('${d.day}', bold: true),
                    c(d.statusLabel),
                    c(_ot(d.overtimeMinutes)),
                    c(_qr(d.amountMinor)),
                  ],
          ),
        ),
      );
    }

    Widget headCells({bool divider = false}) {
      Widget c(String text) => Expanded(
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 11,
            fontWeight: FontWeight.bold,
          ),
        ),
      );
      return Expanded(
        flex: 4,
        child: Container(
          decoration: divider
              ? const BoxDecoration(
                  border: Border(
                    left: BorderSide(color: Colors.white, width: 2),
                  ),
                )
              : null,
          child: Row(children: [c('Date'), c('Status'), c('OT'), c('QR')]),
        ),
      );
    }

    final left = data.leftDays;
    final right = data.rightDays;
    return _SlipCard(
      children: [
        _SlipHeader(
          'MONTHLY DUTY SLIP',
          '${data.monthLabel} • ${data.daysInMonth} Days',
          _maroonDark,
        ),
        _InfoGrid(_infoPairs(data)),
        Container(
          color: _maroon,
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(children: [headCells(), headCells(divider: true)]),
        ),
        for (var i = 0; i < left.length; i++)
          Row(
            children: [
              dayCells(left[i]),
              dayCells(i < right.length ? right[i] : null, divider: true),
            ],
          ),
        Container(
          color: _maroonSoft,
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              _BigNumber('${data.dutyDays}', 'Duty Days', _maroonDark),
              _BigNumber(_ot(data.overtimeMinutes), 'Overtime', _maroonDark),
              _BigNumber(
                '${_qr(data.promisedMinor)} QR',
                'Total Payable',
                _maroonDark,
              ),
            ],
          ),
        ),
        if (data.hasReceipts)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
            child: Text(
              'Paid: ${_qr(data.receivedMinor)} QR    '
              'Balance due: ${_qr(data.owedMinor)} QR',
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
            ),
          ),
        if (data.extraEntries.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 0),
            child: Text(
              'Extra work this month: ${data.extraEntries.length} job(s), '
              'promised ${_qr(data.extraEntries.fold<int>(0, (s, e) => s + (e.promisedMinor ?? 0)))} QR',
              style: TextStyle(
                fontSize: 11,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        const _Signatures('Employee Signature', 'Supervisor'),
      ],
    );
  }
}

// --- Format 2: Salary Card ---

class _SalaryCardPreview extends StatelessWidget {
  const _SalaryCardPreview(this.data);
  final DutySlipData data;

  @override
  Widget build(BuildContext context) {
    Widget row(String label, String qty, String amount, {bool bold = false}) {
      final style = TextStyle(
        fontSize: 12,
        fontWeight: bold ? FontWeight.bold : FontWeight.normal,
      );
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: Theme.of(context).dividerColor,
              width: 0.5,
            ),
          ),
        ),
        child: Row(
          children: [
            Expanded(flex: 3, child: Text(label, style: style)),
            Expanded(
              child: Text(qty, textAlign: TextAlign.center, style: style),
            ),
            Expanded(
              child: Text(amount, textAlign: TextAlign.right, style: style),
            ),
          ],
        ),
      );
    }

    final extraPromised = data.extraEntries.fold<int>(
      0,
      (s, e) => s + (e.promisedMinor ?? 0),
    );
    return _SlipCard(
      children: [
        _SlipHeader('SALARY CARD', data.monthLabel, _navy),
        _InfoGrid(_infoPairs(data)),
        Container(
          color: _navy,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          child: const Row(
            children: [
              Expanded(
                flex: 3,
                child: Text(
                  'Description',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              Expanded(
                child: Text(
                  'Qty',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              Expanded(
                child: Text(
                  'Amount QR',
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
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
        Container(
          color: _goldSoft,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Balance Due',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                  color: Colors.black87,
                ),
              ),
              Text(
                '${_qr(data.owedMinor)} QR',
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                  color: Colors.black87,
                ),
              ),
            ],
          ),
        ),
        const _Signatures('Received By', 'Paid By'),
      ],
    );
  }
}

// --- Format 3: Work Summary ---

class _WorkSummaryPreview extends StatelessWidget {
  const _WorkSummaryPreview(this.data);
  final DutySlipData data;

  @override
  Widget build(BuildContext context) {
    Widget tile(String value, String label) => Expanded(
      child: Container(
        margin: const EdgeInsets.all(4),
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          children: [
            Text(
              value,
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
            ),
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
    return _SlipCard(
      children: [
        _SlipHeader('WORK SUMMARY', data.monthLabel, _green),
        Padding(
          padding: const EdgeInsets.all(8),
          child: Row(
            children: [
              tile('${data.dutyDays}', 'Duty Days'),
              tile(_ot(data.overtimeMinutes), 'Overtime'),
              tile(_qr(data.promisedMinor), 'Total QR'),
            ],
          ),
        ),
        _InfoGrid([
          ('Name', data.employeeName),
          ('Company', data.job?.company ?? '—'),
          ('Site', data.job?.site ?? '—'),
          ('Through', data.job?.contactName ?? '—'),
          ('Paid', '${_qr(data.receivedMinor)} QR'),
          ('Balance due', '${_qr(data.owedMinor)} QR'),
          if (data.extraEntries.isNotEmpty)
            ('Extra work', '${data.extraEntries.length} job(s)'),
        ]),
        const _Signatures('Signature', 'Date'),
      ],
    );
  }
}
