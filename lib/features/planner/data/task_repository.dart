import '../../../core/database/app_database.dart';
import '../../../core/utils/app_dates.dart';
import '../domain/task.dart';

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
  }) async {
    final clean = _validate(
      title: title,
      note: note,
      dueDate: dueDate,
      dueTime: dueTime,
      reminderMinutesBefore: reminderMinutesBefore,
    );
    final db = await _appDatabase.database;
    return db.insert('tasks', {
      'title': clean.title,
      'note': clean.note,
      'due_date': dueDate,
      'due_time': dueTime,
      'priority': priority.code,
      'reminder_minutes_before': reminderMinutesBefore,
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
  }) async {
    final clean = _validate(
      title: title,
      note: note,
      dueDate: dueDate,
      dueTime: dueTime,
      reminderMinutesBefore: reminderMinutesBefore,
    );
    final db = await _appDatabase.database;
    final count = await db.update(
      'tasks',
      {
        'title': clean.title,
        'note': clean.note,
        'due_date': dueDate,
        'due_time': dueTime,
        'priority': priority.code,
        'reminder_minutes_before': reminderMinutesBefore,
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
  Future<void> setDone(int id, bool done) async {
    final db = await _appDatabase.database;
    final now = DateTime.now().toUtc().toIso8601String();
    final count = await db.update(
      'tasks',
      {
        'is_done': done ? 1 : 0,
        'completed_at': done ? now : null,
        'updated_at': now,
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
