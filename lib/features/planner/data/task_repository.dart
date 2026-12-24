import '../../../core/database/app_database.dart';
import '../../../core/utils/app_dates.dart';
import '../domain/task.dart';
import '../domain/task_repeat.dart';

/// A task change that is not allowed. [message] is safe to show.
class InvalidTaskException implements Exception {
  const InvalidTaskException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// The only place that reads and writes planner tasks in SQLite.
class TaskRepository {
  TaskRepository(this._appDatabase);

  final AppDatabase _appDatabase;

  /// Every task, open and done. Grouping and sorting for the screen is
  /// the planner logic's job, so the order here does not matter much.
  Future<List<PlannerTask>> getTasks() async {
    final db = await _appDatabase.database;
    final rows = await db.query('tasks', orderBy: 'id');
    return rows.map(_fromRow).toList();
  }

  PlannerTask _fromRow(Map<String, Object?> row) {
    return PlannerTask(
      id: row['id'] as int,
      title: row['title'] as String,
      note: row['note'] as String?,
      dueDate: row['due_date'] as String?,
      dueTime: row['due_time'] as String?,
      priority: TaskPriority.fromCode(row['priority'] as String),
      isDone: row['is_done'] == 1,
      completedAt: row['completed_at'] as String?,
      reminderMinutesBefore: row['reminder_minutes_before'] as int?,
      reminderDaily: row['reminder_daily'] == 1,
      repeat: TaskRepeat.fromCode(row['repeat_kind'] as String?),
      repeatInterval: (row['repeat_interval'] as int?) ?? 1,
      repeatUntilDate: row['repeat_until_date'] as String?,
      repeatMaxCount: row['repeat_max_count'] as int?,
      repeatAnchorDay: row['repeat_anchor_day'] as int?,
      seriesId: row['series_id'] as int?,
      occurrenceNumber: (row['occurrence_number'] as int?) ?? 1,
    );
  }

  /// Adds a task. Returns the new task's id.
  Future<int> add({
    required String title,
    String? note,
    String? dueDate,
    String? dueTime,
    TaskPriority priority = TaskPriority.normal,
    int? reminderMinutesBefore,
    bool reminderDaily = false,
    TaskRepeat repeat = TaskRepeat.none,
    int repeatInterval = 1,
    String? repeatUntilDate,
    int? repeatMaxCount,
  }) async {
    final clean = _validate(
      title: title,
      note: note,
      dueDate: dueDate,
      dueTime: dueTime,
      reminderMinutesBefore: reminderMinutesBefore,
      reminderDaily: reminderDaily,
      repeat: repeat,
      repeatInterval: repeatInterval,
      repeatUntilDate: repeatUntilDate,
      repeatMaxCount: repeatMaxCount,
    );
    final db = await _appDatabase.database;
    return db.transaction((txn) async {
      final id = await txn.insert('tasks', {
        'title': clean.title,
        'note': clean.note,
        'due_date': dueDate,
        'due_time': dueTime,
        'priority': priority.code,
        'reminder_minutes_before': reminderDaily ? null : reminderMinutesBefore,
        'reminder_daily': reminderDaily ? 1 : 0,
        'repeat_kind': repeat.code,
        'repeat_interval': repeat == TaskRepeat.none ? 1 : repeatInterval,
        'repeat_until_date': repeat == TaskRepeat.none ? null : repeatUntilDate,
        'repeat_max_count': repeat == TaskRepeat.none ? null : repeatMaxCount,
        'repeat_anchor_day': repeat == TaskRepeat.none || dueDate == null
            ? null
            : int.parse(dueDate.substring(8, 10)),
        'occurrence_number': 1,
      });
      if (repeat != TaskRepeat.none) {
        // The series is named after its first occurrence.
        await txn.update(
          'tasks',
          {'series_id': id},
          where: 'id = ?',
          whereArgs: [id],
        );
      }
      return id;
    });
  }

  /// Changes a task's details. Done/open state is not touched here;
  /// that is [setDone]'s job, so editing a finished task keeps its
  /// finished moment.
  Future<void> update({
    required int id,
    required String title,
    String? note,
    String? dueDate,
    String? dueTime,
    required TaskPriority priority,
    int? reminderMinutesBefore,
    bool reminderDaily = false,
    TaskRepeat repeat = TaskRepeat.none,
    int repeatInterval = 1,
    String? repeatUntilDate,
    int? repeatMaxCount,
  }) async {
    final clean = _validate(
      title: title,
      note: note,
      dueDate: dueDate,
      dueTime: dueTime,
      reminderMinutesBefore: reminderMinutesBefore,
      reminderDaily: reminderDaily,
      repeat: repeat,
      repeatInterval: repeatInterval,
      repeatUntilDate: repeatUntilDate,
      repeatMaxCount: repeatMaxCount,
    );
    final db = await _appDatabase.database;
    // Edit applies to THIS occurrence. The anchor day only moves when
    // the due date itself was changed, so editing a clamped
    // 28 Feb occurrence does not lose the 31st.
    final existingRows = await db.query(
      'tasks',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    final existing = existingRows.isEmpty ? null : existingRows.first;
    final dueChanged = existing != null && existing['due_date'] != dueDate;
    final anchorDay = repeat == TaskRepeat.none || dueDate == null
        ? null
        : (dueChanged || existing?['repeat_anchor_day'] == null
              ? int.parse(dueDate.substring(8, 10))
              : existing!['repeat_anchor_day'] as int);
    final count = await db.update(
      'tasks',
      {
        'title': clean.title,
        'note': clean.note,
        'due_date': dueDate,
        'due_time': dueTime,
        'priority': priority.code,
        'reminder_minutes_before': reminderDaily ? null : reminderMinutesBefore,
        'reminder_daily': reminderDaily ? 1 : 0,
        'repeat_kind': repeat.code,
        'repeat_interval': repeat == TaskRepeat.none ? 1 : repeatInterval,
        'repeat_until_date': repeat == TaskRepeat.none ? null : repeatUntilDate,
        'repeat_max_count': repeat == TaskRepeat.none ? null : repeatMaxCount,
        'repeat_anchor_day': anchorDay,
        if (repeat != TaskRepeat.none && existing?['series_id'] == null)
          'series_id': id,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [id],
    );
    if (count == 0) {
      throw const InvalidTaskException(
        'This task no longer exists. It may have been deleted.',
      );
    }
  }

  /// Marks a task done (recording the moment) or open again.
  ///
  /// Completing a repeating occurrence creates the next occurrence in
  /// the same transaction (see [TaskRepeatPlan] for late/end rules).
  /// Un-completing removes that auto-created next occurrence only if
  /// it is still open and untouched; an edited or finished next
  /// occurrence is kept, and re-completing then creates no duplicate.
  Future<void> setDone(int id, bool done) async {
    final db = await _appDatabase.database;
    final nowDateTime = DateTime.now();
    final now = nowDateTime.toUtc().toIso8601String();
    await db.transaction((txn) async {
      final rows = await txn.query(
        'tasks',
        where: 'id = ?',
        whereArgs: [id],
        limit: 1,
      );
      if (rows.isEmpty) {
        throw const InvalidTaskException(
          'This task no longer exists. It may have been deleted.',
        );
      }
      final task = _fromRow(rows.first);
      if (task.isDone == done) return;
      await txn.update(
        'tasks',
        {
          'is_done': done ? 1 : 0,
          'completed_at': done ? now : null,
          'updated_at': now,
        },
        where: 'id = ?',
        whereArgs: [id],
      );
      if (task.repeat == TaskRepeat.none || task.seriesId == null) return;

      if (done) {
        final next = TaskRepeatPlan.nextAfterCompletion(
          task,
          AppDates.toDb(nowDateTime),
        );
        if (next == null) return;
        // No duplicate if a later occurrence already exists (for
        // example after un-complete kept an edited next occurrence).
        final later = await txn.query(
          'tasks',
          columns: ['id'],
          where: 'series_id = ? AND occurrence_number > ?',
          whereArgs: [task.seriesId, task.occurrenceNumber],
          limit: 1,
        );
        if (later.isNotEmpty) return;
        await txn.insert('tasks', {
          'title': task.title,
          'note': task.note,
          'due_date': next.dueDate,
          'due_time': task.dueTime,
          'priority': task.priority.code,
          'reminder_minutes_before': task.reminderDaily
              ? null
              : task.reminderMinutesBefore,
          'reminder_daily': task.reminderDaily ? 1 : 0,
          'repeat_kind': task.repeat.code,
          'repeat_interval': task.repeatInterval,
          'repeat_until_date': task.repeatUntilDate,
          'repeat_max_count': task.repeatMaxCount,
          'repeat_anchor_day': task.repeatAnchorDay,
          'series_id': task.seriesId,
          'occurrence_number': task.occurrenceNumber + next.steps,
        });
      } else {
        // Reopened: drop the auto-created next occurrence if nobody
        // has touched it yet (created_at == updated_at and still open).
        final later = await txn.query(
          'tasks',
          where: 'series_id = ? AND occurrence_number > ?',
          whereArgs: [task.seriesId, task.occurrenceNumber],
          orderBy: 'occurrence_number',
          limit: 1,
        );
        if (later.isNotEmpty &&
            later.first['is_done'] == 0 &&
            later.first['created_at'] == later.first['updated_at']) {
          await txn.delete(
            'tasks',
            where: 'id = ?',
            whereArgs: [later.first['id']],
          );
        }
      }
    });
  }

  /// Deletes a task for good. Nothing else links to a task, so this is
  /// a single-row delete; the confirmation dialog is the safety net.
  Future<void> delete(int id) async {
    final db = await _appDatabase.database;
    final count = await db.delete('tasks', where: 'id = ?', whereArgs: [id]);
    if (count == 0) {
      throw const InvalidTaskException(
        'This task no longer exists. It may have been deleted.',
      );
    }
  }

  ({String title, String? note}) _validate({
    required String title,
    required String? note,
    required String? dueDate,
    required String? dueTime,
    required int? reminderMinutesBefore,
    bool reminderDaily = false,
    TaskRepeat repeat = TaskRepeat.none,
    int repeatInterval = 1,
    String? repeatUntilDate,
    int? repeatMaxCount,
  }) {
    final cleanTitle = title.trim();
    if (cleanTitle.isEmpty) {
      throw const InvalidTaskException('Enter what needs to be done.');
    }
    if (dueDate != null && !AppDates.isValidDbDate(dueDate)) {
      throw const InvalidTaskException('Choose a real due date.');
    }
    if (dueTime != null && !_isValidTime(dueTime)) {
      throw const InvalidTaskException('Choose a real due time.');
    }
    if (reminderMinutesBefore != null) {
      if (!TaskReminderOptions.minutes.contains(reminderMinutesBefore)) {
        throw const InvalidTaskException('Choose a reminder time.');
      }
      if (dueDate == null || dueTime == null) {
        throw const InvalidTaskException(
          'A reminder needs a due date and a due time. '
          'Choose both, or turn the reminder off.',
        );
      }
    }
    if (reminderDaily && (dueDate == null || dueTime == null)) {
      throw const InvalidTaskException(
        'Every-day reminder needs a due date and a due time. '
        'Choose both, or turn the reminder off.',
      );
    }
    if (repeat != TaskRepeat.none) {
      if (dueDate == null) {
        throw const InvalidTaskException(
          'A repeating task needs a due date: that is the first day '
          'it happens.',
        );
      }
      if (repeatInterval < 1 || repeatInterval > 365) {
        throw const InvalidTaskException('Choose how often it repeats.');
      }
      if (repeatUntilDate != null && repeatMaxCount != null) {
        throw const InvalidTaskException(
          'Choose one way for the repeat to end: a date, or a number '
          'of times, or never.',
        );
      }
      if (repeatUntilDate != null &&
          (!AppDates.isValidDbDate(repeatUntilDate) ||
              repeatUntilDate.compareTo(dueDate) < 0)) {
        throw const InvalidTaskException(
          'The repeat end date cannot be before the first due date.',
        );
      }
      if (repeatMaxCount != null &&
          (repeatMaxCount < 1 || repeatMaxCount > 10000)) {
        throw const InvalidTaskException('Choose how many times it repeats.');
      }
    }
    final cleanNote = note?.trim();
    return (
      title: cleanTitle,
      note: (cleanNote == null || cleanNote.isEmpty) ? null : cleanNote,
    );
  }

  static bool _isValidTime(String value) {
    final match = RegExp(r'^(\d{2}):(\d{2})$').firstMatch(value);
    if (match == null) return false;
    final hour = int.parse(match.group(1)!);
    final minute = int.parse(match.group(2)!);
    return hour <= 23 && minute <= 59;
  }
}
