import '../../../core/utils/app_dates.dart';

/// Document & expiry: QID, passport, health card and the other
/// papers whose expiry date must never be missed.
///
/// The status is always DERIVED from the expiry date and today,
/// never stored, so it can never go stale. The document number is
/// shown masked (last 4 only) everywhere except inside the edit
/// form, where the owner typed it. Renewing is an explicit action
/// that writes a renewal-history row; editing the expiry date in
/// the normal form only corrects the date and writes no history
/// (the form says so), so history always means "really renewed".

/// The kind of document. [other] carries a free-text label.
enum DocumentType {
  qid('qid', 'QID'),
  passport('passport', 'Passport'),
  healthCard('health_card', 'Health card'),
  drivingLicence('driving_licence', 'Driving licence'),
  contract('contract', 'Contract'),
  visa('visa', 'Visa'),
  other('other', 'Other');

  const DocumentType(this.code, this.labelEn);

  /// Stored in documents.type_code.
  final String code;

  /// English label (screens translate with tr()).
  final String labelEn;

  /// Unknown codes (e.g. from a newer backup) read as [other];
  /// the repository keeps the original code as the label so
  /// nothing is silently lost on screen.
  static DocumentType fromCode(String code) {
    for (final type in values) {
      if (type.code == code) return type;
    }
    return DocumentType.other;
  }

  static bool isKnownCode(String code) =>
      values.any((type) => type.code == code);
}

/// How urgent a document is, derived from its expiry date.
enum DocumentStatus {
  /// Expiry date is before today.
  expired,

  /// Expires today or within 7 days.
  dueWithin7,

  /// Expires within 8-30 days.
  dueWithin30,

  /// Expires more than 30 days from today.
  ok,

  /// No expiry date recorded.
  noExpiry,
}

/// The status of a document expiring on [expiryOn] ('YYYY-MM-DD'
/// or null) as of [today] ('YYYY-MM-DD').
DocumentStatus documentStatus(String? expiryOn, String today) {
  if (expiryOn == null) return DocumentStatus.noExpiry;
  final days = AppDates.daysBetween(today, expiryOn);
  if (days < 0) return DocumentStatus.expired;
  if (days <= 7) return DocumentStatus.dueWithin7;
  if (days <= 30) return DocumentStatus.dueWithin30;
  return DocumentStatus.ok;
}

/// A document number safe to show: '•••• 1234' (last 4 only).
/// A number of 4 characters or fewer is fully hidden, because
/// showing its "last 4" would show all of it. Null/blank -> null.
String? maskDocumentNumber(String? number) {
  final clean = number?.trim() ?? '';
  if (clean.isEmpty) return null;
  if (clean.length <= 4) return '••••';
  return '•••• ${clean.substring(clean.length - 4)}';
}

/// One saved document.
class LifeDocument {
  const LifeDocument({
    required this.id,
    required this.title,
    required this.type,
    required this.holderName,
    required this.remindDaysBefore,
    this.typeLabel,
    this.documentNumber,
    this.issuedOn,
    this.expiryOn,
    this.note,
  });

  final int id;
  final String title;
  final DocumentType type;

  /// Free-text type name; only meaningful when [type] is
  /// [DocumentType.other].
  final String? typeLabel;
  final String holderName;

  /// The full number. Screens must show [maskedNumber] instead;
  /// the full value belongs only inside the edit form.
  final String? documentNumber;

  /// 'YYYY-MM-DD' or null.
  final String? issuedOn;

  /// 'YYYY-MM-DD' or null (no expiry).
  final String? expiryOn;

  /// Remind this many days before expiry (0-365).
  final int remindDaysBefore;
  final String? note;

  /// What to call the type on screen (English; presets are
  /// translated by the UI, a custom label is shown as typed).
  String get typeDisplayLabel =>
      type == DocumentType.other && (typeLabel?.trim().isNotEmpty ?? false)
      ? typeLabel!.trim()
      : type.labelEn;

  /// '•••• 1234', or null when no number is recorded.
  String? get maskedNumber => maskDocumentNumber(documentNumber);

  DocumentStatus statusOn(String today) => documentStatus(expiryOn, today);

  /// Whole days until expiry (negative when expired), or null
  /// when there is no expiry date.
  int? daysUntilExpiry(String today) =>
      expiryOn == null ? null : AppDates.daysBetween(today, expiryOn!);

  /// True when it needs attention now: expired or expiring
  /// within 30 days. Drives the More badge/summary.
  bool needsAttentionOn(String today) => switch (statusOn(today)) {
    DocumentStatus.expired ||
    DocumentStatus.dueWithin7 ||
    DocumentStatus.dueWithin30 => true,
    DocumentStatus.ok || DocumentStatus.noExpiry => false,
  };
}

/// One renewal-history row: the expiry moved from
/// [previousExpiryOn] to [newExpiryOn] on [renewedOn].
class DocumentRenewal {
  const DocumentRenewal({
    required this.id,
    required this.documentId,
    required this.newExpiryOn,
    required this.renewedOn,
    this.previousExpiryOn,
    this.note,
  });

  final int id;
  final int documentId;

  /// Expiry before this renewal (null when it had none).
  final String? previousExpiryOn;
  final String newExpiryOn;

  /// 'YYYY-MM-DD' the renewal was recorded.
  final String renewedOn;
  final String? note;
}

/// One document with its renewal history (newest first).
class DocumentDetail {
  const DocumentDetail({required this.document, required this.renewals});

  final LifeDocument document;
  final List<DocumentRenewal> renewals;
}

/// Sorts by expiry, soonest first (expired documents therefore
/// come first naturally), documents without expiry last, then
/// title, then id so the order is always stable.
List<LifeDocument> sortDocuments(List<LifeDocument> documents) {
  final sorted = [...documents];
  sorted.sort((a, b) {
    final aExpiry = a.expiryOn;
    final bExpiry = b.expiryOn;
    if (aExpiry == null && bExpiry != null) return 1;
    if (aExpiry != null && bExpiry == null) return -1;
    if (aExpiry != null && bExpiry != null) {
      final byExpiry = aExpiry.compareTo(bExpiry);
      if (byExpiry != 0) return byExpiry;
    }
    final byTitle = a.title.toLowerCase().compareTo(b.title.toLowerCase());
    if (byTitle != 0) return byTitle;
    return a.id.compareTo(b.id);
  });
  return sorted;
}

/// The list to show: [documents] filtered by a search [query]
/// (title, holder, type label/code) and an optional [status],
/// sorted by expiry. Pure, so the screen stays simple.
List<LifeDocument> visibleDocuments(
  List<LifeDocument> documents, {
  required String today,
  String query = '',
  DocumentStatus? status,
}) {
  final needle = query.trim().toLowerCase();
  return sortDocuments([
    for (final document in documents)
      if ((status == null || document.statusOn(today) == status) &&
          (needle.isEmpty ||
              document.title.toLowerCase().contains(needle) ||
              document.holderName.toLowerCase().contains(needle) ||
              document.typeDisplayLabel.toLowerCase().contains(needle) ||
              document.type.code.contains(needle)))
        document,
  ]);
}

/// Counts per status, for the summary card and the More badge.
class DocumentSummary {
  const DocumentSummary({
    required this.expired,
    required this.dueWithin7,
    required this.dueWithin30,
    required this.ok,
    required this.noExpiry,
  });

  factory DocumentSummary.from(List<LifeDocument> documents, String today) {
    var expired = 0, within7 = 0, within30 = 0, ok = 0, noExpiry = 0;
    for (final document in documents) {
      switch (document.statusOn(today)) {
        case DocumentStatus.expired:
          expired++;
        case DocumentStatus.dueWithin7:
          within7++;
        case DocumentStatus.dueWithin30:
          within30++;
        case DocumentStatus.ok:
          ok++;
        case DocumentStatus.noExpiry:
          noExpiry++;
      }
    }
    return DocumentSummary(
      expired: expired,
      dueWithin7: within7,
      dueWithin30: within30,
      ok: ok,
      noExpiry: noExpiry,
    );
  }

  final int expired;
  final int dueWithin7;
  final int dueWithin30;
  final int ok;
  final int noExpiry;

  int get total => expired + dueWithin7 + dueWithin30 + ok + noExpiry;

  /// Expired or expiring within 30 days: the badge count.
  int get attentionCount => expired + dueWithin7 + dueWithin30;
}

/// Cleaned, checked document fields ready to write. Decided by
/// pure logic so validation is tested without a database; the
/// repository turns the [ArgumentError] into a showable message.
class DocumentInput {
  const DocumentInput._({
    required this.title,
    required this.type,
    required this.typeLabel,
    required this.holderName,
    required this.documentNumber,
    required this.issuedOn,
    required this.expiryOn,
    required this.remindDaysBefore,
    required this.note,
  });

  final String title;
  final DocumentType type;

  /// Set only for [DocumentType.other]; presets store null.
  final String? typeLabel;
  final String holderName;
  final String? documentNumber;
  final String? issuedOn;
  final String? expiryOn;
  final int remindDaysBefore;
  final String? note;

  static String? _clean(String? value) {
    final trimmed = value?.trim() ?? '';
    return trimmed.isEmpty ? null : trimmed;
  }

  /// Throws [ArgumentError] with a plain-words message when the
  /// document cannot be saved.
  static DocumentInput check({
    required String title,
    required DocumentType type,
    String? typeLabel,
    required String holderName,
    String? documentNumber,
    String? issuedOn,
    String? expiryOn,
    required int remindDaysBefore,
    String? note,
  }) {
    final cleanTitle = title.trim();
    if (cleanTitle.isEmpty) {
      throw ArgumentError('Please enter a title for the document.');
    }
    final cleanHolder = holderName.trim();
    if (cleanHolder.isEmpty) {
      throw ArgumentError('Please enter whose document this is.');
    }
    final cleanLabel = _clean(typeLabel);
    if (type == DocumentType.other && cleanLabel == null) {
      throw ArgumentError('Please write the document type.');
    }
    if (issuedOn != null && !AppDates.isValidDbDate(issuedOn)) {
      throw ArgumentError('Please choose a valid issue date.');
    }
    if (expiryOn != null && !AppDates.isValidDbDate(expiryOn)) {
      throw ArgumentError('Please choose a valid expiry date.');
    }
    if (issuedOn != null &&
        expiryOn != null &&
        expiryOn.compareTo(issuedOn) < 0) {
      throw ArgumentError('The expiry date cannot be before the issue date.');
    }
    if (remindDaysBefore < 0 || remindDaysBefore > 365) {
      throw ArgumentError('Remind days must be between 0 and 365.');
    }
    return DocumentInput._(
      title: cleanTitle,
      type: type,
      typeLabel: type == DocumentType.other ? cleanLabel : null,
      holderName: cleanHolder,
      documentNumber: _clean(documentNumber),
      issuedOn: issuedOn,
      expiryOn: expiryOn,
      remindDaysBefore: remindDaysBefore,
      note: _clean(note),
    );
  }

  /// Checks a renewal: the new expiry must be a real date, not
  /// before the issue date, and later than the previous expiry
  /// (renewing to the same or an earlier date is a correction,
  /// which belongs in the edit form, not in renewal history).
  /// Returns the cleaned note.
  static String? checkRenewal({
    required String? previousExpiryOn,
    required String? issuedOn,
    required String newExpiryOn,
    String? note,
  }) {
    if (!AppDates.isValidDbDate(newExpiryOn)) {
      throw ArgumentError('Please choose a valid new expiry date.');
    }
    if (issuedOn != null && newExpiryOn.compareTo(issuedOn) < 0) {
      throw ArgumentError('The expiry date cannot be before the issue date.');
    }
    if (previousExpiryOn != null &&
        newExpiryOn.compareTo(previousExpiryOn) <= 0) {
      throw ArgumentError(
        'The new expiry date must be after the current expiry date. '
        'To fix a wrong date, use Edit instead.',
      );
    }
    return _clean(note);
  }
}
