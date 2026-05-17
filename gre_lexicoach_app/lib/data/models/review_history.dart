/// One review event for a word.
/// Stored in the review_history table of gre_lexicoach_user.db.
/// AI fields (ai_feedback_text) are reserved for Phase 6.
class ReviewHistory {
  final int? id;
  final int userWordId;
  final String reviewType; // e.g. 'flashcard', 'spoken' (Phase 6)
  final String result; // 'again' | 'hard' | 'good' | 'easy'
  final String reviewedAt; // ISO-8601 string
  final String? userAnswerText; // Phase 6
  final String? aiFeedbackText; // Phase 6

  const ReviewHistory({
    this.id,
    required this.userWordId,
    required this.reviewType,
    required this.result,
    required this.reviewedAt,
    this.userAnswerText,
    this.aiFeedbackText,
  });

  Map<String, dynamic> toMap() {
    final map = <String, dynamic>{
      'user_word_id': userWordId,
      'review_type': reviewType,
      'result': result,
      'reviewed_at': reviewedAt,
      'user_answer_text': userAnswerText,
      'ai_feedback_text': aiFeedbackText,
    };
    if (id != null) map['id'] = id;
    return map;
  }

  factory ReviewHistory.fromMap(Map<String, dynamic> map) => ReviewHistory(
        id: map['id'] as int?,
        userWordId: map['user_word_id'] as int,
        reviewType: map['review_type'] as String,
        result: map['result'] as String,
        reviewedAt: map['reviewed_at'] as String,
        userAnswerText: map['user_answer_text'] as String?,
        aiFeedbackText: map['ai_feedback_text'] as String?,
      );
}
