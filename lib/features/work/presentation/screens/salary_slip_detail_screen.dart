import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/i18n/language_scope.dart';
import '../../../../core/utils/app_dates.dart';
import '../../../../core/utils/error_text.dart';
import '../../../../core/utils/money.dart';
import '../../../../routing/app_routes.dart';
import '../../data/salary_slip_repository.dart';
import '../../domain/salary_slip.dart';
import '../providers/salary_slip_provider.dart';
import '../widgets/mark_salary_received_sheet.dart';
import '../widgets/salary_slip_widgets.dart';

/// One salary slip: expected vs deductions vs received, both
/// differences labelled, and the actions — mark received (with the
/// no-double-income choice), edit, undo received, delete. Undo and
/// delete never delete a linked income entry; they unlink it, and
/// the dialogs say so before anything happens.
class SalarySlipDetailScreen extends ConsumerWidget {
  const SalarySlipDetailScreen({super.key, required this.slipId});

  final int slipId;

  Future<void> _markReceived(
    BuildContext context,
    WidgetRef ref,
    SalarySlip slip,
  ) async {
    final saved = await showMarkSalaryReceivedSheet(context, slip);
    if (saved && context.mounted) {
      refreshSalarySlipsData(ref);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.tr(
              'Salary marked received.',
              'বেতন পাওয়া গেছে হিসেবে সেভ হয়েছে।',
            ),
          ),
        ),
      );
    }
  }

  Future<void> _edit(
    BuildContext context,
    WidgetRef ref,
    SalarySlip slip,
  ) async {
    await context.push(AppRoutes.salarySlipForm, extra: slip);
    if (context.mounted) refreshSalarySlipsData(ref);
  }

  Future<void> _undoReceived(
    BuildContext context,
    WidgetRef ref,
    SalarySlip slip,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          dialogContext.tr('Undo "received"?', '"পাওয়া গেছে" ফিরিয়ে নেবেন?'),
        ),
        content: Text(
          slip.transactionId != null
              ? dialogContext.tr(
                  'The slip goes back to expected. The linked income '
                      'of ${Money.format(slip.actualReceivedMinor ?? 0)} '
                      'is NOT deleted — it stays in Finance as an '
                      'ordinary entry. Delete it there if the money '
                      'never arrived.',
                  'স্লিপ আবার প্রত্যাশিত হয়ে যাবে। লিংক করা '
                      '${Money.format(slip.actualReceivedMinor ?? 0)} আয় '
                      'মুছবে না — ফাইন্যান্সে সাধারণ এন্ট্রি হিসেবে '
                      'থাকবে। টাকা না এসে থাকলে সেখান থেকে মুছুন।',
                )
              : dialogContext.tr(
                  'The slip goes back to expected. No income entry '
                      'is linked, so no balance changes.',
                  'স্লিপ আবার প্রত্যাশিত হয়ে যাবে। কোনো আয় লিংক '
                      'করা নেই, তাই ব্যালেন্স বদলাবে না।',
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(dialogContext.tr('Cancel', 'বাতিল')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(dialogContext.tr('Undo received', 'ফিরিয়ে নিন')),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    try {
      final unlinked = await ref
          .read(salarySlipRepositoryProvider)
          .undoReceived(slip.id);
      if (!context.mounted) return;
      refreshSalarySlipsData(ref);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            unlinked == null
                ? context.tr(
                    'Slip is expected again.',
                    'স্লিপ আবার প্রত্যাশিত।',
                  )
                : context.tr(
                    'Slip is expected again. The ${Money.format(unlinked)} '
                        'income stays in Finance.',
                    'স্লিপ আবার প্রত্যাশিত। ${Money.format(unlinked)} '
                        'আয় ফাইন্যান্সে রয়ে গেছে।',
                  ),
          ),
        ),
      );
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.tr(
              error is InvalidSalarySlipException
                  ? error.message
                  : ErrorText.friendly(error, action: 'undo the slip'),
              'ফিরিয়ে নেওয়া যায়নি। আবার চেষ্টা করুন।',
            ),
          ),
        ),
      );
    }
  }

  Future<void> _delete(
    BuildContext context,
    WidgetRef ref,
    SalarySlip slip,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          dialogContext.tr(
            'Delete this salary slip?',
            'এই বেতনের স্লিপ মুছবেন?',
          ),
        ),
        content: Text(
          slip.transactionId != null
              ? dialogContext.tr(
                  'The slip and its deductions are deleted. The '
                      'linked income of '
                      '${Money.format(slip.actualReceivedMinor ?? 0)} '
                      'is NOT deleted — it stays in Finance as an '
                      'ordinary entry. Delete it there if the money '
                      'never arrived. This cannot be undone.',
                  'স্লিপ ও তার কাটাগুলো মুছে যাবে। লিংক করা '
                      '${Money.format(slip.actualReceivedMinor ?? 0)} আয় '
                      'মুছবে না — ফাইন্যান্সে সাধারণ এন্ট্রি হিসেবে '
                      'থাকবে। টাকা না এসে থাকলে সেখান থেকে মুছুন। '
                      'এটি আর ফেরানো যাবে না।',
                )
              : dialogContext.tr(
                  'The slip and its deductions are deleted. No income '
                      'entry is linked, so no balance changes. '
                      'This cannot be undone.',
                  'স্লিপ ও তার কাটাগুলো মুছে যাবে। কোনো আয় লিংক '
                      'করা নেই, তাই ব্যালেন্স বদলাবে না। '
                      'এটি আর ফেরানো যাবে না।',
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(dialogContext.tr('Cancel', 'বাতিল')),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
              foregroundColor: Theme.of(dialogContext).colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(dialogContext.tr('Delete', 'মুছুন')),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    try {
      final unlinked = await ref
          .read(salarySlipRepositoryProvider)
          .deleteSlip(slip.id);
      if (!context.mounted) return;
      refreshSalarySlipsData(ref);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            unlinked == null
                ? context.tr('Salary slip deleted.', 'বেতনের স্লিপ মুছে গেছে।')
                : context.tr(
                    'Salary slip deleted. The ${Money.format(unlinked)} '
                        'income stays in Finance.',
                    'বেতনের স্লিপ মুছে গেছে। ${Money.format(unlinked)} '
                        'আয় ফাইন্যান্সে রয়ে গেছে।',
                  ),
          ),
        ),
      );
      Navigator.pop(context);
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.tr(
              error is InvalidSalarySlipException
                  ? error.message
                  : ErrorText.friendly(error, action: 'delete the slip'),
              'স্লিপ মোছা যায়নি। আবার চেষ্টা করুন।',
            ),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final detail = ref.watch(salarySlipDetailProvider(slipId));
    final today = AppDates.today();
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('Salary slip', 'বেতনের স্লিপ'))),
      body: detail.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  context.tr(
                    ErrorText.friendly(error, action: 'load the slip'),
                    'স্লিপ লোড করা যায়নি।',
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () =>
                      ref.invalidate(salarySlipDetailProvider(slipId)),
                  child: Text(context.tr('Try again', 'আবার চেষ্টা করুন')),
                ),
              ],
            ),
          ),
        ),
        data: (slip) {
          if (slip == null) {
            return Center(
              child: Text(
                context.tr(
                  'This salary slip no longer exists.',
                  'এই বেতনের স্লিপ আর নেই।',
                ),
              ),
            );
          }
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
            children: [
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 720),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  salaryPeriodText(context, slip.period),
                                  style: Theme.of(context)
                                      .textTheme
                                      .headlineSmall,
                                ),
                                Text(
                                  slip.jobCompany == null ||
                                          slip.jobCompany == slip.employerName
                                      ? slip.employerName
                                      : '${slip.employerName} · ${slip.jobCompany}',
                                  style: Theme.of(context).textTheme.bodyLarge,
                                ),
                              ],
                            ),
                          ),
                          SalaryStateChip(slip: slip, today: today),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            children: [
                              SalarySummaryRow(
                                label: context.tr(
                                  'Expected (gross, before deductions)',
                                  'প্রত্যাশিত (মোট, কাটার আগে)',
                                ),
                                value: Money.format(slip.expectedMinor),
                              ),
                              for (final deduction in slip.deductions)
                                SalarySummaryRow(
                                  label: '− ${deduction.name}',
                                  value:
                                      '−${Money.format(deduction.amountMinor)}',
                                ),
                              if (slip.deductions.isNotEmpty) ...[
                                const Divider(),
                                SalarySummaryRow(
                                  label: context.tr(
                                    'Net expected (after deductions)',
                                    'নেট প্রত্যাশিত (কাটার পরে)',
                                  ),
                                  value: Money.format(slip.netExpectedMinor),
                                  bold: true,
                                ),
                              ],
                              if (slip.isReceived) ...[
                                const Divider(),
                                SalarySummaryRow(
                                  label: context.tr(
                                    'Actually received',
                                    'আসলে পাওয়া',
                                  ),
                                  value: Money.format(
                                    slip.actualReceivedMinor ?? 0,
                                  ),
                                  bold: true,
                                ),
                                SalarySummaryRow(
                                  label: context.tr(
                                    'Difference vs net expected',
                                    'নেট প্রত্যাশিতের সঙ্গে পার্থক্য',
                                  ),
                                  value: salarySignedMoney(
                                    slip.differenceVsNetMinor ?? 0,
                                  ),
                                  valueColor: salaryDifferenceColor(
                                    context,
                                    slip.differenceVsNetMinor ?? 0,
                                  ),
                                ),
                                SalarySummaryRow(
                                  label: context.tr(
                                    'Difference vs gross expected',
                                    'মোট প্রত্যাশিতের সঙ্গে পার্থক্য',
                                  ),
                                  value: salarySignedMoney(
                                    slip.differenceVsExpectedMinor ?? 0,
                                  ),
                                  valueColor: salaryDifferenceColor(
                                    context,
                                    slip.differenceVsExpectedMinor ?? 0,
                                  ),
                                ),
                                SalarySummaryRow(
                                  label: context.tr(
                                    'Date received',
                                    'পাওয়ার তারিখ',
                                  ),
                                  value: slip.receivedOn == null
                                      ? '—'
                                      : salaryDateText(
                                          context,
                                          slip.receivedOn!,
                                        ),
                                ),
                                SalarySummaryRow(
                                  label: context.tr('Account', 'অ্যাকাউন্ট'),
                                  value:
                                      slip.accountName ??
                                      context.tr(
                                        'No account / cash',
                                        'অ্যাকাউন্ট নেই / নগদ',
                                      ),
                                ),
                                const SizedBox(height: 8),
                                Align(
                                  alignment: Alignment.centerLeft,
                                  child: Text(
                                    slip.transactionId != null
                                        ? context.tr(
                                            'One income entry is linked to '
                                                'this slip. Editing it here '
                                                'updates that entry; it '
                                                'cannot be edited in '
                                                'Finance on its own.',
                                            'এই স্লিপে একটি আয় লিংক করা '
                                                'আছে। এখানে বদলালে সেই এন্ট্রিও '
                                                'বদলাবে; ফাইন্যান্সে আলাদা করে '
                                                'বদলানো যাবে না।',
                                          )
                                        : context.tr(
                                            'Already recorded elsewhere — no '
                                                'income entry is linked, so '
                                                'this salary is counted only '
                                                'where you recorded it.',
                                            'অন্য জায়গায় রেকর্ড করা — কোনো '
                                                'আয় লিংক করা নেই, তাই এই '
                                                'বেতন শুধু সেখানেই গোনা হয়।',
                                          ),
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodySmall,
                                  ),
                                ),
                              ] else if (slip.accountName != null) ...[
                                const Divider(),
                                SalarySummaryRow(
                                  label: context.tr(
                                    'Expected into',
                                    'যে অ্যাকাউন্টে আসবে',
                                  ),
                                  value: slip.accountName!,
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                      if (slip.note != null && slip.note!.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        Card(
                          child: ListTile(
                            leading: const Icon(Icons.notes_outlined),
                            title: Text(slip.note!),
                          ),
                        ),
                      ],
                      const SizedBox(height: 24),
                      if (!slip.isReceived)
                        FilledButton.icon(
                          onPressed: () => _markReceived(context, ref, slip),
                          icon: const Icon(Icons.payments_outlined),
                          label: Text(
                            context.tr(
                              'Mark received',
                              'পাওয়া গেছে চিহ্নিত করুন',
                            ),
                          ),
                        ),
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        onPressed: () => _edit(context, ref, slip),
                        icon: const Icon(Icons.edit_outlined),
                        label: Text(context.tr('Edit slip', 'স্লিপ বদলান')),
                      ),
                      if (slip.isReceived) ...[
                        const SizedBox(height: 12),
                        OutlinedButton.icon(
                          onPressed: () => _undoReceived(context, ref, slip),
                          icon: const Icon(Icons.undo_outlined),
                          label: Text(
                            context.tr(
                              'Undo received',
                              'পাওয়া গেছে ফিরিয়ে নিন',
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      TextButton.icon(
                        onPressed: () => _delete(context, ref, slip),
                        icon: Icon(
                          Icons.delete_outline,
                          color: Theme.of(context).colorScheme.error,
                        ),
                        label: Text(
                          context.tr('Delete slip', 'স্লিপ মুছুন'),
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
