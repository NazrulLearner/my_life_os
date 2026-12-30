import 'package:flutter/material.dart';

import '../../../../core/i18n/language_scope.dart';
import '../../../../core/theme/finance_colors.dart';
import '../../../../core/utils/app_dates.dart';
import '../../domain/life_document.dart';

/// Translated type name. A custom label is shown as typed.
String documentTypeLabel(BuildContext context, LifeDocument document) {
  return switch (document.type) {
    DocumentType.qid => context.tr('QID', 'কিউআইডি'),
    DocumentType.passport => context.tr('Passport', 'পাসপোর্ট'),
    DocumentType.healthCard => context.tr('Health card', 'হেলথ কার্ড'),
    DocumentType.drivingLicence => context.tr(
      'Driving licence',
      'ড্রাইভিং লাইসেন্স',
    ),
    DocumentType.contract => context.tr('Contract', 'চুক্তি'),
    DocumentType.visa => context.tr('Visa', 'ভিসা'),
    DocumentType.other => document.typeDisplayLabel,
  };
}

/// Translated label for a type preset (form dropdown).
String documentTypePresetLabel(BuildContext context, DocumentType type) {
  return switch (type) {
    DocumentType.qid => context.tr('QID', 'কিউআইডি'),
    DocumentType.passport => context.tr('Passport', 'পাসপোর্ট'),
    DocumentType.healthCard => context.tr('Health card', 'হেলথ কার্ড'),
    DocumentType.drivingLicence => context.tr(
      'Driving licence',
      'ড্রাইভিং লাইসেন্স',
    ),
    DocumentType.contract => context.tr('Contract', 'চুক্তি'),
    DocumentType.visa => context.tr('Visa', 'ভিসা'),
    DocumentType.other => context.tr('Other', 'অন্যান্য'),
  };
}

IconData documentTypeIcon(DocumentType type) {
  return switch (type) {
    DocumentType.qid => Icons.badge_outlined,
    DocumentType.passport => Icons.book_outlined,
    DocumentType.healthCard => Icons.health_and_safety_outlined,
    DocumentType.drivingLicence => Icons.directions_car_outlined,
    DocumentType.contract => Icons.description_outlined,
    DocumentType.visa => Icons.flight_outlined,
    DocumentType.other => Icons.folder_outlined,
  };
}

/// Chip colour per status: red expired, amber within 30 days
/// (stronger within 7), green ok, grey no expiry.
Color documentStatusColor(BuildContext context, DocumentStatus status) {
  final colors = FinanceColors.of(context);
  return switch (status) {
    DocumentStatus.expired => colors.expense,
    DocumentStatus.dueWithin7 => colors.expense,
    DocumentStatus.dueWithin30 => colors.upcoming,
    DocumentStatus.ok => colors.income,
    DocumentStatus.noExpiry => Theme.of(context).colorScheme.outline,
  };
}

/// Short status text, e.g. 'Expired 3 days ago', 'Expires in
/// 12 days', 'Expires today', 'No expiry'.
String documentStatusText(
  BuildContext context,
  LifeDocument document,
  String today,
) {
  final days = document.daysUntilExpiry(today);
  if (days == null) return context.tr('No expiry', 'মেয়াদ নেই');
  if (days < 0) {
    final ago = -days;
    return ago == 1
        ? context.tr('Expired yesterday', 'গতকাল মেয়াদ শেষ')
        : context.tr('Expired $ago days ago', '$ago দিন আগে মেয়াদ শেষ');
  }
  if (days == 0) return context.tr('Expires today', 'আজ মেয়াদ শেষ');
  if (days == 1) return context.tr('Expires tomorrow', 'আগামীকাল মেয়াদ শেষ');
  return context.tr('Expires in $days days', '$days দিনে মেয়াদ শেষ');
}

/// The coloured status pill shown on the list and detail.
class DocumentStatusChip extends StatelessWidget {
  const DocumentStatusChip({
    super.key,
    required this.document,
    required this.today,
  });

  final LifeDocument document;
  final String today;

  @override
  Widget build(BuildContext context) {
    final color = documentStatusColor(context, document.statusOn(today));
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        documentStatusText(context, document, today),
        style: Theme.of(context).textTheme.labelMedium
            ?.copyWith(color: color, fontWeight: FontWeight.w800),
      ),
    );
  }
}

/// '12 Jan 2027' for a 'YYYY-MM-DD', or the no-date text.
String documentDateText(BuildContext context, String? dbDate) {
  if (dbDate == null) return context.tr('Not set', 'দেওয়া নেই');
  return AppDates.display(AppDates.fromDb(dbDate));
}
