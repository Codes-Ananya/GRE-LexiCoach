import 'package:flutter/material.dart';
import 'app.dart';
import 'data/database/wordnet_database.dart';
import 'data/database/user_database.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Pre-warm both databases before the UI starts.
  // This ensures the 47.5 MB WordNet asset copy (first-launch only)
  // happens here rather than lazily on the main thread during active use,
  // which would cause frame skips and sporadic crashes.
  await Future.wait([
    WordNetDatabase.instance.database,
    UserDatabase.instance.database,
  ]);

  runApp(const GRELexiCoachApp());
}
