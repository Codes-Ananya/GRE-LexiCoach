import 'dart:convert';

import '../../core/constants/ai_constants.dart';

/// The result returned by Gemini after validating a spoken answer.
///
/// Stored as JSON in review_history.ai_feedback_text so it can be
/// displayed later in the Word Detail screen.
class AiValidationResult {
  /// 'correct' | 'almost' | 'wrong' | 'error'
  final String result;

  /// 0–100. Guides the auto-grade mapping:
  ///   correct + score ≥ 85  →  Easy
  ///   correct + score < 85  →  Good
  ///   almost               →  Hard
  ///   wrong                →  Again
  final int score;

  /// One or two short, friendly sentences of feedback shown to the user.
  final String feedback;

  /// A better phrasing of the answer / a good example sentence.
  final String? betterAnswer;

  /// Short description of what was wrong or unclear, or null if correct.
  final String? detectedIssue;

  /// True when the AI is confident enough to apply the mapped grade
  /// automatically without requiring user confirmation.
  final bool shouldAutoGrade;

  const AiValidationResult({
    required this.result,
    required this.score,
    required this.feedback,
    this.betterAnswer,
    this.detectedIssue,
    this.shouldAutoGrade = true,
  });

  // ---------------------------------------------------------------------------
  // Computed helpers
  // ---------------------------------------------------------------------------

  /// True when the API call itself failed (network error, bad JSON, etc.).
  bool get isError => result == 'error';

  /// Maps the AI result + score to an SRS grade string used by
  /// SpacedRepetitionService.applyResult().
  ///
  ///   correct ≥ 85  →  Easy
  ///   correct < 85  →  Good
  ///   almost        →  Hard
  ///   wrong / error →  Again
  String get autoGrade {
    if (result == 'correct') {
      return score >= AiConstants.easyThreshold ? 'Easy' : 'Good';
    }
    if (result == 'almost') return 'Hard';
    return 'Again';
  }

  /// Short human-readable label: 'Correct', 'Almost', 'Wrong', or 'Error'.
  String get resultLabel {
    switch (result) {
      case 'correct':
        return 'Correct';
      case 'almost':
        return 'Almost';
      case 'wrong':
        return 'Wrong';
      default:
        return 'Error';
    }
  }

  // ---------------------------------------------------------------------------
  // Serialization
  // ---------------------------------------------------------------------------

  /// Serialize to a compact JSON string for storage in ai_feedback_text.
  String toJsonString() => jsonEncode({
        'result': result,
        'score': score,
        'feedback': feedback,
        'betterAnswer': betterAnswer,
        'detectedIssue': detectedIssue,
        'shouldAutoGrade': shouldAutoGrade,
      });

  /// Parse from a JSON string stored in ai_feedback_text.
  /// Returns an error result if the JSON is malformed.
  factory AiValidationResult.fromJsonString(String json) {
    try {
      final map = jsonDecode(json) as Map<String, dynamic>;
      return AiValidationResult(
        result: map['result'] as String? ?? 'error',
        score: map['score'] as int? ?? 0,
        feedback: map['feedback'] as String? ?? '',
        betterAnswer: map['betterAnswer'] as String?,
        detectedIssue: map['detectedIssue'] as String?,
        shouldAutoGrade: map['shouldAutoGrade'] as bool? ?? true,
      );
    } catch (_) {
      return AiValidationResult.error('Could not parse AI feedback.');
    }
  }

  /// Convenience constructor for when the API call fails.
  factory AiValidationResult.error(String message) => AiValidationResult(
        result: 'error',
        score: 0,
        feedback: message,
        shouldAutoGrade: false,
      );
}
