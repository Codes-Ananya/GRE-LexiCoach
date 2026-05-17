import 'package:flutter/foundation.dart';
import '../core/services/spaced_repetition_service.dart';
import '../data/models/user_word.dart';
import '../data/models/wordnet_entry.dart';
import '../data/repositories/review_history_repository.dart';
import '../data/repositories/user_word_repository.dart';

/// Single source of truth for the user's GRE word list.
///
/// Screens read from this provider via Consumer<UserWordProvider> or
/// context.watch<UserWordProvider>(). They never query the DB directly.
class UserWordProvider extends ChangeNotifier {
  final UserWordRepository _repo;
  final ReviewHistoryRepository _historyRepo;

  UserWordProvider({
    UserWordRepository? repo,
    ReviewHistoryRepository? historyRepo,
  })  : _repo = repo ?? UserWordRepository(),
        _historyRepo = historyRepo ?? ReviewHistoryRepository();

  List<UserWord> _words = [];
  bool _loading = false;

  // ---------------------------------------------------------------------------
  // Public getters — computed from the in-memory list
  // ---------------------------------------------------------------------------

  List<UserWord> get words => List.unmodifiable(_words);
  bool get loading => _loading;

  int get totalCount => _words.length;
  int get newCount => _words.where((w) => w.status == 'New').length;
  int get learningCount => _words.where((w) => w.status == 'Learning').length;
  int get weakCount => _words.where((w) => w.status == 'Weak').length;
  int get familiarCount => _words.where((w) => w.status == 'Familiar').length;
  int get strongCount => _words.where((w) => w.status == 'Strong').length;
  int get masteredCount => _words.where((w) => w.status == 'Mastered').length;

  /// Combined count of Weak + Learning words.
  /// Used on the Home and Stats screens.
  int get weakAndLearningCount => weakCount + learningCount;

  int get dueTodayCount {
    final endOfToday = _endOfToday();
    return _words.where((w) {
      try {
        return !DateTime.parse(w.nextReviewAt).isAfter(endOfToday);
      } catch (_) {
        return false;
      }
    }).length;
  }

  // ---------------------------------------------------------------------------
  // Review word lists — computed from in-memory list (no extra DB round-trip)
  // ---------------------------------------------------------------------------

  /// Words due for review today, ordered by most-overdue first then
  /// by creation date. This is the list used by "Start Today's Review".
  List<UserWord> getDueWords() {
    final endOfToday = _endOfToday();
    final due = _words.where((w) {
      try {
        return !DateTime.parse(w.nextReviewAt).isAfter(endOfToday);
      } catch (_) {
        return false;
      }
    }).toList();

    // Sort: earliest next_review_at first; ties broken by created_at.
    due.sort((a, b) {
      final cmp = a.nextReviewAt.compareTo(b.nextReviewAt);
      return cmp != 0 ? cmp : a.createdAt.compareTo(b.createdAt);
    });
    return due;
  }

  /// Words with status Weak or Learning.
  /// Used by "Review Weak Words".
  List<UserWord> getWeakWords() {
    return _words
        .where((w) => w.status == 'Weak' || w.status == 'Learning')
        .toList()
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
  }

  // ---------------------------------------------------------------------------
  // Duplicate check (fast in-memory, no DB round-trip)
  // ---------------------------------------------------------------------------

  /// Returns true when a word with the same [normalizedWord] AND
  /// [partOfSpeech] is already in the list.
  bool isInList(String normalizedWord, String? partOfSpeech) => _words.any(
        (w) =>
            w.normalizedWord == normalizedWord &&
            w.selectedPartOfSpeech == partOfSpeech,
      );

  // ---------------------------------------------------------------------------
  // Load
  // ---------------------------------------------------------------------------

  Future<void> loadWords() async {
    _loading = true;
    notifyListeners();
    try {
      _words = await _repo.getAll();
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  // ---------------------------------------------------------------------------
  // Add
  // ---------------------------------------------------------------------------

  /// Saves a word from a [WordNetEntry] into the user DB.
  ///
  /// Returns:
  ///   null          — success
  ///   'duplicate'   — word+POS already exists, not saved again
  ///   'error'       — unexpected DB error
  Future<String?> addFromEntry(WordNetEntry entry) async {
    if (isInList(entry.normalizedWord, entry.partOfSpeech)) {
      return 'duplicate';
    }

    final now = DateTime.now().toIso8601String();
    final word = UserWord(
      word: entry.word,
      normalizedWord: entry.normalizedWord,
      selectedPartOfSpeech: entry.partOfSpeech,
      selectedSynsetId: entry.hasSenses ? entry.primarySense.synsetId : null,
      selectedSenseNumber:
          entry.hasSenses ? entry.primarySense.senseNumber : null,
      status: 'New',
      easeLevel: 0,
      reviewCount: 0,
      correctCount: 0,
      wrongCount: 0,
      lastReviewedAt: null,
      nextReviewAt: now, // New words are due immediately
      createdAt: now,
      updatedAt: now,
    );

    try {
      await _repo.insert(word);
      await loadWords(); // Refresh in-memory list
      return null; // success
    } catch (e) {
      debugPrint('[UserWordProvider] insert error: $e');
      return 'error';
    }
  }

  // ---------------------------------------------------------------------------
  // Review (Phase 3)
  // ---------------------------------------------------------------------------

  /// Apply a review [result] ('Again'|'Hard'|'Good'|'Easy') to [word].
  ///
  /// Used by the classic flashcard review screen.
  ///
  /// Steps:
  ///   1. SpacedRepetitionService computes the updated word (pure logic).
  ///   2. Updated word is persisted to the DB.
  ///   3. A review_history row is inserted.
  ///   4. The in-memory list is patched — no full reload needed.
  Future<void> reviewWord(UserWord word, String result) async {
    // 1. Compute new scheduling + status (pure function, no side effects).
    final updatedWord = SpacedRepetitionService.applyResult(word, result);

    // 2. Persist the updated word.
    await _repo.update(updatedWord);

    // 3. Log the review event.
    final history = SpacedRepetitionService.buildHistory(word, result);
    await _historyRepo.insert(history);

    // 4. Patch the in-memory list so the UI refreshes without a full reload.
    final idx = _words.indexWhere((w) => w.id == word.id);
    if (idx != -1) {
      _words[idx] = updatedWord;
      notifyListeners();
    }
  }

  /// Apply a spoken review [result] to [word] and save the user's answer.
  ///
  /// Used by the SpokenReviewScreen (Phase 5) for both
  /// 'spoken_meaning' and 'spoken_sentence' review types.
  ///
  /// [reviewType]     — 'spoken_meaning' or 'spoken_sentence'
  /// [userAnswerText] — the recognized/typed text, or null if the user
  ///                    submitted without providing an answer.
  ///
  /// The spaced repetition scheduling is identical to flashcard review —
  /// SpacedRepetitionService.applyResult is reused without duplication.
  Future<void> reviewWordSpoken(
    UserWord word,
    String result,
    String reviewType,
    String? userAnswerText, {
    String? aiFeedbackText,
  }) async {
    // 1. Same SRS logic as flashcard review.
    final updatedWord = SpacedRepetitionService.applyResult(word, result);

    // 2. Persist the updated word.
    await _repo.update(updatedWord);

    // 3. Log the spoken review event with the user's answer and AI feedback.
    final history = SpacedRepetitionService.buildSpokenHistory(
      word,
      result,
      reviewType,
      userAnswerText,
      aiFeedbackText: aiFeedbackText,
    );
    await _historyRepo.insert(history);

    // 4. Patch in-memory list.
    final idx = _words.indexWhere((w) => w.id == word.id);
    if (idx != -1) {
      _words[idx] = updatedWord;
      notifyListeners();
    }
  }

  // ---------------------------------------------------------------------------
  // Delete
  // ---------------------------------------------------------------------------

  Future<void> deleteWord(int id) async {
    await _repo.delete(id);
    await loadWords();
  }

  // ---------------------------------------------------------------------------
  // Update (generic — used by future phases)
  // ---------------------------------------------------------------------------

  Future<void> updateWord(UserWord word) async {
    await _repo.update(word);
    await loadWords();
  }

  // ---------------------------------------------------------------------------
  // Private helpers
  // ---------------------------------------------------------------------------

  /// End of today at 23:59:59.
  DateTime _endOfToday() {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day, 23, 59, 59);
  }
}
