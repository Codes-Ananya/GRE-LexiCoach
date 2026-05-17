import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

/// Manages the read-write user database (gre_lexicoach_user.db).
///
/// This database is completely separate from the read-only WordNet DB.
/// It stores the user's personal GRE word list and review history.
///
/// Schema version history:
///   v1 — initial schema: user_words + review_history
class UserDatabase {
  UserDatabase._();
  static final UserDatabase instance = UserDatabase._();

  static const String _dbName = 'gre_lexicoach_user.db';
  static const int _schemaVersion = 1;

  Database? _db;

  Future<Database> get database async {
    _db ??= await _openDatabase();
    return _db!;
  }

  Future<Database> _openDatabase() async {
    final dir = await getApplicationDocumentsDirectory();
    final path = p.join(dir.path, _dbName);

    return openDatabase(
      path,
      version: _schemaVersion,
      onCreate: _onCreate,
      onUpgrade: _onUpgrade,
    );
  }

  Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE user_words (
        id                      INTEGER PRIMARY KEY AUTOINCREMENT,
        word                    TEXT    NOT NULL,
        normalized_word         TEXT    NOT NULL,
        selected_part_of_speech TEXT,
        selected_synset_id      TEXT,
        selected_sense_number   INTEGER,
        status                  TEXT    NOT NULL DEFAULT 'New',
        ease_level              INTEGER NOT NULL DEFAULT 0,
        review_count            INTEGER NOT NULL DEFAULT 0,
        correct_count           INTEGER NOT NULL DEFAULT 0,
        wrong_count             INTEGER NOT NULL DEFAULT 0,
        last_reviewed_at        TEXT    NULL,
        next_review_at          TEXT    NOT NULL,
        created_at              TEXT    NOT NULL,
        updated_at              TEXT    NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE review_history (
        id               INTEGER PRIMARY KEY AUTOINCREMENT,
        user_word_id     INTEGER NOT NULL,
        review_type      TEXT    NOT NULL,
        result           TEXT    NOT NULL,
        reviewed_at      TEXT    NOT NULL,
        user_answer_text TEXT    NULL,
        ai_feedback_text TEXT    NULL
      )
    ''');

    // Indexes for fast lookups
    await db.execute(
        'CREATE INDEX idx_uw_normalized ON user_words(normalized_word)');
    await db.execute('CREATE INDEX idx_uw_status ON user_words(status)');
    await db.execute(
        'CREATE INDEX idx_uw_next_review ON user_words(next_review_at)');
    await db
        .execute('CREATE INDEX idx_rh_word_id ON review_history(user_word_id)');
  }

  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    // Future migration scripts go here.
    // Example:
    // if (oldVersion < 2) { await db.execute('ALTER TABLE ...'); }
  }

  Future<void> close() async {
    await _db?.close();
    _db = null;
  }
}
