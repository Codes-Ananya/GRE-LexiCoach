import 'package:sqflite/sqflite.dart';
import '../database/user_database.dart';
import '../models/user_word.dart';

/// CRUD operations for the user_words table.
class UserWordRepository {
  final UserDatabase _db;

  UserWordRepository({UserDatabase? db}) : _db = db ?? UserDatabase.instance;

  // ---------------------------------------------------------------------------
  // Write
  // ---------------------------------------------------------------------------

  /// Inserts [word] and returns the new row id.
  /// Throws if a duplicate (same normalized_word + part_of_speech) exists.
  Future<int> insert(UserWord word) async {
    final db = await _db.database;
    return db.insert(
      'user_words',
      word.toMap(),
      conflictAlgorithm: ConflictAlgorithm.abort,
    );
  }

  /// Updates an existing [word] record. Returns number of rows affected.
  Future<int> update(UserWord word) async {
    final db = await _db.database;
    return db.update(
      'user_words',
      word.toMap(),
      where: 'id = ?',
      whereArgs: [word.id],
    );
  }

  /// Deletes the word with [id]. Also cascades nothing — review_history rows
  /// for this word become orphaned (acceptable for Phase 2; Phase 3 can clean).
  Future<int> delete(int id) async {
    final db = await _db.database;
    return db.delete('user_words', where: 'id = ?', whereArgs: [id]);
  }

  // ---------------------------------------------------------------------------
  // Read
  // ---------------------------------------------------------------------------

  /// All words, newest first.
  Future<List<UserWord>> getAll() async {
    final db = await _db.database;
    final rows = await db.query('user_words', orderBy: 'created_at DESC');
    return rows.map(UserWord.fromMap).toList();
  }

  /// Single word by primary key. Returns null if not found.
  Future<UserWord?> getById(int id) async {
    final db = await _db.database;
    final rows = await db.query(
      'user_words',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isEmpty ? null : UserWord.fromMap(rows.first);
  }

  /// Returns true when a word with the same [normalizedWord] AND
  /// [partOfSpeech] is already saved.
  /// This is the duplicate-prevention check.
  Future<bool> exists(String normalizedWord, String? partOfSpeech) async {
    final db = await _db.database;
    final rows = await db.query(
      'user_words',
      columns: ['id'],
      where: 'normalized_word = ? AND selected_part_of_speech = ?',
      whereArgs: [normalizedWord, partOfSpeech],
      limit: 1,
    );
    return rows.isNotEmpty;
  }

  /// Words whose next_review_at is today or earlier.
  /// Ordered by next_review_at ASC (most overdue first), then created_at ASC.
  Future<List<UserWord>> getDueToday() async {
    final db = await _db.database;
    final now = DateTime.now();
    // End of today as ISO string — anything <= this is due
    final endOfToday =
        '${now.year}-${_pad(now.month)}-${_pad(now.day)}T23:59:59';
    final rows = await db.query(
      'user_words',
      where: 'next_review_at <= ?',
      whereArgs: [endOfToday],
      orderBy: 'next_review_at ASC, created_at ASC',
    );
    return rows.map(UserWord.fromMap).toList();
  }

  /// Words with status 'Weak' or 'Learning', ordered by created_at ASC.
  /// Used by the "Review Weak Words" session.
  Future<List<UserWord>> getWeakOrLearning() async {
    final db = await _db.database;
    final rows = await db.query(
      'user_words',
      where: "status = 'Weak' OR status = 'Learning'",
      orderBy: 'created_at ASC',
    );
    return rows.map(UserWord.fromMap).toList();
  }

  /// Count of words grouped by status. Returns e.g. {'New': 5, 'Weak': 2}.
  Future<Map<String, int>> getCountsByStatus() async {
    final db = await _db.database;
    final rows = await db.rawQuery(
      'SELECT status, COUNT(*) AS cnt FROM user_words GROUP BY status',
    );
    return {for (final r in rows) r['status'] as String: r['cnt'] as int};
  }

  // ---------------------------------------------------------------------------
  // Helpers
  // ---------------------------------------------------------------------------

  String _pad(int n) => n.toString().padLeft(2, '0');
}
