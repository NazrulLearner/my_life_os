import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../../core/i18n/language_scope.dart';
import '../../../../core/utils/app_dates.dart';
import '../../../../core/utils/error_text.dart';
import '../../../finance/domain/budget_month.dart';
import '../../data/duty_slip_pdf.dart';
import '../../domain/duty_slip.dart';
import '../../domain/slip_formats.dart';
import '../../domain/work_job.dart';
import '../providers/work_provider.dart';
import '../widgets/slip_preview.dart';

/// Export a duty slip: choose job (or all work / no job), month and
/// a named format from the registry, preview it live, then share as
/// PDF or Excel (CSV). Formats come from slip_formats.dart, so a new
/// format added there appears here automatically.
class DutySlipExportScreen extends ConsumerStatefulWidget {
  const DutySlipExportScreen({super.key, this.initialJob});

  /// Preselected job when opened from a job's detail page.
  final WorkJob? initialJob;

  @override
  ConsumerState<DutySlipExportScreen> createState() =>
      _DutySlipExportScreenState();
}

/// Job selection: a job id, [allWork] or [noJob].
const int _allWork = -1;
const int _noJob = -2;

class _DutySlipExportScreenState extends ConsumerState<DutySlipExportScreen> {
  late BudgetMonth _month;
  late int _selection;
  SlipFormatDef _format = slipFormats.first;
  final _nameController = TextEditingController(text: 'Nazrul');
  bool _nameLoaded = false;
  bool _sharing = false;

  @override
  void initState() {
    super.initState();
    _month = BudgetMonth.fromDate(DateTime.now());
    _selection = widget.initialJob?.id ?? _allWork;
    _loadName();
  }

  Future<void> _loadName() async {
    try {
      final name = await ref.read(workRepositoryProvider).getSlipEmployeeName();
      if (mounted && !_nameLoaded) {
        _nameController.text = name;
        setState(() => _nameLoaded = true);
      }
    } catch (_) {
      // Default name stays; saving will retry on share.
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  bool get _isCurrentMonth =>
      _month.key == BudgetMonth.fromDate(DateTime.now()).key;

  Future<void> _share(DutySlipData data, {required bool pdf}) async {
    setState(() => _sharing = true);
    try {
      await ref
          .read(workRepositoryProvider)
          .setSlipEmployeeName(_nameController.text);
      final cache = await getTemporaryDirectory();
      final fileName = dutySlipFileName(
        data.monthKey,
        _format.number,
        pdf ? 'pdf' : 'csv',
      );
      final file = File(p.join(cache.path, fileName));
      if (pdf) {
        await file.writeAsBytes(
          await buildDutySlipPdf(data, _format),
          flush: true,
        );
      } else {
        await file.writeAsBytes(
          dutySlipCsv(data, _format.pickerLabel),
          flush: true,
        );
      }
      await SharePlus.instance.share(
        ShareParams(
          title: '${_format.pickerLabel} — ${data.monthLabel}',
          subject: 'Duty slip ${data.monthLabel} (${_format.name})',
          files: [
            XFile(
              file.path,
              name: fileName,
              mimeType: pdf ? 'application/pdf' : 'text/csv',
            ),
          ],
          fileNameOverrides: [fileName],
        ),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(ErrorText.friendly(error, action: 'share the slip')),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final entries = ref.watch(workEntriesProvider);
    final jobs = ref.watch(workJobsProvider);
    return Scaffold(
      appBar: AppBar(
        title: Text(context.tr('Export duty slip', 'ডিউটি স্লিপ এক্সপোর্ট')),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    context.tr(
                      'Duty days and overtime calculation for one month — '
                          'share it as PDF or Excel (CSV). This is not a '
                          'record of salary received; that is in Salary slips.',
                      'এক মাসের ডিউটি ও ওভারটাইমের হিসাব — PDF বা Excel '
                          '(CSV) হিসেবে শেয়ার করুন। এটি বেতন পাওয়ার রেকর্ড '
                          'নয়; সেটি Salary slips-এ আছে।',
                    ),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _nameController,
                    decoration: InputDecoration(
                      labelText: context.tr(
                        'Your name (on the slip)',
                        'আপনার নাম (স্লিপে থাকবে)',
                      ),
                      border: const OutlineInputBorder(),
                    ),
                    textCapitalization: TextCapitalization.words,
                    onChanged: (_) => setState(() {}),
                  ),
                  const SizedBox(height: 12),
                  jobs.when(
                    loading: () => const LinearProgressIndicator(),
                    error: (e, _) =>
                        Text(ErrorText.friendly(e, action: 'load your jobs')),
                    data: (jobList) => DropdownButtonFormField<int>(
                      initialValue: _selection,
                      isExpanded: true,
                      decoration: InputDecoration(
                        labelText: context.tr('Job', 'চাকরি'),
                        border: const OutlineInputBorder(),
                      ),
                      items: [
                        DropdownMenuItem(
                          value: _allWork,
                          child: Text(context.tr('All work', 'সব কাজ')),
                        ),
                        DropdownMenuItem(
                          value: _noJob,
                          child: Text(
                            context.tr(
                              'No job (entries without a job)',
                              'চাকরি নেই (চাকরি ছাড়া এন্ট্রি)',
                            ),
                          ),
                        ),
                        for (final job in jobList)
                          DropdownMenuItem(
                            value: job.id,
                            child: Text(
                              job.isActive
                                  ? job.company
                                  : context.tr(
                                      '${job.company} (archived)',
                                      '${job.company} (আর্কাইভ করা)',
                                    ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: (value) =>
                          setState(() => _selection = value ?? _allWork),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.chevron_left),
                        tooltip: context.tr('Previous month', 'আগের মাস'),
                        onPressed: () =>
                            setState(() => _month = _month.previous ?? _month),
                      ),
                      Text(
                        _month.label,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      IconButton(
                        icon: const Icon(Icons.chevron_right),
                        tooltip: context.tr('Next month', 'পরের মাস'),
                        onPressed: _isCurrentMonth
                            ? null
                            : () => setState(
                                () => _month = _month.next ?? _month,
                              ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    context.tr('Format', 'ফরম্যাট'),
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 8),
                  for (final format in slipFormats)
                    Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: RadioListTile<SlipFormatDef>(
                        value: format,
                        // ignore: deprecated_member_use
                        groupValue: _format,
                        // ignore: deprecated_member_use
                        onChanged: (value) =>
                            setState(() => _format = value ?? _format),
                        title: Text(format.pickerLabel),
                        subtitle: Text(format.description),
                      ),
                    ),
                  const SizedBox(height: 8),
                  entries.when(
                    loading: () => const Center(
                      child: Padding(
                        padding: EdgeInsets.all(24),
                        child: CircularProgressIndicator(),
                      ),
                    ),
                    error: (e, _) =>
                        Text(ErrorText.friendly(e, action: 'load your work')),
                    data: (list) {
                      final jobList = jobs.value ?? const <WorkJob>[];
                      WorkJob? job;
                      for (final j in jobList) {
                        if (j.id == _selection) job = j;
                      }
                      final data = DutySlipData.build(
                        entries: list,
                        job: job,
                        noJobOnly: _selection == _noJob,
                        monthKey: _month.key,
                        employeeName: _nameController.text,
                      );
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SlipPreview(data: data, format: _format),
                          const SizedBox(height: 16),
                          FilledButton.icon(
                            onPressed: _sharing
                                ? null
                                : () => _share(data, pdf: true),
                            icon: const Icon(Icons.picture_as_pdf),
                            label: Text(
                              context.tr('Share PDF', 'PDF শেয়ার করুন'),
                            ),
                          ),
                          const SizedBox(height: 8),
                          OutlinedButton.icon(
                            onPressed: _sharing
                                ? null
                                : () => _share(data, pdf: false),
                            icon: const Icon(Icons.table_chart),
                            label: Text(
                              context.tr(
                                'Share Excel (CSV)',
                                'Excel (CSV) শেয়ার করুন',
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            context.tr(
                              'Slip for ${AppDates.display(DateTime(_month.year, _month.month))} '
                                  'onwards. Share only to your company / supervisor '
                                  'or your own Drive.',
                              '${AppDates.display(DateTime(_month.year, _month.month))} '
                                  'থেকে স্লিপ। শুধু আপনার কোম্পানি / সুপারভাইজার '
                                  'বা নিজের Drive-এ শেয়ার করুন।',
                            ),
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
