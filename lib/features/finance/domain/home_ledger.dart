import '../../../core/utils/app_dates.dart';
import 'budget_month.dart';
import 'category_name.dart';

/// Barir hishab — the home (BDT) book.
///
/// A SEPARATE household ledger for the family at home in
/// Bangladesh. It never touches personal accounts, balances,
/// budgets or reports: nothing here writes a transaction, and
/// no personal total ever reads these rows. BDT minor units
/// (poisha) everywhere, like all money in the app.
///
/// The one bridge to personal finance is the remittance link:
/// a remittance's received BDT amount can be added ONCE as home
/// income (home_entries.remittance_id is UNIQUE). The linked
/// entry mirrors the remittance — amount, member (receiver) and
/// date (received, else sent) follow it, and editing the
/// remittance updates the home entry in the same database
/// transaction, so the two records can never drift apart (the
/// backup restore cross-check refuses a mismatch). Only the
/// note is editable on the home side. Removing the linked
/// entry only unlinks it; the remittance itself is untouched.
/// Deleting the remittance removes the linked home entry with
/// it (see RemittanceRepository.delete).
///
/// Balances are always derived: opening + income − expense.
/// An "opening" entry is money already at home when the book
/// starts (or a correction of that starting point); it counts
/// in the balance but is neither income nor expense, so monthly
/// income/expense stay honest.
///
/// Dates cannot be in the future: home money has already moved,
/// like a loan payment or a received salary.

enum HomeEntryKind {
  income('income'),
  expense('expense'),
  opening('opening');

  const HomeEntryKind(this.code);
  final String code;

  static HomeEntryKind fromCode(String code) => switch (code) {
    'expense' => expense,
    'opening' => opening,
    _ => income,
  };

  /// Signed effect on the home balance.
  int signed(int amountMinor) =>
      this == HomeEntryKind.expense ? -amountMinor : amountMinor;
}

/// Fixed category presets. The code is what is stored; the UI
/// translates it with tr(). An unknown code (from a restored
/// backup of a newer version, say) is shown as-is, never lost.
class HomeCategory {
  const HomeCategory(this.code, this.labelEn, this.labelBn, this.kind);

  final String code;
  final String labelEn;
  final String labelBn;

  /// Which kind of entry this category belongs to.
  final HomeEntryKind kind;

  static const List<HomeCategory> expenseCategories = [
    HomeCategory('bazar', 'Bazar / groceries', 'বাজার', HomeEntryKind.expense),
    HomeCategory('rent', 'Rent', 'বাসা ভাড়া', HomeEntryKind.expense),
    HomeCategory(
      'electricity',
      'Electricity',
      'বিদ্যুৎ বিল',
      HomeEntryKind.expense,
    ),
    HomeCategory('gas', 'Gas', 'গ্যাস বিল', HomeEntryKind.expense),
    HomeCategory('water', 'Water', 'পানি বিল', HomeEntryKind.expense),
    HomeCategory('internet', 'Internet', 'ইন্টারনেট', HomeEntryKind.expense),
    HomeCategory(
      'mobile',
      'Mobile recharge',
      'মোবাইল রিচার্জ',
      HomeEntryKind.expense,
    ),
    HomeCategory('medicine', 'Medicine', 'ওষুধ', HomeEntryKind.expense),
    HomeCategory('education', 'Education', 'পড়াশোনা', HomeEntryKind.expense),
    HomeCategory('transport', 'Transport', 'যাতায়াত', HomeEntryKind.expense),
    HomeCategory('other', 'Other', 'অন্যান্য', HomeEntryKind.expense),
  ];

  static const List<HomeCategory> incomeCategories = [
    HomeCategory(
      'remittance',
      'Remittance',
      'রেমিট্যান্স',
      HomeEntryKind.income,
    ),
    HomeCategory(
      'other_income',
      'Other income',
      'অন্য আয়',
      HomeEntryKind.income,
    ),
  ];

  static const List<HomeCategory> openingCategories = [
    HomeCategory(
      'opening_balance',
      'Opening balance',
      'শুরুর ব্যালেন্স',
      HomeEntryKind.opening,
    ),
  ];

  static List<HomeCategory> forKind(HomeEntryKind kind) => switch (kind) {
    HomeEntryKind.expense => expenseCategories,
    HomeEntryKind.income => incomeCategories,
    HomeEntryKind.opening => openingCategories,
  };

  static HomeCategory? byCode(String code) {
    for (final category in [
      ...expenseCategories,
      ...incomeCategories,
      ...openingCategories,
    ]) {
      if (category.code == code) return category;
    }
    return null;
  }

  static bool isValidFor(String code, HomeEntryKind kind) =>
      forKind(kind).any((category) => category.code == code);
}

/// One home entry.
class HomeEntry {
  const HomeEntry({
    required this.id,
    required this.kind,
    required this.categoryCode,
    required this.memberName,
    required this.amountMinor,
    required this.occurredOn,
    this.note,
    this.remittanceId,
  });

  final int id;
  final HomeEntryKind kind;
  final String categoryCode;

  /// Who at home received / spent / holds it. May be empty.
  final String memberName;

  /// BDT minor units, always > 0; [kind] gives the sign.
  final int amountMinor;

  /// 'YYYY-MM-DD'.
  final String occurredOn;
  final String? note;

  /// Set when this income came from a remittance (one remittance,
  /// one home entry). Linked entries mirror the remittance.
  final int? remittanceId;

  bool get isRemittanceLinked => remittanceId != null;

  int get signedMinor => kind.signed(amountMinor);

  String get monthKey => occurredOn.substring(0, 7);
}

/// One monthly budget line: a category's BDT limit for a month.
class HomeBudget {
  const HomeBudget({
    required this.id,
    required this.categoryCode,
    required this.month,
    required this.amountMinor,
  });

  final int id;
  final String categoryCode;

  /// 'YYYY-MM'.
  final String month;
  final int amountMinor;
}

/// A remittance that can still be added to the home book.
class HomeRemittanceCandidate {
  const HomeRemittanceCandidate({
    required this.remittanceId,
    required this.receiverName,
    required this.amountReceivedMinor,
    required this.sentOn,
    this.receivedOn,
    required this.isReceived,
  });

  final int remittanceId;
  final String receiverName;

  /// BDT minor units that arrived (or will arrive) at home.
  final int amountReceivedMinor;
  final String sentOn;
  final String? receivedOn;

  /// False when the remittance is still only marked "sent" — the
  /// picker warns before adding it, because the money may not
  /// have reached home yet.
  final bool isReceived;

  /// The home entry's date: when it arrived, else when it was sent.
  String get entryDate => receivedOn ?? sentOn;
}

/// Everything the Barir hishab screen needs, loaded together.
class HomeLedgerOverview {
  const HomeLedgerOverview({
    required this.entries,
    required this.budgets,
    required this.unlinkedRemittances,
  });

  /// All entries, newest first.
  final List<HomeEntry> entries;

  /// All monthly budgets.
  final List<HomeBudget> budgets;

  /// Remittances not yet added to the home book, newest first.
  final List<HomeRemittanceCandidate> unlinkedRemittances;

  /// Member names used before, for form suggestions.
  List<String> get pastMembers {
    final seen = <String>{};
    final members = <String>[];
    for (final entry in entries) {
      final name = entry.memberName.trim();
      if (name.isEmpty) continue;
      if (seen.add(name.toLowerCase())) members.add(name);
    }
    return members;
  }
}

/// One month of the home book, all derived from the entries.
///
/// [carryForwardMinor] is the balance at the START of the month:
/// opening + income − expense of every entry before the month.
/// [closingMinor] adds this month. An opening entry inside the
/// month counts in the closing balance but is reported apart
/// from income, so "income this month" is never inflated by
/// money that was already there.
class HomeMonthSummary {
  const HomeMonthSummary({
    required this.month,
    required this.carryForwardMinor,
    required this.incomeMinor,
    required this.expenseMinor,
    required this.openingMinor,
    required this.entries,
  });

  final BudgetMonth month;
  final int carryForwardMinor;
  final int incomeMinor;
  final int expenseMinor;

  /// Opening-balance entries dated inside this month.
  final int openingMinor;

  /// This month's entries, newest first.
  final List<HomeEntry> entries;

  int get netMinor => incomeMinor - expenseMinor;
  int get closingMinor =>
      carryForwardMinor + openingMinor + incomeMinor - expenseMinor;

  static HomeMonthSummary from(List<HomeEntry> allEntries, BudgetMonth month) {
    var carry = 0;
    var income = 0;
    var expense = 0;
    var opening = 0;
    final inMonth = <HomeEntry>[];
    for (final entry in allEntries) {
      final order = entry.monthKey.compareTo(month.key);
      if (order < 0) {
        carry += entry.signedMinor;
      } else if (order == 0) {
        inMonth.add(entry);
        switch (entry.kind) {
          case HomeEntryKind.income:
            income += entry.amountMinor;
          case HomeEntryKind.expense:
            expense += entry.amountMinor;
          case HomeEntryKind.opening:
            opening += entry.amountMinor;
        }
      }
    }
    inMonth.sort((a, b) {
      final byDate = b.occurredOn.compareTo(a.occurredOn);
      return byDate != 0 ? byDate : b.id.compareTo(a.id);
    });
    return HomeMonthSummary(
      month: month,
      carryForwardMinor: carry,
      incomeMinor: income,
      expenseMinor: expense,
      openingMinor: opening,
      entries: inMonth,
    );
  }
}

/// Expense total for one category in a month.
class HomeCategoryTotal {
  const HomeCategoryTotal({
    required this.categoryCode,
    required this.totalMinor,
  });

  final String categoryCode;
  final int totalMinor;
}

/// Income/expense/opening totals for one member in a month.
/// Entries with no member are grouped under '' (shown as
/// "No member" by the UI).
class HomeMemberTotal {
  const HomeMemberTotal({
    required this.memberName,
    required this.incomeMinor,
    required this.expenseMinor,
    required this.openingMinor,
  });

  final String memberName;
  final int incomeMinor;
  final int expenseMinor;
  final int openingMinor;

  int get netMinor => openingMinor + incomeMinor - expenseMinor;
}

/// Category and member breakdowns of one month's entries.
/// Pure, so the screen stays simple and tests are exact.
class HomeMonthBreakdown {
  const HomeMonthBreakdown({
    required this.expenseByCategory,
    required this.byMember,
  });

  /// Expense categories, biggest first.
  final List<HomeCategoryTotal> expenseByCategory;

  /// Members by total movement, biggest first.
  final List<HomeMemberTotal> byMember;

  static HomeMonthBreakdown from(List<HomeEntry> monthEntries) {
    final categoryTotals = <String, int>{};
    final memberIncome = <String, int>{};
    final memberExpense = <String, int>{};
    final memberOpening = <String, int>{};
    // Keep the first-seen spelling of each member name.
    final memberDisplay = <String, String>{};
    for (final entry in monthEntries) {
      if (entry.kind == HomeEntryKind.expense) {
        categoryTotals[entry.categoryCode] =
            (categoryTotals[entry.categoryCode] ?? 0) + entry.amountMinor;
      }
      final display = entry.memberName.trim();
      final key = display.toLowerCase();
      memberDisplay.putIfAbsent(key, () => display);
      final target = switch (entry.kind) {
        HomeEntryKind.income => memberIncome,
        HomeEntryKind.expense => memberExpense,
        HomeEntryKind.opening => memberOpening,
      };
      target[key] = (target[key] ?? 0) + entry.amountMinor;
    }
    final categories = [
      for (final e in categoryTotals.entries)
        HomeCategoryTotal(categoryCode: e.key, totalMinor: e.value),
    ]..sort((a, b) => b.totalMinor.compareTo(a.totalMinor));
    final members =
        [
          for (final key in memberDisplay.keys)
            HomeMemberTotal(
              memberName: memberDisplay[key]!,
              incomeMinor: memberIncome[key] ?? 0,
              expenseMinor: memberExpense[key] ?? 0,
              openingMinor: memberOpening[key] ?? 0,
            ),
        ]..sort((a, b) {
          final aMove = a.incomeMinor + a.expenseMinor + a.openingMinor;
          final bMove = b.incomeMinor + b.expenseMinor + b.openingMinor;
          return bMove.compareTo(aMove);
        });
    return HomeMonthBreakdown(expenseByCategory: categories, byMember: members);
  }
}

/// Budget vs actual for one expense category in one month.
class HomeBudgetLine {
  const HomeBudgetLine({
    required this.categoryCode,
    required this.budgetMinor,
    required this.spentMinor,
  });

  final String categoryCode;

  /// Null when no budget is set for this category/month.
  final int? budgetMinor;
  final int spentMinor;

  bool get hasBudget => budgetMinor != null;
  bool get isOverBudget => hasBudget && spentMinor > budgetMinor!;

  /// Budget − spent; negative when over. Null without a budget.
  int? get remainingMinor =>
      budgetMinor == null ? null : budgetMinor! - spentMinor;

  /// 0..1+ for the bar; null without a budget.
  double? get fractionUsed => budgetMinor == null || budgetMinor == 0
      ? null
      : spentMinor / budgetMinor!;
}

/// Budget lines for a month: every expense category that has a
/// budget OR spending, budgeted ones first (preset order), then
/// unbudgeted spending biggest first. A budget with no spending
/// still shows, so "nothing spent yet" is visible.
List<HomeBudgetLine> homeBudgetLines({
  required List<HomeBudget> budgets,
  required List<HomeEntry> monthEntries,
  required String monthKey,
}) {
  final budgetByCategory = <String, int>{
    for (final budget in budgets)
      if (budget.month == monthKey) budget.categoryCode: budget.amountMinor,
  };
  final spentByCategory = <String, int>{};
  for (final entry in monthEntries) {
    if (entry.kind != HomeEntryKind.expense) continue;
    spentByCategory[entry.categoryCode] =
        (spentByCategory[entry.categoryCode] ?? 0) + entry.amountMinor;
  }
  final presetOrder = {
    for (var i = 0; i < HomeCategory.expenseCategories.length; i++)
      HomeCategory.expenseCategories[i].code: i,
  };
  final codes = {...budgetByCategory.keys, ...spentByCategory.keys}.toList();
  codes.sort((a, b) {
    final aBudgeted = budgetByCategory.containsKey(a) ? 0 : 1;
    final bBudgeted = budgetByCategory.containsKey(b) ? 0 : 1;
    if (aBudgeted != bBudgeted) return aBudgeted - bBudgeted;
    if (aBudgeted == 0) {
      return (presetOrder[a] ?? 999).compareTo(presetOrder[b] ?? 999);
    }
    return (spentByCategory[b] ?? 0).compareTo(spentByCategory[a] ?? 0);
  });
  return [
    for (final code in codes)
      HomeBudgetLine(
        categoryCode: code,
        budgetMinor: budgetByCategory[code],
        spentMinor: spentByCategory[code] ?? 0,
      ),
  ];
}

/// Search/filter for the entry list: free text matches member,
/// note and category code; [member] and [categoryCode] narrow
/// exactly when set. Pure.
List<HomeEntry> filterHomeEntries(
  List<HomeEntry> entries, {
  String query = '',
  String? member,
  String? categoryCode,
}) {
  final needle = query.trim().toLowerCase();
  return [
    for (final entry in entries)
      if ((member == null ||
              entry.memberName.trim().toLowerCase() ==
                  member.trim().toLowerCase()) &&
          (categoryCode == null || entry.categoryCode == categoryCode) &&
          (needle.isEmpty ||
              entry.memberName.toLowerCase().contains(needle) ||
              (entry.note ?? '').toLowerCase().contains(needle) ||
              entry.categoryCode.toLowerCase().contains(needle) ||
              (HomeCategory.byCode(entry.categoryCode)?.labelEn ?? '')
                  .toLowerCase()
                  .contains(needle)))
        entry,
  ];
}

/// Cleaned, checked entry fields ready to write. Pure logic, so
/// validation is tested without a database; the repository turns
/// the [ArgumentError] into a showable message.
class HomeEntryInput {
  const HomeEntryInput._({
    required this.kind,
    required this.categoryCode,
    required this.memberName,
    required this.amountMinor,
    required this.occurredOn,
    required this.note,
  });

  final HomeEntryKind kind;
  final String categoryCode;
  final String memberName;
  final int amountMinor;
  final String occurredOn;
  final String? note;

  /// [today] is 'YYYY-MM-DD'. A future date is refused: home
  /// money has already moved.
  factory HomeEntryInput.checked({
    required HomeEntryKind kind,
    required String categoryCode,
    required String memberName,
    required int amountMinor,
    required String occurredOn,
    String? note,
    required String today,
  }) {
    if (!HomeCategory.isValidFor(categoryCode, kind)) {
      throw ArgumentError('Please choose a category.');
    }
    if (amountMinor <= 0) {
      throw ArgumentError('The amount must be greater than zero.');
    }
    if (!AppDates.isValidDbDate(occurredOn)) {
      throw ArgumentError('Please choose a real date.');
    }
    if (occurredOn.compareTo(today) > 0) {
      throw ArgumentError(
        'The date cannot be in the future — home money has already moved.',
      );
    }
    final cleanNote = note?.trim();
    return HomeEntryInput._(
      kind: kind,
      categoryCode: categoryCode,
      memberName: CategoryName.clean(memberName),
      amountMinor: amountMinor,
      occurredOn: occurredOn,
      note: (cleanNote == null || cleanNote.isEmpty) ? null : cleanNote,
    );
  }
}

/// The remittance-link rules, pure so they are testable:
/// whether a candidate may be added today, and what the home
/// entry must mirror. The repository re-checks inside the
/// database transaction (UNIQUE link + fresh row read), so a
/// double tap or a stale list can never add it twice.
class HomeRemittanceLink {
  HomeRemittanceLink._();

  /// Null when the candidate can be added; otherwise the reason
  /// to show. A future entry date is refused like any home
  /// entry — the money has not reached home yet.
  static String? refusalReason(
    HomeRemittanceCandidate candidate,
    String today,
  ) {
    if (candidate.amountReceivedMinor <= 0) {
      return 'This remittance has no received amount to add.';
    }
    if (!AppDates.isValidDbDate(candidate.entryDate)) {
      return 'This remittance has no real received date.';
    }
    if (candidate.entryDate.compareTo(today) > 0) {
      return 'This remittance is dated in the future. '
          'Add it to Barir hishab when the money reaches home.';
    }
    return null;
  }

  /// True when a remittance edit would change what the linked
  /// home entry mirrors (amount, receiver, or entry date).
  static bool mirrorChanged({
    required HomeEntry linked,
    required int amountReceivedMinor,
    required String receiverName,
    required String entryDate,
  }) {
    return linked.amountMinor != amountReceivedMinor ||
        linked.memberName != CategoryName.clean(receiverName) ||
        linked.occurredOn != entryDate;
  }
}
