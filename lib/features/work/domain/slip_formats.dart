/// Duty-slip FORMAT REGISTRY.
///
/// To add a new format later (owner request 2026-12-24):
/// 1. Add one entry to [slipFormats] below with the next number,
///    a nice name and a one-line description.
/// 2. Add one preview builder in
///    presentation/widgets/slip_preview.dart and one PDF builder in
///    data/duty_slip_pdf.dart, keyed by the same [SlipFormatDef.id].
/// Nothing else changes: the export screen lists formats from this
/// registry, so the new one appears in the picker automatically.
class SlipFormatDef {
  const SlipFormatDef({
    required this.id,
    required this.number,
    required this.name,
    required this.description,
  });

  /// Stable id used by preview/PDF builders. Never reuse an id.
  final String id;

  /// Shown to the owner as "Format 1", "Format 2", ...
  final int number;
  final String name;
  final String description;

  String get pickerLabel => 'Format $number — $name';
}

const List<SlipFormatDef> slipFormats = [
  SlipFormatDef(
    id: 'monthly_duty_slip',
    number: 1,
    name: 'Monthly Duty Slip',
    description: 'Full month in two columns (15/16 + rest), date by date.',
  ),
  SlipFormatDef(
    id: 'salary_card',
    number: 2,
    name: 'Salary Card',
    description: 'Short card: basic, overtime, paid and balance due.',
  ),
  SlipFormatDef(
    id: 'work_summary',
    number: 3,
    name: 'Work Summary',
    description: 'Big numbers: duty days, overtime and total.',
  ),
];

SlipFormatDef slipFormatById(String id) =>
    slipFormats.firstWhere((f) => f.id == id, orElse: () => slipFormats.first);
