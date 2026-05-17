import 'package:flutter/material.dart';

/// Central colour palette for GRE LexiCoach.
/// All screens import from here — never hard-code colours elsewhere.
class AppColors {
  AppColors._();

  // Brand
  static const Color primary = Color(0xFF1A237E); // deep indigo
  static const Color primaryLight = Color(0xFF3949AB);
  static const Color background = Color(0xFFF5F5F5);

  // Word status — one colour per status level
  static const Color statusNew = Color(0xFF2196F3); // blue
  static const Color statusLearning = Color(0xFFFF9800); // orange
  static const Color statusWeak = Color(0xFFF44336); // red
  static const Color statusFamiliar = Color(0xFF9C27B0); // purple
  static const Color statusStrong = Color(0xFF4CAF50); // green
  static const Color statusMastered = Color(0xFF1A237E); // indigo

  // Part-of-speech badges
  static const Color posNoun = Color(0xFF4CAF50);
  static const Color posVerb = Color(0xFFFF9800);
  static const Color posAdjective = Color(0xFF9C27B0);
  static const Color posAdverb = Color(0xFF00BCD4);

  // Chip accent colours (synonym / antonym)
  static const Color synonymText = Color(0xFF1565C0);
  static const Color synonymBg = Color(0xFFE3F2FD);
  static const Color antonymText = Color(0xFFB71C1C);
  static const Color antonymBg = Color(0xFFFFEBEE);

  /// Returns the colour for a given word [status] string.
  /// Also handles 'Due Today' which is a filter label, not a DB status.
  static Color forStatus(String status) {
    switch (status) {
      case 'New':
        return statusNew;
      case 'Learning':
        return statusLearning;
      case 'Weak':
        return statusWeak;
      case 'Familiar':
        return statusFamiliar;
      case 'Strong':
        return statusStrong;
      case 'Mastered':
        return statusMastered;
      case 'Due Today':
        return const Color(0xFFE65100); // deep orange — urgency
      default:
        return Colors.grey;
    }
  }

  /// Returns the colour for a given [partOfSpeech] string.
  static Color forPos(String pos) {
    switch (pos.toLowerCase()) {
      case 'noun':
        return posNoun;
      case 'verb':
        return posVerb;
      case 'adjective':
        return posAdjective;
      case 'adverb':
        return posAdverb;
      default:
        return Colors.grey;
    }
  }
}
