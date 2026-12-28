import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/i18n/language_scope.dart';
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
    WorkPayType.hourly => context.tr(
      'Rate per hour (QAR, optional)',
      'ঘণ্টার রেট (QAR, ঐচ্ছিক)',
    ),
    WorkPayType.daily => context.tr(
      'Rate per day (QAR, optional)',
      'দিনের রেট (QAR, ঐচ্ছিক)',
    ),
    WorkPayType.monthly => context.tr(
      'Monthly amount (QAR, optional)',
      'মাসিক টাকার পরিমাণ (QAR, ঐচ্ছিক)',
    ),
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
      subtitle: Text(
        date == null
            ? context.tr('Not set', 'দেওয়া হয়নি')
            : AppDates.display(date),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (clearable && date != null)
            IconButton(
              tooltip: context.tr('Clear', 'মুছে ফেলুন'),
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
      appBar: AppBar(
        title: Text(
          _isEditing
              ? context.tr('Edit job', 'চাকরি এডিট করুন')
              : context.tr('Add job', 'চাকরি যোগ করুন'),
        ),
      ),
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
                      context.tr(
                        'Enter this once when the work starts. '
                            'Daily duty then only picks this job.',
                        'কাজ শুরু হলে এটি একবার লিখুন। '
                            'তারপর প্রতিদিনের ডিউটিতে শুধু এই চাকরিটা বেছে নিলেই হবে।',
                      ),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _company,
                      textCapitalization: TextCapitalization.words,
                      decoration: InputDecoration(
                        labelText: context.tr(
                          'Company / job name',
                          'কোম্পানি / চাকরির নাম',
                        ),
                        prefixIcon: const Icon(Icons.business_outlined),
                      ),
                      validator: (value) => (value ?? '').trim().isEmpty
                          ? context.tr(
                              'Enter the company / job name',
                              'কোম্পানি / চাকরির নাম লিখুন',
                            )
                          : null,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _site,
                      textCapitalization: TextCapitalization.words,
                      decoration: InputDecoration(
                        labelText: context.tr(
                          'Site / workplace (optional)',
                          'সাইট / কাজের জায়গা (ঐচ্ছিক)',
                        ),
                        prefixIcon: const Icon(Icons.place_outlined),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _contactName,
                      textCapitalization: TextCapitalization.words,
                      decoration: InputDecoration(
                        labelText: context.tr(
                          'Through whom (name, optional)',
                          'কার মাধ্যমে (নাম, ঐচ্ছিক)',
                        ),
                        prefixIcon: const Icon(Icons.person_outline),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _contactPhone,
                      keyboardType: TextInputType.phone,
                      decoration: InputDecoration(
                        labelText: context.tr(
                          'Their phone (optional)',
                          'তার ফোন (ঐচ্ছিক)',
                        ),
                        hintText: '+974 5555 1234',
                        prefixIcon: const Icon(Icons.phone_outlined),
                      ),
                      validator: (value) =>
                          WorkJobMath.isValidPhone(value ?? '')
                          ? null
                          : context.tr(
                              'Use the full number, for example +974 5555 1234',
                              'পুরো নম্বর দিন, যেমন +974 5555 1234',
                            ),
                    ),
                    const SizedBox(height: 20),
                    Text(
                      context.tr('Pay type', 'বেতনের ধরন'),
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    SegmentedButton<WorkPayType>(
                      segments: [
                        ButtonSegment(
                          value: WorkPayType.hourly,
                          label: Text(context.tr('Per hour', 'ঘণ্টা হিসেবে')),
                        ),
                        ButtonSegment(
                          value: WorkPayType.daily,
                          label: Text(context.tr('Per day', 'দিন হিসেবে')),
                        ),
                        ButtonSegment(
                          value: WorkPayType.monthly,
                          label: Text(context.tr('Monthly', 'মাসিক')),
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
                        helperText: context.tr(
                          'Leave empty if not known yet.',
                          'এখনো জানা না থাকলে খালি রাখুন।',
                        ),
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
                        decoration: InputDecoration(
                          labelText: context.tr(
                            'Overtime rate per hour (QAR, optional)',
                            'ঘণ্টার ওভারটাইম রেট (QAR, ঐচ্ছিক)',
                          ),
                          prefixText: 'QAR ',
                        ),
                        validator: (value) =>
                            Money.validateAmountText(value, allowEmpty: true),
                      ),
                    ],
                    const SizedBox(height: 20),
                    Text(
                      context.tr('Pay arrives', 'বেতন আসে'),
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
                            label: Text(
                              context.tr(schedule.label, switch (schedule) {
                                WorkPaySchedule.daily => 'প্রতিদিন',
                                WorkPaySchedule.weekly => 'সাপ্তাহিক',
                                WorkPaySchedule.every15Days => 'প্রতি 15 দিনে',
                                WorkPaySchedule.monthlyDate =>
                                  'মাসের নির্দিষ্ট তারিখে',
                              }),
                            ),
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
                        decoration: InputDecoration(
                          labelText: context.tr('Pay weekday', 'বেতনের বার'),
                        ),
                        items: [
                          DropdownMenuItem<int?>(
                            value: null,
                            child: Text(
                              context.tr(
                                'Same weekday as start',
                                'শুরুর দিনের বারেই',
                              ),
                            ),
                          ),
                          DropdownMenuItem(
                            value: 1,
                            child: Text(context.tr('Monday', 'সোমবার')),
                          ),
                          DropdownMenuItem(
                            value: 2,
                            child: Text(context.tr('Tuesday', 'মঙ্গলবার')),
                          ),
                          DropdownMenuItem(
                            value: 3,
                            child: Text(context.tr('Wednesday', 'বুধবার')),
                          ),
                          DropdownMenuItem(
                            value: 4,
                            child: Text(context.tr('Thursday', 'বৃহস্পতিবার')),
                          ),
                          DropdownMenuItem(
                            value: 5,
                            child: Text(context.tr('Friday', 'শুক্রবার')),
                          ),
                          DropdownMenuItem(
                            value: 6,
                            child: Text(context.tr('Saturday', 'শনিবার')),
                          ),
                          DropdownMenuItem(
                            value: 7,
                            child: Text(context.tr('Sunday', 'রবিবার')),
                          ),
                        ],
                        onChanged: (value) => setState(() => _payDay = value),
                      ),
                    ],
                    if (_paySchedule == WorkPaySchedule.monthlyDate) ...[
                      const SizedBox(height: 12),
                      DropdownButtonFormField<int?>(
                        initialValue: _payDay,
                        decoration: InputDecoration(
                          labelText: context.tr(
                            'Pay day of month',
                            'মাসের বেতনের তারিখ',
                          ),
                          helperText: context.tr(
                            'Short months use their last day '
                                '(31 becomes 28/29 in February).',
                            'ছোট মাসে শেষ তারিখটাই ধরা হবে '
                                '(ফেব্রুয়ারিতে 31 হয়ে যাবে 28/29)।',
                          ),
                        ),
                        items: [
                          DropdownMenuItem<int?>(
                            value: null,
                            child: Text(
                              context.tr('Same day as start', 'শুরুর তারিখেই'),
                            ),
                          ),
                          for (var day = 1; day <= 31; day++)
                            DropdownMenuItem(value: day, child: Text('$day')),
                        ],
                        onChanged: (value) => setState(() => _payDay = value),
                      ),
                    ],
                    const SizedBox(height: 8),
                    _dateTile(
                      context.tr('Start date', 'শুরুর তারিখ'),
                      _startDate,
                      (date) => setState(() => _startDate = date!),
                    ),
                    _dateTile(
                      context.tr('End date (optional)', 'শেষের তারিখ (ঐচ্ছিক)'),
                      _endDate,
                      (date) => setState(() => _endDate = date),
                      clearable: true,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _note,
                      maxLines: 2,
                      decoration: InputDecoration(
                        labelText: context.tr(
                          'Note (optional)',
                          'নোট (ঐচ্ছিক)',
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: _saving ? null : _save,
                        child: Text(
                          _saving
                              ? context.tr('Saving…', 'সেভ হচ্ছে…')
                              : context.tr('Save job', 'চাকরি সেভ করুন'),
                        ),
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
