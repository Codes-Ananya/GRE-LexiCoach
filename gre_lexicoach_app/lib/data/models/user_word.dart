/// A word in the user's personal GRE vocabulary list.
/// Stored in the user_words table of gre_lexicoach_user.db.
class UserWord {
  final int? id;
  final String word;
  final String normalizedWord;
  final String? selectedPartOfSpeech;
  final String? selectedSynsetId;
  final int? selectedSenseNumber;
  final String status; // New | Learning | Weak | Familiar | Strong | Mastered
  final int easeLevel;
  final int reviewCount;
  final int correctCount;
  final int wrongCount;
  final String? lastReviewedAt; // ISO-8601 string, null until first review
  final String nextReviewAt; // ISO-8601 string
  final String createdAt; // ISO-8601 string
  final String updatedAt; // ISO-8601 string

  const UserWord({
    this.id,
    required this.word,
    required this.normalizedWord,
    this.selectedPartOfSpeech,
    this.selectedSynsetId,
    this.selectedSenseNumber,
    this.status = 'New',
    this.easeLevel = 0,
    this.reviewCount = 0,
    this.correctCount = 0,
    this.wrongCount = 0,
    this.lastReviewedAt,
    required this.nextReviewAt,
    required this.createdAt,
    required this.updatedAt,
  });

  // ---------------------------------------------------------------------------
  // Serialisation
  // ---------------------------------------------------------------------------

  Map<String, dynamic> toMap() {
    final map = <String, dynamic>{
      'word': word,
      'normalized_word': normalizedWord,
      'selected_part_of_speech': selectedPartOfSpeech,
      'selected_synset_id': selectedSynsetId,
      'selected_sense_number': selectedSenseNumber,
      'status': status,
      'ease_level': easeLevel,
      'review_count': reviewCount,
      'correct_count': correctCount,
      'wrong_count': wrongCount,
      'last_reviewed_at': lastReviewedAt,
      'next_review_at': nextReviewAt,
      'created_at': createdAt,
      'updated_at': updatedAt,
    };
    if (id != null) map['id'] = id;
    return map;
  }

  factory UserWord.fromMap(Map<String, dynamic> map) => UserWord(
        id: map['id'] as int?,
        word: map['word'] as String,
        normalizedWord: map['normalized_word'] as String,
        selectedPartOfSpeech: map['selected_part_of_speech'] as String?,
        selectedSynsetId: map['selected_synset_id'] as String?,
        selectedSenseNumber: map['selected_sense_number'] as int?,
        status: map['status'] as String? ?? 'New',
        easeLevel: map['ease_level'] as int? ?? 0,
        reviewCount: map['review_count'] as int? ?? 0,
        correctCount: map['correct_count'] as int? ?? 0,
        wrongCount: map['wrong_count'] as int? ?? 0,
        lastReviewedAt: map['last_reviewed_at'] as String?,
        nextReviewAt: map['next_review_at'] as String,
        createdAt: map['created_at'] as String,
        updatedAt: map['updated_at'] as String,
      );

  UserWord copyWith({
    int? id,
    String? word,
    String? normalizedWord,
    String? selectedPartOfSpeech,
    String? selectedSynsetId,
    int? selectedSenseNumber,
    String? status,
    int? easeLevel,
    int? reviewCount,
    int? correctCount,
    int? wrongCount,
    String? lastReviewedAt,
    String? nextReviewAt,
    String? createdAt,
    String? updatedAt,
  }) =>
      UserWord(
        id: id ?? this.id,
        word: word ?? this.word,
        normalizedWord: normalizedWord ?? this.normalizedWord,
        selectedPartOfSpeech: selectedPartOfSpeech ?? this.selectedPartOfSpeech,
        selectedSynsetId: selectedSynsetId ?? this.selectedSynsetId,
        selectedSenseNumber: selectedSenseNumber ?? this.selectedSenseNumber,
        status: status ?? this.status,
        easeLevel: easeLevel ?? this.easeLevel,
        reviewCount: reviewCount ?? this.reviewCount,
        correctCount: correctCount ?? this.correctCount,
        wrongCount: wrongCount ?? this.wrongCount,
        lastReviewedAt: lastReviewedAt ?? this.lastReviewedAt,
        nextReviewAt: nextReviewAt ?? this.nextReviewAt,
        createdAt: createdAt ?? this.createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
      );

  // ---------------------------------------------------------------------------
  // Helpers
  // ---------------------------------------------------------------------------

  /// True when this word is due for review now.
  bool get isDueNow {
    try {
      return DateTime.parse(nextReviewAt).isBefore(
        DateTime.now().add(const Duration(days: 1)),
      );
    } catch (_) {
      return false;
    }
  }

  /// Display label for the next review date.
  String get nextReviewLabel {
    try {
      final due = DateTime.parse(nextReviewAt);
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final dueDay = DateTime(due.year, due.month, due.day);
      final diff = dueDay.difference(today).inDays;
      if (diff <= 0) return 'Due today';
      if (diff == 1) return 'Due tomorrow';
      return 'Due in $diff days';
    } catch (_) {
      return '';
    }
  }
}
