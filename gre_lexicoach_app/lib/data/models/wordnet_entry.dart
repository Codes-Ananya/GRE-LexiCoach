import 'word_sense.dart';

/// One part-of-speech group for a word from WordNet.
/// A word like "aberrant" has two entries: adjective + noun.
class WordNetEntry {
  final String word;
  final String normalizedWord;
  final String partOfSpeech;
  final List<WordSense> senses;

  const WordNetEntry({
    required this.word,
    required this.normalizedWord,
    required this.partOfSpeech,
    required this.senses,
  });

  /// The first (most common) sense for this part-of-speech group.
  WordSense get primarySense => senses.first;

  /// True when at least one sense exists.
  bool get hasSenses => senses.isNotEmpty;

  Map<String, dynamic> toJson() => {
        'word': word,
        'normalizedWord': normalizedWord,
        'partOfSpeech': partOfSpeech,
        'senses': senses.map((s) => s.toJson()).toList(),
      };

  factory WordNetEntry.fromJson(Map<String, dynamic> json) => WordNetEntry(
        word: json['word'] as String,
        normalizedWord: json['normalizedWord'] as String,
        partOfSpeech: json['partOfSpeech'] as String,
        senses: (json['senses'] as List)
            .map((s) => WordSense.fromJson(s as Map<String, dynamic>))
            .toList(),
      );
}
