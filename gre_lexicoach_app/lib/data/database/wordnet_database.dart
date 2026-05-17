import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

/// Manages the read-only WordNet reference database.
///
/// On the first launch the DB is copied from the app's bundled assets into
/// the device's documents directory. On every subsequent launch the existing
/// copy is opened directly, skipping the copy step.
class WordNetDatabase {
  WordNetDatabase._();
  static final WordNetDatabase instance = WordNetDatabase._();

  static const String _assetPath = 'assets/db/wordnet_app.db';
  static const String _dbFileName = 'wordnet_app.db';

  Database? _db;

  Future<Database> get database async {
    _db ??= await _openDatabase();
    return _db!;
  }

  Future<Database> _openDatabase() async {
    final documentsDir = await getApplicationDocumentsDirectory();
    final dbPath = p.join(documentsDir.path, _dbFileName);

    if (!File(dbPath).existsSync()) {
      await _copyFromAssets(dbPath);
    }

    return openDatabase(
      dbPath,
      readOnly: true,
      // No onCreate/onUpgrade — this DB is never modified by the app.
    );
  }

  /// Copies the bundled asset DB to [targetPath].
  /// File.writeAsBytes uses Dart's I/O thread pool — it does NOT block the
  /// main isolate. We deliberately avoid compute() here because passing a
  /// 47.5 MB Uint8List across isolate boundaries would double peak memory.
  Future<void> _copyFromAssets(String targetPath) async {
    debugPrint('[WordNetDatabase] First launch — copying DB from assets...');

    final data = await rootBundle.load(_assetPath);
    final bytes =
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    await File(targetPath).writeAsBytes(bytes, flush: true);

    debugPrint('[WordNetDatabase] DB copy complete (${bytes.length} bytes).');
  }

  Future<void> close() async {
    await _db?.close();
    _db = null;
  }
}
