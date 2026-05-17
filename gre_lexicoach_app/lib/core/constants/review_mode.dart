/// The three review modes available in GRE LexiCoach.
///
///   Flashcard      — classic show-front / reveal-back / rate self
///   SpokenMeaning  — speak the word's meaning aloud, then rate self
///   SpokenSentence — use the word in a sentence aloud, then rate self
///
/// Phase 6 will add AI correctness checking for the spoken modes.
enum ReviewMode {
  flashcard,
  spokenMeaning,
  spokenSentence;

  // ---------------------------------------------------------------------------
  // Labels and constants
  // ---------------------------------------------------------------------------

  /// Human-readable title shown in AppBar and on the completion screen.
  String get label {
    switch (this) {
      case ReviewMode.flashcard:
        return 'Flashcard Review';
      case ReviewMode.spokenMeaning:
        return 'Speak Meaning';
      case ReviewMode.spokenSentence:
        return 'Speak Sentence';
    }
  }

  /// Short subtitle shown on Home screen buttons.
  String get subtitle {
    switch (this) {
      case ReviewMode.flashcard:
        return 'Classic flashcard review';
      case ReviewMode.spokenMeaning:
        return 'Say the meaning aloud';
      case ReviewMode.spokenSentence:
        return 'Use the word in a sentence';
    }
  }

  /// The value stored in review_history.review_type.
  String get historyType {
    switch (this) {
      case ReviewMode.flashcard:
        return 'flashcard';
      case ReviewMode.spokenMeaning:
        return 'spoken_meaning';
      case ReviewMode.spokenSentence:
        return 'spoken_sentence';
    }
  }

  /// The prompt shown above the word card during review.
  String get prompt {
    switch (this) {
      case ReviewMode.flashcard:
        return 'What does this word mean?';
      case ReviewMode.spokenMeaning:
        return 'Say the meaning in your own words.';
      case ReviewMode.spokenSentence:
        return 'Use this word in a sentence.';
    }
  }

  /// Label for the hint / help button shown in the prompt phase.
  String get hintButtonLabel {
    switch (this) {
      case ReviewMode.flashcard:
        return 'Show Answer';
      case ReviewMode.spokenMeaning:
        return 'Show Hint';
      case ReviewMode.spokenSentence:
        return 'Show Meaning';
    }
  }

  /// Icon for the hint button.
  bool get isSpoken =>
      this == ReviewMode.spokenMeaning || this == ReviewMode.spokenSentence;
}
