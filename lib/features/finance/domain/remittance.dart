import 'remittance_math.dart';

/// How the money was sent home. Fixed list, like transaction types:
/// the database only allows these exact codes.
enum RemittanceMethod {
  bank('bank', 'Bank'),
  mobileBanking('mobile_banking', 'Mobile banking'),
  exchangeHouse('exchange_house', 'Exchange house'),
  cash('cash', 'Cash / by hand'),
  other('other', 'Other');

  const RemittanceMethod(this.code, this.label);

  final String code;
  final String label;

  static RemittanceMethod fromCode(String code) {
    return RemittanceMethod.values.firstWhere(
      (method) => method.code == code,
      orElse: () => RemittanceMethod.other,
    );
  }
}

/// Whether the money has arrived at home yet.
enum RemittanceStatus {
  sent('sent', 'Sent'),
  received('received', 'Received');

  const RemittanceStatus(this.code, this.label);

  final String code;
  final String label;

  static RemittanceStatus fromCode(String code) {
    return RemittanceStatus.values.firstWhere(
      (status) => status.code == code,
      orElse: () => RemittanceStatus.sent,
    );
  }
}

/// One remittance: money sent home from Qatar.
///
/// Accounting rule: a remittance is NOT separate money. Creating one also
/// creates ONE expense transaction (amount sent + fee) from the source
/// account, in the "Remittance" category, and [transactionId] links to it.
/// So the account balance, budgets and reports stay correct with no
/// double entry. Editing or deleting the remittance updates or deletes
/// that transaction in the same database transaction.
class Remittance {
  const Remittance({
    required this.id,
    required this.receiverName,
    required this.amountSentMinor,
    required this.feeMinor,
    required this.exchangeRateMicro,
    required this.amountReceivedMinor,
    required this.method,
    required this.status,
    required this.sentOn,
    required this.accountId,
    required this.accountName,
    this.receivedOn,
    this.reference,
    this.note,
    this.transactionId,
  });

  final int id;
  final String receiverName;

  /// QAR sent, in minor units (dirhams). The fee is NOT included here.
  final int amountSentMinor;

  /// Fee charged, in QAR minor units. May be zero.
  final int feeMinor;

  /// BDT per 1 QAR, in micro-units (see [RemittanceMath]).
  final int exchangeRateMicro;

  /// BDT that arrives at home, in minor units (poisha). Calculated from
  /// the rate by default, but the person can override it with the real
  /// amount, and the real amount is what is stored.
  final int amountReceivedMinor;

  final RemittanceMethod method;
  final RemittanceStatus status;

  /// 'YYYY-MM-DD' the money was sent.
  final String sentOn;

  /// 'YYYY-MM-DD' it arrived, when known.
  final String? receivedOn;

  /// Reference / PIN / tracking number from the exchange house, if any.
  final String? reference;
  final String? note;

  /// The account the money left.
  final int accountId;
  final String accountName;

  /// The linked expense transaction (sent + fee), if it still exists.
  final int? transactionId;

  /// Total that left the account: sent + fee, in QAR minor units.
  int get totalOutMinor => amountSentMinor + feeMinor;

  bool get isReceived => status == RemittanceStatus.received;
}

/// The three totals shown at the top of the Remittances screen.
/// Pure calculation from the list, so it is easy to test.
class RemittanceSummary {
  const RemittanceSummary({
    required this.thisMonthSentMinor,
    required this.thisYearSentMinor,
    required this.totalReceivedMinor,
  });

  /// QAR sent (without fees) in the current month, minor units.
  final int thisMonthSentMinor;

  /// QAR sent (without fees) in the current year, minor units.
  final int thisYearSentMinor;

  /// BDT received at home, all time, minor units.
  final int totalReceivedMinor;

  /// [today] is 'YYYY-MM-DD'. A remittance counts in the month/year of
  /// the day it was SENT, matching the expense transaction's date.
  factory RemittanceSummary.from(List<Remittance> remittances, String today) {
    final month = today.substring(0, 7);
    final year = today.substring(0, 4);
    var monthSent = 0;
    var yearSent = 0;
    var received = 0;
    for (final item in remittances) {
      // A future-dated send has not moved money yet; its expense is
      // also excluded from balances until that date, so totals agree.
      if (item.sentOn.compareTo(today) > 0) continue;
      if (item.sentOn.startsWith(month)) monthSent += item.amountSentMinor;
      if (item.sentOn.startsWith(year)) yearSent += item.amountSentMinor;
      if (item.status == RemittanceStatus.received) {
        received += item.amountReceivedMinor;
      }
    }
    return RemittanceSummary(
      thisMonthSentMinor: monthSent,
      thisYearSentMinor: yearSent,
      totalReceivedMinor: received,
    );
  }
}
