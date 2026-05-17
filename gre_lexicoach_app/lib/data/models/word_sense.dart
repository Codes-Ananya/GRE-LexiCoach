/// One sense (meaning) of a word from the WordNet database.
class WordSense {
  final String synsetId;
  final int senseNumber;
  final String definition;
  final List<String> examples;
  final List<String> synonyms;
  final List<String> antonyms;

  const WordSense({
    required this.synsetId,
    required this.senseNumber,
    required this.definition,
    required this.examples,
    required this.synonyms,
    required this.antonyms,
  });

  Map<String, dynamic> toJson() => {
        'synsetId': synsetId,
        'senseNumber': senseNumber,
        'definition': definition,
        'examples': examples,
        'synonyms': synonyms,
        'antonyms': antonyms,
      };

  factory WordSense.fromJson(Map<String, dynamic> json) => WordSense(
        synsetId: json['synsetId'] as String,
        senseNumber: json['senseNumber'] as int,
        definition: json['definition'] as String,
        examples: List<String>.from(json['examples'] as List),
        synonyms: List<String>.from(json['synonyms'] as List),
        antonyms: List<String>.from(json['antonyms'] as List),
      );
}
