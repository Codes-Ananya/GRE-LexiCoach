import '../../data/models/review_history.dart';
import '../../data/models/user_word.dart';

/// Pure business logic for spaced-repetition scheduling.
///
/// This class has NO database access and NO Flutter imports — it only
/// transforms data, making it easy to read, test, and reason about.
///
/// How it works (beginner-friendly explanation)
/// ---------------------------------------------
/// When a user reviews a flashcard, they report how well they knew it:
///   Again  → didn't know it at all  → review again tomorrow
///   Hard   → knew it with difficulty → review again tomorrow
///   Good   → knew it correctly       → review again in 3 days
///   Easy   → knew it immediately     → review again in 7 days
///
/// The word's STATUS changes based on cumulative correct reviews:
///   Again → always Weak  (struggling)
///   Hard  → always Learning  (still working on it)
///   Good  → Familiar (< 3 total reviews) or Strong (≥ 3 reviews)
///   Easy  → Strong   (< 3 total reviews) or Mastered (≥ 3 reviews)
class SpacedRepetitionService {
  // Private constructor — all methods are static, no instances needed.
  SpacedRepetitionService._();

  // ---------------------------------------------------------------------------
  // Main entry point
  // ---------------------------------------------------------------------------

  /// Apply [result] to [word] and return an **updated copy** of the word.
  ///
  /// [result] must be one of: 'Again' | 'Hard' | 'Good' | 'Easy'
  ///
  /// Does NOT write to the database. The caller (UserWordProvider) handles
  /// saving the returned word and inserting the review history row.
  static UserWord applyResult(UserWord word, String result) {
    final now = DateTime.now();
    final nowIso = now.toIso8601String();

    // Increment review count first — the new count is used in status logic.
    final newReviewCount = word.reviewCount + 1;
    int newCorrectCount = word.correctCount;
    int newWrongCount = word.wrongCount;
    String newStatus;
    String newNextReviewAt;

    if (result == 'Again') {
      // User didn't remember — mark as Weak, show again tomorrow.
      newWrongCount++;
      newStatus = 'Weak';
      newNextReviewAt = _startOfDay(now, daysFromNow: 1);
    } else if (result == 'Hard') {
      // User remembered with difficulty — still Learning, retry tomorrow.
      newWrongCount++;
      newStatus = 'Learning';
      newNextReviewAt = _startOfDay(now, daysFromNow: 1);
    } else if (result == 'Good') {
      // User remembered correctly — advance status, review in 3 days.
      newCorrectCount++;
      newNextReviewAt = _startOfDay(now, daysFromNow: 3);
      // Promote: Familiar until 3 reviews, then Strong.
      newStatus = newReviewCount < 3 ? 'Familiar' : 'Strong';
    } else if (result == 'Easy') {
      // User knew it immediately — fast-track, review in 7 days.
      newCorrectCount++;
      newNextReviewAt = _startOfDay(now, daysFromNow: 7);
      // Promote: Strong until 3 reviews, then Mastered.
      newStatus = newReviewCount < 3 ? 'Strong' : 'Mastered';
    } else {
      throw ArgumentError(
          'Unknown review result: "$result". Expected: Again | Hard | Good | Easy');
    }

    return word.copyWith(
      status: newStatus,
      reviewCount: newReviewCount,
      correctCount: newCorrectCount,
      wrongCount: newWrongCount,
      lastReviewedAt: nowIso,
      nextReviewAt: newNextReviewAt,
      updatedAt: nowIso,
    );
  }

  // ---------------------------------------------------------------------------
  // Review history helper
  // ---------------------------------------------------------------------------

  /// Build the [ReviewHistory] row for a **flashcard** review event.
  ///
  /// Call this BEFORE [applyResult] so [word.id] is still the original id.
  static ReviewHistory buildHistory(UserWord word, String result) {
    return ReviewHistory(
      userWordId: word.id!,
      reviewType: 'flashcard',
      result: result,
      reviewedAt: DateTime.now().toIso8601String(),
      userAnswerText: null, // flashcard has no typed answer
      aiFeedbackText: null, // Phase 6: AI evaluation
    );
  }

  /// Build the [ReviewHistory] row for a **spoken** review event.
  ///
  /// [reviewType]     — 'spoken_meaning' or 'spoken_sentence'
  /// [userAnswerText] — what the user spoke or typed (null if skipped)
  /// [aiFeedbackText] — JSON string from AiValidationResult.toJsonString(),
  ///                    or null if AI was not used / unavailable
  static ReviewHistory buildSpokenHistory(
    UserWord word,
    String result,
    String reviewType,
    String? userAnswerText, {
    String? aiFeedbackText,
  }) {
    return ReviewHistory(
      userWordId: word.id!,
      reviewType: reviewType,
      result: result,
      reviewedAt: DateTime.now().toIso8601String(),
      userAnswerText: userAnswerText,
      aiFeedbackText: aiFeedbackText,
    );
  }

  // ---------------------------------------------------------------------------
  // Date helpers
  // ---------------------------------------------------------------------------

  /// Returns an ISO-8601 string for **midnight** of (today + [daysFromNow]).
  ///
  /// Using midnight keeps scheduling purely date-based so that a word
  /// reviewed at 11 pm is still "due tomorrow" not "due in 23 hours".
  static String _startOfDay(DateTime now, {required int daysFromNow}) {
    final future =
        DateTime(now.year, now.month, now.day).add(Duration(days: daysFromNow));
    return future.toIso8601String();
  }
}
