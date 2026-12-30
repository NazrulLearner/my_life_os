import '../../../core/database/app_database.dart';
import '../../../core/utils/app_dates.dart';
import '../domain/life_document.dart';

/// A document change that is not allowed. [message] is safe to show.
class InvalidDocumentException implements Exception {
  const InvalidDocumentException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// The only place that reads and writes documents and their
/// renewal history in SQLite (schema v12 tables).
///
/// Renewing updates the expiry date AND writes the history row
/// in ONE database transaction, reading the previous expiry
/// inside that transaction, so the history can never disagree
/// with the document and two quick renewals cannot both record
/// the same previous expiry. Editing through [update] never
/// writes history: it is for correcting details (including a
/// wrong expiry date); the form tells the owner to use Renew
/// for a real renewal. Deleting removes the renewals and the
/// document in one transaction (renewals first: they reference
/// the document with ON DELETE RESTRICT).
class DocumentRepository {
  DocumentRepository(this._appDatabase);

  final AppDatabase _appDatabase;

  static const String _columns = '''
id, title, type_code, type_label, holder_name, document_number,
issued_on, expiry_on, remind_days_before, note
''';

  /// All documents, soonest expiry first, no-expiry last.
  Future<List<LifeDocument>> getDocuments() async {
    final db = await _appDatabase.database;
    final rows = await db.rawQuery('''
SELECT $_columns FROM documents
ORDER BY expiry_on IS NULL, expiry_on, title COLLATE NOCASE, id
''');
    return sortDocuments(rows.map(_fromRow).toList());
  }

  /// One document with its renewal history (newest first), or
  /// null when it no longer exists.
  Future<DocumentDetail?> getDetail(int id) async {
    final db = await _appDatabase.database;
    final rows = await db.rawQuery(
      'SELECT $_columns FROM documents WHERE id = ?',
      [id],
    );
    if (rows.isEmpty) return null;
    final renewalRows = await db.rawQuery(
      '''
SELECT id, document_id, previous_expiry_on, new_expiry_on,
       renewed_on, note
FROM document_renewals
WHERE document_id = ?
ORDER BY renewed_on DESC, id DESC
''',
      [id],
    );
    return DocumentDetail(
      document: _fromRow(rows.first),
      renewals: renewalRows.map(_renewalFromRow).toList(),
    );
  }

  LifeDocument _fromRow(Map<String, Object?> row) {
    final typeCode = row['type_code'] as String;
    final typeLabel = row['type_label'] as String?;
    return LifeDocument(
      id: row['id'] as int,
      title: row['title'] as String,
      type: DocumentType.fromCode(typeCode),
      // An unknown type code (newer backup) keeps its code as
      // the visible label instead of disappearing into "Other".
      typeLabel: DocumentType.isKnownCode(typeCode)
          ? typeLabel
          : (typeLabel ?? typeCode),
      holderName: row['holder_name'] as String,
      documentNumber: row['document_number'] as String?,
      issuedOn: row['issued_on'] as String?,
      expiryOn: row['expiry_on'] as String?,
      remindDaysBefore: (row['remind_days_before'] as num).toInt(),
      note: row['note'] as String?,
    );
  }

  DocumentRenewal _renewalFromRow(Map<String, Object?> row) {
    return DocumentRenewal(
      id: row['id'] as int,
      documentId: row['document_id'] as int,
      previousExpiryOn: row['previous_expiry_on'] as String?,
      newExpiryOn: row['new_expiry_on'] as String,
      renewedOn: row['renewed_on'] as String,
      note: row['note'] as String?,
    );
  }

  DocumentInput _check({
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
    try {
      return DocumentInput.check(
        title: title,
        type: type,
        typeLabel: typeLabel,
        holderName: holderName,
        documentNumber: documentNumber,
        issuedOn: issuedOn,
        expiryOn: expiryOn,
        remindDaysBefore: remindDaysBefore,
        note: note,
      );
    } on ArgumentError catch (error) {
      throw InvalidDocumentException(error.message as String);
    }
  }

  Map<String, Object?> _values(DocumentInput input) => {
    'title': input.title,
    'type_code': input.type.code,
    'type_label': input.typeLabel,
    'holder_name': input.holderName,
    'document_number': input.documentNumber,
    'issued_on': input.issuedOn,
    'expiry_on': input.expiryOn,
    'remind_days_before': input.remindDaysBefore,
    'note': input.note,
  };

  /// Adds a document and returns its id.
  Future<int> add({
    required String title,
    required DocumentType type,
    String? typeLabel,
    required String holderName,
    String? documentNumber,
    String? issuedOn,
    String? expiryOn,
    required int remindDaysBefore,
    String? note,
  }) async {
    final input = _check(
      title: title,
      type: type,
      typeLabel: typeLabel,
      holderName: holderName,
      documentNumber: documentNumber,
      issuedOn: issuedOn,
      expiryOn: expiryOn,
      remindDaysBefore: remindDaysBefore,
      note: note,
    );
    final db = await _appDatabase.database;
    return db.insert('documents', _values(input));
  }

  /// Corrects a document's details. Deliberately writes NO
  /// renewal history, even when the expiry date changes: this
  /// is the "fix a wrong date" path. A real renewal goes
  /// through [renew] so it is recorded.
  Future<void> update({
    required int id,
    required String title,
    required DocumentType type,
    String? typeLabel,
    required String holderName,
    String? documentNumber,
    String? issuedOn,
    String? expiryOn,
    required int remindDaysBefore,
    String? note,
  }) async {
    final input = _check(
      title: title,
      type: type,
      typeLabel: typeLabel,
      holderName: holderName,
      documentNumber: documentNumber,
      issuedOn: issuedOn,
      expiryOn: expiryOn,
      remindDaysBefore: remindDaysBefore,
      note: note,
    );
    final db = await _appDatabase.database;
    final changed = await db.update(
      'documents',
      {
        ..._values(input),
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [id],
    );
    if (changed == 0) {
      throw const InvalidDocumentException(
        'This document no longer exists. Refresh and try again.',
      );
    }
  }

  /// Renews a document to [newExpiryOn] ('YYYY-MM-DD'): updates
  /// the expiry and records the history row (previous expiry,
  /// new expiry, renewed today, optional note) in one
  /// transaction. The new expiry must be after the current one.
  Future<void> renew({
    required int id,
    required String newExpiryOn,
    String? note,
  }) async {
    final db = await _appDatabase.database;
    await db.transaction((txn) async {
      final rows = await txn.query(
        'documents',
        columns: ['issued_on', 'expiry_on'],
        where: 'id = ?',
        whereArgs: [id],
      );
      if (rows.isEmpty) {
        throw const InvalidDocumentException(
          'This document no longer exists. Refresh and try again.',
        );
      }
      final previousExpiryOn = rows.first['expiry_on'] as String?;
      final String? cleanNote;
      try {
        cleanNote = DocumentInput.checkRenewal(
          previousExpiryOn: previousExpiryOn,
          issuedOn: rows.first['issued_on'] as String?,
          newExpiryOn: newExpiryOn,
          note: note,
        );
      } on ArgumentError catch (error) {
        throw InvalidDocumentException(error.message as String);
      }
      await txn.update(
        'documents',
        {
          'expiry_on': newExpiryOn,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        },
        where: 'id = ?',
        whereArgs: [id],
      );
      await txn.insert('document_renewals', {
        'document_id': id,
        'previous_expiry_on': previousExpiryOn,
        'new_expiry_on': newExpiryOn,
        'renewed_on': AppDates.today(),
        'note': cleanNote,
      });
    });
  }

  /// Deletes a document and its renewal history in one
  /// transaction.
  Future<void> delete(int id) async {
    final db = await _appDatabase.database;
    await db.transaction((txn) async {
      final rows = await txn.query(
        'documents',
        columns: ['id'],
        where: 'id = ?',
        whereArgs: [id],
      );
      if (rows.isEmpty) {
        throw const InvalidDocumentException(
          'This document no longer exists. Refresh and try again.',
        );
      }
      // Renewals first: they reference the document
      // (ON DELETE RESTRICT).
      await txn.delete(
        'document_renewals',
        where: 'document_id = ?',
        whereArgs: [id],
      );
      await txn.delete('documents', where: 'id = ?', whereArgs: [id]);
    });
  }
}
