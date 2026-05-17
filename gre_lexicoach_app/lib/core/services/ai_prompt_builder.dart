/// Builds Gemini prompt strings for GRE answer validation.
///
/// All prompt logic is isolated here so:
///   - Prompts are easy to read, edit, and version.
///   - UI widgets never contain raw prompt strings.
///   - GeminiValidationService stays clean and focused on HTTP concerns.
class AiPromptBuilder {
  AiPromptBuilder._();

  // ---------------------------------------------------------------------------
  // Meaning validation
  // ---------------------------------------------------------------------------

  /// Build the prompt that asks Gemini to judge whether [userAnswerText]
  /// correctly captures the meaning of [word].
  ///
  /// The WordNet definition, synonyms, antonyms, and examples are included
  /// so the AI can compare without needing outside knowledge.
  ///
  /// Returns a prompt string that instructs the model to respond with
  /// a single JSON object and nothing else.
  static String meaningValidation({
    required String word,
    required String partOfSpeech,
    required String primaryDefinition,
    required List<String> synonyms,
    required List<String> antonyms,
    required List<String> examples,
    required String userAnswerText,
  }) {
    final synonymStr = synonyms.isEmpty ? 'none listed' : synonyms.join(', ');
    final antonymStr = antonyms.isEmpty ? 'none listed' : antonyms.join(', ');
    final exampleStr = examples.isEmpty ? 'none listed' : '"${examples.first}"';

    return '''
You are evaluating a GRE student's understanding of an English word.

Word: $word
Part of speech: $partOfSpeech
Official definition: $primaryDefinition
Synonyms: $synonymStr
Antonyms: $antonymStr
Example usage: $exampleStr

The student said: "$userAnswerText"

Evaluate whether the student correctly understands the meaning of "$word".

Grading rules:
1. Accept paraphrases and simple language. GRE students do not need dictionary precision.
2. Accept the answer if it captures the core idea, even with minor grammar errors.
3. Mark "almost" if the answer is partially correct, vague, incomplete, or misses an important nuance.
4. Mark "wrong" if the answer is opposite in meaning, unrelated, or clearly confuses this word with another.
5. Do not penalise for simple wording or casual language.
6. Do penalise vague or circular answers that do not actually show understanding.

Score guide:
  correct: 80–100
  almost:  50–79
  wrong:   0–49

Respond with ONLY a valid JSON object — no markdown, no explanation:
{
  "result": "correct",
  "score": 85,
  "feedback": "Short, friendly 1–2 sentence explanation of your judgment.",
  "betterAnswer": "A clear, simple paraphrase of the correct meaning.",
  "detectedIssue": null,
  "shouldAutoGrade": true
}
''';
  }

  // ---------------------------------------------------------------------------
  // Sentence validation
  // ---------------------------------------------------------------------------

  /// Build the prompt that asks Gemini to judge whether [userSentenceText]
  /// uses [word] correctly in context.
  static String sentenceValidation({
    required String word,
    required String partOfSpeech,
    required String primaryDefinition,
    required List<String> synonyms,
    required List<String> examples,
    required String userSentenceText,
  }) {
    final synonymStr = synonyms.isEmpty ? 'none listed' : synonyms.join(', ');
    final exampleStr = examples.isEmpty ? 'none listed' : '"${examples.first}"';

    return '''
You are evaluating whether a GRE student used the English word "$word" correctly in a sentence.

Word: $word
Part of speech: $partOfSpeech
Definition: $primaryDefinition
Synonyms: $synonymStr
Example sentence: $exampleStr

The student wrote: "$userSentenceText"

Evaluate whether the word is used with its correct meaning and in a grammatically reasonable way.

Grading rules:
1. Mark "correct" if "$word" appears in the sentence and is used in the right sense, even if the sentence is simple.
2. Mark "almost" if the usage is understandable but awkward, slightly off-meaning, or the context is unclear.
3. Mark "wrong" if the word is misused, used in the wrong sense, or does not appear in the sentence at all.
4. Ignore minor grammatical errors as long as the word usage is correct.
5. If the exact target word "$word" (or a recognisable inflection) does not appear in the student's sentence, result MUST be "wrong".

Score guide:
  correct: 80–100
  almost:  50–79
  wrong:   0–49

Respond with ONLY a valid JSON object — no markdown, no explanation:
{
  "result": "correct",
  "score": 88,
  "feedback": "Short, friendly 1–2 sentence explanation.",
  "betterAnswer": "A clear example sentence using $word correctly.",
  "detectedIssue": null,
  "shouldAutoGrade": true
}
''';
  }

  // ---------------------------------------------------------------------------
  // Connection test
  // ---------------------------------------------------------------------------

  /// Minimal prompt used by the "Test API Key" button in Settings.
  /// The response is not parsed — any successful response proves the key works.
  static String connectionTest() => 'Reply with exactly the word: ok';
}
