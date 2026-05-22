import 'package:sqflite/sqflite.dart';
import '../database/wordnet_database.dart';
import '../models/word_sense.dart';
import '../models/wordnet_entry.dart';

/// Queries the read-only WordNet SQLite database.
///
/// All public methods accept raw (unnormalized) input and normalize
/// internally before querying.
class WordNetRepository {
  final WordNetDatabase _db;

  WordNetRepository({WordNetDatabase? db})
      : _db = db ?? WordNetDatabase.instance;

  // ---------------------------------------------------------------------------
  // Public API
  // ---------------------------------------------------------------------------

  /// Returns all WordNet entries for [rawWord].
  ///
  /// A word can appear under multiple parts of speech (e.g. "aberrant" is both
  /// an adjective and a noun), so this returns a list — usually 1–3 items.
  /// Returns an empty list when the word is not found.
  Future<List<WordNetEntry>> lookupWord(String rawWord) async {
    final normalized = _normalize(rawWord);
    if (normalized.isEmpty) return [];

    final db = await _db.database;

    // Step 1 — find all word rows matching this normalized form.
    final wordRows = await db.query(
      'words',
      columns: ['id', 'word', 'normalized_word', 'part_of_speech'],
      where: 'normalized_word = ?',
      whereArgs: [normalized],
    );

    if (wordRows.isEmpty) return [];

    // Step 2 — for each word row build a full WordNetEntry.
    final entries = <WordNetEntry>[];
    for (final wordRow in wordRows) {
      final entry = await _buildEntry(db, wordRow);
      if (entry != null) entries.add(entry);
    }
    return entries;
  }

  /// Returns [true] if [rawWord] exists in WordNet.
  Future<bool> wordExists(String rawWord) async {
    final normalized = _normalize(rawWord);
    if (normalized.isEmpty) return false;

    final db = await _db.database;
    final rows = await db.query(
      'words',
      columns: ['id'],
      where: 'normalized_word = ?',
      whereArgs: [normalized],
      limit: 1,
    );
    return rows.isNotEmpty;
  }

  // ---------------------------------------------------------------------------
  // Random word sampling — used by Word Challenge / Explore mode
  // ---------------------------------------------------------------------------

  /// Returns up to [count] random [WordNetEntry] objects suitable for GRE study.
  ///
  /// Filtering criteria (applied in SQL for performance):
  ///   • normalized_word length between 5 and 15 characters
  ///   • part_of_speech is adjective, noun, verb, or adverb
  ///   • no spaces or hyphens (excludes compound words)
  ///   • must have at least one sense (INNER JOIN on senses)
  ///
  /// [excludeNormalized] — list of normalized words already in the user's list;
  ///   these are filtered out in Dart after the DB query so the SQL stays simple.
  ///
  /// Fetches [count] × 3 rows from the DB then discards excluded words, so the
  /// returned list is as close to [count] as possible without multiple round-trips.
  Future<List<WordNetEntry>> getRandomWords({
    int count = 20,
    List<String> excludeNormalized = const [],
  }) async {
    final db = await _db.database;
    final fetchLimit = count * 3;

    final wordRows = await db.rawQuery('''
      SELECT DISTINCT w.id, w.word, w.normalized_word, w.part_of_speech
      FROM words w
      INNER JOIN senses s ON s.word_id = w.id
      WHERE LENGTH(w.normalized_word) BETWEEN 5 AND 15
        AND w.part_of_speech IN ('adjective', 'noun', 'verb', 'adverb')
        AND w.normalized_word NOT LIKE '% %'
        AND w.normalized_word NOT LIKE '%-%'
        AND w.normalized_word NOT LIKE '%_%'
      ORDER BY RANDOM()
      LIMIT ?
    ''', [fetchLimit]);

    // Filter out words the user already has, then build full entries.
    final excludeSet = excludeNormalized.toSet();
    final entries = <WordNetEntry>[];
    for (final row in wordRows) {
      if (entries.length >= count) break;
      if (excludeSet.contains(row['normalized_word'] as String)) continue;
      final entry = await _buildEntry(db, row);
      if (entry != null) entries.add(entry);
    }
    return entries;
  }

  /// Total number of distinct word forms in the WordNet database.
  /// Used by the Settings screen for diagnostics.
  Future<int> getTotalWordCount() async {
    final db = await _db.database;
    final rows = await db.rawQuery('SELECT COUNT(*) AS cnt FROM words');
    return (rows.first['cnt'] as int?) ?? 0;
  }

  /// Looks up multiple words at once. Each word is looked up independently.
  /// The result map preserves the original (unnormalized) input as the key.
  Future<Map<String, List<WordNetEntry>>> lookupMany(
      List<String> rawWords) async {
    final results = <String, List<WordNetEntry>>{};
    for (final word in rawWords) {
      results[word] = await lookupWord(word);
    }
    return results;
  }

  // ---------------------------------------------------------------------------
  // Internal helpers
  // ---------------------------------------------------------------------------

  String _normalize(String raw) =>
      raw.trim().toLowerCase().replaceAll(RegExp(r'^[^\w]+|[^\w]+$'), '');

  Future<WordNetEntry?> _buildEntry(
    Database db,
    Map<String, dynamic> wordRow,
  ) async {
    final wordId = wordRow['id'] as int;

    // Step 2a — fetch senses ordered by sense_number.
    final senseRows = await db.query(
      'senses',
      columns: ['id', 'synset_id', 'sense_number', 'definition'],
      where: 'word_id = ?',
      whereArgs: [wordId],
      orderBy: 'sense_number ASC',
    );

    if (senseRows.isEmpty) return null;

    // Step 2b — for each sense fetch examples, synonyms, antonyms.
    final senses = <WordSense>[];
    for (final senseRow in senseRows) {
      final senseId = senseRow['id'] as int;

      // Run the three sub-queries for this sense.
      final exampleRows = await db.query(
        'examples',
        columns: ['example_text'],
        where: 'sense_id = ?',
        whereArgs: [senseId],
      );
      final synonymRows = await db.query(
        'synonyms',
        columns: ['synonym'],
        where: 'sense_id = ?',
        whereArgs: [senseId],
      );
      final antonymRows = await db.query(
        'antonyms',
        columns: ['antonym'],
        where: 'sense_id = ?',
        whereArgs: [senseId],
      );

      senses.add(WordSense(
        synsetId: senseRow['synset_id'] as String,
        senseNumber: senseRow['sense_number'] as int,
        definition: senseRow['definition'] as String,
        examples: exampleRows
            .map((r) => r['example_text'] as String)
            .toList()
            .cast<String>(),
        synonyms: synonymRows
            .map((r) => r['synonym'] as String)
            .toList()
            .cast<String>(),
        antonyms: antonymRows
            .map((r) => r['antonym'] as String)
            .toList()
            .cast<String>(),
      ));
    }

    return WordNetEntry(
      word: wordRow['word'] as String,
      normalizedWord: wordRow['normalized_word'] as String,
      partOfSpeech: wordRow['part_of_speech'] as String,
      senses: senses,
    );
  }
}
