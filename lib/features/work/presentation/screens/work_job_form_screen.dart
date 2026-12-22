import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/utils/app_dates.dart';
import '../../../../core/utils/error_text.dart';
import '../../../../core/utils/money.dart';
import '../../domain/work_job.dart';
import '../providers/work_provider.dart';

/// Add / edit a job profile. Entered once when work starts; only
/// the company name is required, everything else is optional.
class WorkJobFormScreen extends ConsumerStatefulWidget {
  const WorkJobFormScreen({super.key, this.job});

  final WorkJob? job;

  @override
  ConsumerState<WorkJobFormScreen> createState() => _WorkJobFormScreenState();
}

class _WorkJobFormScreenState extends ConsumerState<WorkJobFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _company;
  late final TextEditingController _site;
  late final TextEditingController _contactName;
  late final TextEditingController _contactPhone;
  late final TextEditingController _rate;
  late final TextEditingController _overtimeRate;
  late final TextEditingController _note;
  late WorkPayType _payType;
  late WorkPaySchedule _paySchedule;
  int? _payDay;
  late DateTime _startDate;
  DateTime? _endDate;
  bool _saving = false;

  bool get _isEditing => widget.job != null;

  @override
  void initState() {
    super.initState();
    final job = widget.job;
    _company = TextEditingController(text: job?.company ?? '');
    _site = TextEditingController(text: job?.site ?? '');
    _contactName = TextEditingController(text: job?.contactName ?? '');
    _contactPhone = TextEditingController(text: job?.contactPhone ?? '');
    _rate = TextEditingController(
      text: job?.rateMinor != null ? Money.toPlainText(job!.rateMinor!) : '',
    );
    _overtimeRate = TextEditingController(
      text: job?.overtimeRateMinor != null
          ? Money.toPlainText(job!.overtimeRateMinor!)
          : '',
    );
    _note = TextEditingController(text: job?.note ?? '');
    _payType = job?.payType ?? WorkPayType.hourly;
    _paySchedule = job?.paySchedule ?? WorkPaySchedule.daily;
    _payDay = job?.payDay;
    _startDate = job != null ? AppDates.fromDb(job.startDate) : DateTime.now();
    _endDate = job?.endDate != null ? AppDates.fromDb(job!.endDate!) : null;
  }

  @override
  void dispose() {
    for (final c in [
      _company,
      _site,
      _contactName,
      _contactPhone,
      _rate,
      _overtimeRate,
      _note,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  String get _rateLabel => switch (_payType) {
    WorkPayType.hourly => 'Rate per hour (QAR, optional)',
    WorkPayType.daily => 'Rate per day (QAR, optional)',
    WorkPayType.monthly => 'Monthly amount (QAR, optional)',
  };

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      final repository = ref.read(workRepositoryProvider);
      final rate = _rate.text.trim().isEmpty
          ? null
          : Money.parseToMinor(_rate.text);
      final overtimeRate = _overtimeRate.text.trim().isEmpty
          ? null
          : Money.parseToMinor(_overtimeRate.text);
      final payDay =
          (_paySchedule == WorkPaySchedule.weekly ||
              _paySchedule == WorkPaySchedule.monthlyDate)
          ? _payDay
          : null;
      if (_isEditing) {
        await repository.updateJob(
          id: widget.job!.id,
          company: _company.text,
          site: _site.text,
          contactName: _contactName.text,
          contactPhone: _contactPhone.text,
          payType: _payType,
          rateMinor: rate,
          overtimeRateMinor: overtimeRate,
          paySchedule: _paySchedule,
          payDay: payDay,
          startDate: AppDates.toDb(_startDate),
          endDate: _endDate == null ? null : AppDates.toDb(_endDate!),
          note: _note.text,
        );
      } else {
        await repository.addJob(
          company: _company.text,
          site: _site.text,
          contactName: _contactName.text,
          contactPhone: _contactPhone.text,
          payType: _payType,
          rateMinor: rate,
          overtimeRateMinor: overtimeRate,
          paySchedule: _paySchedule,
          payDay: payDay,
          startDate: AppDates.toDb(_startDate),
          endDate: _endDate == null ? null : AppDates.toDb(_endDate!),
          note: _note.text,
        );
      }
      refreshWorkData(ref);
      if (mounted) Navigator.of(context).pop();
    } catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(ErrorText.friendly(error, action: 'save the job')),
        ),
      );
    }
  }

  Widget _dateTile(
    String label,
    DateTime? date,
    ValueChanged<DateTime?> onPicked, {
    bool clearable = false,
  }) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Icons.calendar_today_outlined),
      title: Text(label),
      subtitle: Text(date == null ? 'Not set' : AppDates.display(date)),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (clearable && date != null)
            IconButton(
              tooltip: 'Clear',
              onPressed: () => onPicked(null),
              icon: const Icon(Icons.clear),
            ),
          const Icon(Icons.edit_outlined),
        ],
      ),
      onTap: () async {
        final picked = await showDatePicker(
          context: context,
          initialDate: date ?? DateTime.now(),
          firstDate: DateTime(2000),
          lastDate: DateTime(2100),
        );
        if (picked != null) onPicked(picked);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(_isEditing ? 'Edit job' : 'Add job')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Enter this once when the work starts. '
                      'Daily duty then only picks this job.',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _company,
                      textCapitalization: TextCapitalization.words,
                      decoration: const InputDecoration(
                        labelText: 'Company / job name',
                        prefixIcon: Icon(Icons.business_outlined),
                      ),
                      validator: (value) => (value ?? '').trim().isEmpty
                          ? 'Enter the company / job name'
                          : null,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _site,
                      textCapitalization: TextCapitalization.words,
                      decoration: const InputDecoration(
                        labelText: 'Site / workplace (optional)',
                        prefixIcon: Icon(Icons.place_outlined),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _contactName,
                      textCapitalization: TextCapitalization.words,
                      decoration: const InputDecoration(
                        labelText: 'Through whom (name, optional)',
                        prefixIcon: Icon(Icons.person_outline),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _contactPhone,
                      keyboardType: TextInputType.phone,
                      decoration: const InputDecoration(
                        labelText: 'Their phone (optional)',
                        hintText: '+974 5555 1234',
                        prefixIcon: Icon(Icons.phone_outlined),
                      ),
                      validator: (value) =>
                          WorkJobMath.isValidPhone(value ?? '')
                          ? null
                          : 'Use the full number, for example +974 5555 1234',
                    ),
                    const SizedBox(height: 20),
                    Text(
                      'Pay type',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    SegmentedButton<WorkPayType>(
                      segments: const [
                        ButtonSegment(
                          value: WorkPayType.hourly,
                          label: Text('Per hour'),
                        ),
                        ButtonSegment(
                          value: WorkPayType.daily,
                          label: Text('Per day'),
                        ),
                        ButtonSegment(
                          value: WorkPayType.monthly,
                          label: Text('Monthly'),
                        ),
                      ],
                      selected: {_payType},
                      onSelectionChanged: (s) =>
                          setState(() => _payType = s.first),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _rate,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: _rateLabel,
                        prefixText: 'QAR ',
                        helperText: 'Leave empty if not known yet.',
                      ),
                      validator: (value) =>
                          Money.validateAmountText(value, allowEmpty: true),
                    ),
                    if (_payType != WorkPayType.monthly) ...[
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _overtimeRate,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Overtime rate per hour (QAR, optional)',
                          prefixText: 'QAR ',
                        ),
                        validator: (value) =>
                            Money.validateAmountText(value, allowEmpty: true),
                      ),
                    ],
                    const SizedBox(height: 20),
                    Text(
                      'Pay arrives',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final schedule in WorkPaySchedule.values)
                          ChoiceChip(
                            label: Text(schedule.label),
                            selected: _paySchedule == schedule,
                            onSelected: (_) => setState(() {
                              _paySchedule = schedule;
                              _payDay = null;
                            }),
                          ),
                      ],
                    ),
                    if (_paySchedule == WorkPaySchedule.weekly) ...[
                      const SizedBox(height: 12),
                      DropdownButtonFormField<int?>(
                        initialValue: _payDay,
                        decoration: const InputDecoration(
                          labelText: 'Pay weekday',
                        ),
                        items: const [
                          DropdownMenuItem<int?>(
                            value: null,
                            child: Text('Same weekday as start'),
                          ),
                          DropdownMenuItem(value: 1, child: Text('Monday')),
                          DropdownMenuItem(value: 2, child: Text('Tuesday')),
                          DropdownMenuItem(value: 3, child: Text('Wednesday')),
                          DropdownMenuItem(value: 4, child: Text('Thursday')),
                          DropdownMenuItem(value: 5, child: Text('Friday')),
                          DropdownMenuItem(value: 6, child: Text('Saturday')),
                          DropdownMenuItem(value: 7, child: Text('Sunday')),
                        ],
                        onChanged: (value) => setState(() => _payDay = value),
                      ),
                    ],
                    if (_paySchedule == WorkPaySchedule.monthlyDate) ...[
                      const SizedBox(height: 12),
                      DropdownButtonFormField<int?>(
                        initialValue: _payDay,
                        decoration: const InputDecoration(
                          labelText: 'Pay day of month',
                          helperText:
                              'Short months use their last day '
                              '(31 becomes 28/29 in February).',
                        ),
                        items: [
                          const DropdownMenuItem<int?>(
                            value: null,
                            child: Text('Same day as start'),
                          ),
                          for (var day = 1; day <= 31; day++)
                            DropdownMenuItem(value: day, child: Text('$day')),
                        ],
                        onChanged: (value) => setState(() => _payDay = value),
                      ),
                    ],
                    const SizedBox(height: 8),
                    _dateTile(
                      'Start date',
                      _startDate,
                      (date) => setState(() => _startDate = date!),
                    ),
                    _dateTile(
                      'End date (optional)',
                      _endDate,
                      (date) => setState(() => _endDate = date),
                      clearable: true,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _note,
                      maxLines: 2,
                      decoration: const InputDecoration(
                        labelText: 'Note (optional)',
                      ),
                    ),
                    const SizedBox(height: 20),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: _saving ? null : _save,
                        child: Text(_saving ? 'Saving…' : 'Save job'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
