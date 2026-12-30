import '../../documents/domain/life_document.dart';
import '../../finance/domain/bill.dart';
import '../../work/domain/salary_slip.dart';

/// Home-screen alert counts: documents expired/expiring, bills
/// overdue/due soon, salary slips overdue. Pure counts derived
/// from the same domain summaries their own screens use, so
/// Home can never disagree with Documents / Bill calendar /
/// Salary slips. The card only appears when something needs
/// attention (or a check failed) — no clutter on a calm day.
class HomeAlerts {
  const HomeAlerts({
    required this.documentsExpired,
    required this.documentsExpiringSoon,
    required this.billsOverdue,
    required this.billsDueSoon,
    required this.salarySlipsOverdue,
  });

  /// Expired already.
  final int documentsExpired;

  /// Expiring within 30 days (today included).
  final int documentsExpiringSoon;

  /// Unpaid bill periods due before today.
  final int billsOverdue;

  /// Unpaid bill periods due today through 7 days from today.
  final int billsDueSoon;

  /// Expected slips whose period month is fully over.
  final int salarySlipsOverdue;

  int get documentsAttention => documentsExpired + documentsExpiringSoon;
  int get billsAttention => billsOverdue + billsDueSoon;
  int get totalAttention =>
      documentsAttention + billsAttention + salarySlipsOverdue;
  bool get hasAny => totalAttention > 0;

  factory HomeAlerts.from({
    required List<LifeDocument> documents,
    required BillOverview bills,
    required List<SalarySlip> salarySlips,
    required String today,
  }) {
    final documentSummary = DocumentSummary.from(documents, today);
    final billSummary = BillSummary.from(bills, today);
    return HomeAlerts(
      documentsExpired: documentSummary.expired,
      documentsExpiringSoon:
          documentSummary.dueWithin7 + documentSummary.dueWithin30,
      billsOverdue: billSummary.overdueCount,
      billsDueSoon: billSummary.dueSoonCount,
      salarySlipsOverdue: salarySlips
          .where((slip) => slip.stateOn(today) == SalarySlipState.overdue)
          .length,
    );
  }
}
