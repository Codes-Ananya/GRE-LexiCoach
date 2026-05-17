import '../database/user_database.dart';
import '../models/review_history.dart';

/// CRUD operations for the review_history table.
/// Insertion is used by Phase 3 (flashcard review).
/// The table exists now so the schema is complete from day one.
class ReviewHistoryRepository {
  final UserDatabase _db;

  ReviewHistoryRepository({UserDatabase? db})
      : _db = db ?? UserDatabase.instance;

  /// Inserts a review event. Returns the new row id.
  Future<int> insert(ReviewHistory review) async {
    final db = await _db.database;
    return db.insert('review_history', review.toMap());
  }

  /// All review events for a specific [userWordId], newest first.
  Future<List<ReviewHistory>> getByWordId(int userWordId) async {
    final db = await _db.database;
    final rows = await db.query(
      'review_history',
      where: 'user_word_id = ?',
      whereArgs: [userWordId],
      orderBy: 'reviewed_at DESC',
    );
    return rows.map(ReviewHistory.fromMap).toList();
  }

  /// Most recent [limit] review events for [userWordId], newest first.
  /// Used by the Word Detail screen to show review history.
  Future<List<ReviewHistory>> getRecentByWordId(int userWordId,
      {int limit = 10}) async {
    final db = await _db.database;
    final rows = await db.query(
      'review_history',
      where: 'user_word_id = ?',
      whereArgs: [userWordId],
      orderBy: 'reviewed_at DESC',
      limit: limit,
    );
    return rows.map(ReviewHistory.fromMap).toList();
  }

  /// Total number of review events ever recorded.
  Future<int> getTotalCount() async {
    final db = await _db.database;
    final rows =
        await db.rawQuery('SELECT COUNT(*) AS cnt FROM review_history');
    return (rows.first['cnt'] as int?) ?? 0;
  }

  /// Count of reviews grouped by result string.
  /// Returns e.g. {'Again': 3, 'Hard': 5, 'Good': 12, 'Easy': 7}.
  /// Used to compute accuracy on the Stats screen.
  Future<Map<String, int>> getResultCounts() async {
    final db = await _db.database;
    final rows = await db.rawQuery(
      'SELECT result, COUNT(*) AS cnt FROM review_history GROUP BY result',
    );
    return {for (final r in rows) r['result'] as String: r['cnt'] as int};
  }

  /// Count of reviews done today across all words.
  Future<int> countToday() async {
    final db = await _db.database;
    final now = DateTime.now();
    final todayPrefix =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    final rows = await db.rawQuery(
      "SELECT COUNT(*) AS cnt FROM review_history WHERE reviewed_at LIKE ?",
      ['$todayPrefix%'],
    );
    return (rows.first['cnt'] as int?) ?? 0;
  }

  /// Total number of spoken review events (meaning + sentence combined).
  /// Used by the Stats screen to show voice review activity.
  Future<int> getSpokenReviewsCount() async {
    final db = await _db.database;
    final rows = await db.rawQuery(
      "SELECT COUNT(*) AS cnt FROM review_history "
      "WHERE review_type IN ('spoken_meaning', 'spoken_sentence')",
    );
    return (rows.first['cnt'] as int?) ?? 0;
  }

  /// Number of spoken reviews that received AI feedback.
  /// Used by the Stats screen to show AI validation activity.
  Future<int> getAiCheckedCount() async {
    final db = await _db.database;
    final rows = await db.rawQuery(
      "SELECT COUNT(*) AS cnt FROM review_history "
      "WHERE review_type IN ('spoken_meaning', 'spoken_sentence') "
      "AND ai_feedback_text IS NOT NULL",
    );
    return (rows.first['cnt'] as int?) ?? 0;
  }
}
