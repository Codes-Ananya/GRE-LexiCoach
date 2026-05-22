import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_colors.dart';
import '../../data/models/wordnet_entry.dart';
import '../../data/repositories/wordnet_repository.dart';
import '../../providers/user_word_provider.dart';

// ---------------------------------------------------------------------------
// WordChallengeScreen
//
// Two modes driven by a random sample of WordNet words:
//
//   Discovery — show word + definition immediately.
//               User decides: Add to My List  |  Skip.
//               Good for exploring vocabulary without pressure.
//
//   Challenge — show word only first.
//               User self-assesses: I Know This  |  Show Me.
//               Definition then revealed.
//               "I Know This" → confirms they knew it (skip, no add).
//               "Show Me"     → add to list or skip.
//
// Flow:
//   Setup → Loading → Playing (card n of N) → Done (summary)
// ---------------------------------------------------------------------------

enum _Mode { discovery, challenge }

enum _Phase { setup, loading, playing, done }

enum _CardStep { word, definition } // challenge mode only

class WordChallengeScreen extends StatefulWidget {
  const WordChallengeScreen({super.key});

  @override
  State<WordChallengeScreen> createState() => _WordChallengeScreenState();
}

class _WordChallengeScreenState extends State<WordChallengeScreen>
    with TickerProviderStateMixin {
  // ── configuration ──────────────────────────────────────────────────────────
  _Mode _mode = _Mode.discovery;
  int _batchSize = 20;

  // ── state ──────────────────────────────────────────────────────────────────
  _Phase _phase = _Phase.setup;
  List<WordNetEntry> _words = [];
  int _currentIndex = 0;
  _CardStep _cardStep = _CardStep.word; // challenge mode only

  // ── session results ────────────────────────────────────────────────────────
  int _addedCount = 0;
  int _knewCount = 0; // challenge: "I knew it" taps
  int _skippedCount = 0;
  final List<String> _addedWords = [];

  // ── animation ──────────────────────────────────────────────────────────────
  late AnimationController _slideCtrl;
  late Animation<Offset> _slideAnim;
  bool _savingWord = false;

  @override
  void initState() {
    super.initState();
    _slideCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
    );
    _slideAnim = Tween<Offset>(
      begin: const Offset(1.0, 0),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _slideCtrl, curve: Curves.easeOut));
  }

  @override
  void dispose() {
    _slideCtrl.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // Navigation helpers
  // ---------------------------------------------------------------------------

  WordNetEntry get _current => _words[_currentIndex];

  Future<void> _loadWords() async {
    setState(() => _phase = _Phase.loading);
    final provider = context.read<UserWordProvider>();
    final excluded =
        provider.words.map((w) => w.normalizedWord).toList();

    try {
      final repo = WordNetRepository();
      final words = await repo.getRandomWords(
        count: _batchSize,
        excludeNormalized: excluded,
      );
      if (!mounted) return;
      if (words.isEmpty) {
        _showSnack('No new words found. Try clearing some from your list.');
        setState(() => _phase = _Phase.setup);
        return;
      }
      setState(() {
        _words = words;
        _currentIndex = 0;
        _addedCount = 0;
        _knewCount = 0;
        _skippedCount = 0;
        _addedWords.clear();
        _cardStep = _CardStep.word;
        _phase = _Phase.playing;
      });
      _slideCtrl.forward(from: 0);
    } catch (e) {
      if (!mounted) return;
      _showSnack('Error loading words. Please try again.');
      setState(() => _phase = _Phase.setup);
    }
  }

  Future<void> _addWord() async {
    if (_savingWord) return;
    setState(() => _savingWord = true);
    final provider = context.read<UserWordProvider>();
    final result = await provider.addFromEntry(_current);
    if (!mounted) return;
    setState(() => _savingWord = false);

    if (result == null) {
      // success
      _addedCount++;
      _addedWords.add(_current.word);
      _showSnack('"${_current.word}" added to your list ✓',
          color: Colors.green[700]);
    } else if (result == 'duplicate') {
      _showSnack('"${_current.word}" is already in your list.');
    } else {
      _showSnack('Could not save word. Please try again.');
      return; // don't advance
    }
    _advance();
  }

  void _skipWord() {
    _skippedCount++;
    _advance();
  }

  void _knewIt() {
    _knewCount++;
    _advance();
  }

  void _revealDefinition() {
    setState(() => _cardStep = _CardStep.definition);
  }

  void _advance() {
    if (_currentIndex + 1 >= _words.length) {
      setState(() => _phase = _Phase.done);
    } else {
      setState(() {
        _currentIndex++;
        _cardStep = _CardStep.word;
      });
      _slideCtrl.forward(from: 0);
    }
  }

  void _restart() {
    setState(() {
      _phase = _Phase.setup;
      _words.clear();
      _currentIndex = 0;
    });
  }

  void _showSnack(String msg, {Color? color}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        duration: const Duration(milliseconds: 1800),
        backgroundColor: color,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Word Challenge'),
        backgroundColor: const Color(0xFF00695C), // deep teal
        foregroundColor: Colors.white,
        actions: _phase == _Phase.playing
            ? [
                Padding(
                  padding: const EdgeInsets.only(right: 16),
                  child: Center(
                    child: Text(
                      '${_currentIndex + 1} / ${_words.length}',
                      style: const TextStyle(
                          fontSize: 14, color: Colors.white70),
                    ),
                  ),
                ),
              ]
            : null,
      ),
      body: AnimatedSwitcher(
        duration: const Duration(milliseconds: 250),
        child: switch (_phase) {
          _Phase.setup   => _buildSetup(),
          _Phase.loading => _buildLoading(),
          _Phase.playing => _buildPlaying(),
          _Phase.done    => _buildDone(),
        },
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Setup screen
  // ---------------------------------------------------------------------------

  Widget _buildSetup() {
    return SingleChildScrollView(
      key: const ValueKey('setup'),
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF00695C), Color(0xFF00897B)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(16),
            ),
            child: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.explore, color: Colors.white, size: 36),
                SizedBox(height: 10),
                Text('Word Challenge',
                    style: TextStyle(
                        color: Colors.white,
                        fontSize: 22,
                        fontWeight: FontWeight.bold)),
                SizedBox(height: 6),
                Text(
                  'Explore random GRE-level words from the built-in dictionary. '
                  'Add the ones you want to study.',
                  style: TextStyle(color: Colors.white70, fontSize: 13),
                ),
              ],
            ),
          ),
          const SizedBox(height: 28),

          // Mode picker
          const Text('Select Mode',
              style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                  color: AppColors.primary)),
          const SizedBox(height: 12),
          _ModeCard(
            title: 'Discovery',
            subtitle:
                'See the word and its definition right away. Swipe through and add what you want to learn.',
            icon: Icons.travel_explore,
            selected: _mode == _Mode.discovery,
            onTap: () => setState(() => _mode = _Mode.discovery),
          ),
          const SizedBox(height: 10),
          _ModeCard(
            title: 'Challenge',
            subtitle:
                'See the word first — test yourself before revealing the definition.',
            icon: Icons.psychology,
            selected: _mode == _Mode.challenge,
            onTap: () => setState(() => _mode = _Mode.challenge),
          ),
          const SizedBox(height: 28),

          // Batch size
          const Text('How many words?',
              style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                  color: AppColors.primary)),
          const SizedBox(height: 12),
          Row(
            children: [10, 20, 30, 50].map((n) {
              final selected = _batchSize == n;
              return Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: GestureDetector(
                    onTap: () => setState(() => _batchSize = n),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      decoration: BoxDecoration(
                        color: selected
                            ? const Color(0xFF00695C)
                            : Colors.grey[100],
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: selected
                              ? const Color(0xFF00695C)
                              : Colors.grey[300]!,
                        ),
                      ),
                      child: Text(
                        '$n',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color:
                              selected ? Colors.white : Colors.grey[700],
                        ),
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 36),

          // Start button
          FilledButton.icon(
            onPressed: _loadWords,
            icon: const Icon(Icons.play_arrow),
            label: Text(
                'Start ${_mode == _Mode.discovery ? 'Discovery' : 'Challenge'} — $_batchSize words'),
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF00695C),
              minimumSize: const Size.fromHeight(52),
              textStyle: const TextStyle(fontSize: 16),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Loading screen
  // ---------------------------------------------------------------------------

  Widget _buildLoading() {
    return const Center(
      key: ValueKey('loading'),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CircularProgressIndicator(color: Color(0xFF00695C)),
          SizedBox(height: 20),
          Text('Fetching random words…',
              style: TextStyle(color: Colors.grey, fontSize: 14)),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Playing screen
  // ---------------------------------------------------------------------------

  Widget _buildPlaying() {
    return Column(
      key: const ValueKey('playing'),
      children: [
        // Progress bar
        LinearProgressIndicator(
          value: (_currentIndex + 1) / _words.length,
          backgroundColor: Colors.grey[200],
          color: const Color(0xFF00695C),
          minHeight: 4,
        ),

        Expanded(
          child: SlideTransition(
            position: _slideAnim,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
              child: _mode == _Mode.discovery
                  ? _DiscoveryCard(
                      entry: _current,
                      onAdd: _savingWord ? null : _addWord,
                      onSkip: _skipWord,
                      saving: _savingWord,
                    )
                  : _ChallengeCard(
                      entry: _current,
                      step: _cardStep,
                      onReveal: _revealDefinition,
                      onKnewIt: _knewIt,
                      onAdd: _savingWord ? null : _addWord,
                      onSkip: _skipWord,
                      saving: _savingWord,
                    ),
            ),
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Done / summary screen
  // ---------------------------------------------------------------------------

  Widget _buildDone() {
    final total = _addedCount + _knewCount + _skippedCount;
    return SingleChildScrollView(
      key: const ValueKey('done'),
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Trophy header
          Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF1A237E), Color(0xFF3949AB)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              children: [
                const Icon(Icons.emoji_events,
                    color: Color(0xFFFFD700), size: 56),
                const SizedBox(height: 12),
                const Text('Session Complete!',
                    style: TextStyle(
                        color: Colors.white,
                        fontSize: 22,
                        fontWeight: FontWeight.bold)),
                const SizedBox(height: 4),
                Text(
                  'You went through $total word${total == 1 ? '' : 's'}',
                  style: const TextStyle(color: Colors.white70, fontSize: 14),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),

          // Stats grid
          Row(
            children: [
              _SummaryTile(
                  icon: Icons.playlist_add,
                  label: 'Added',
                  value: _addedCount,
                  color: Colors.green[700]!),
              if (_mode == _Mode.challenge) ...[
                const SizedBox(width: 12),
                _SummaryTile(
                    icon: Icons.lightbulb_outline,
                    label: 'Knew it',
                    value: _knewCount,
                    color: Colors.amber[700]!),
              ],
              const SizedBox(width: 12),
              _SummaryTile(
                  icon: Icons.skip_next,
                  label: 'Skipped',
                  value: _skippedCount,
                  color: Colors.grey[600]!),
            ],
          ),

          // Added words list
          if (_addedWords.isNotEmpty) ...[
            const SizedBox(height: 24),
            const Text('Added to your list:',
                style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    color: AppColors.primary)),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: _addedWords
                  .map((w) => Chip(
                        label: Text(w,
                            style: const TextStyle(
                                fontWeight: FontWeight.w600, fontSize: 13)),
                        backgroundColor: Colors.green[50],
                        side: BorderSide(color: Colors.green[200]!),
                        avatar: Icon(Icons.check_circle,
                            color: Colors.green[700], size: 16),
                      ))
                  .toList(),
            ),
          ],

          const SizedBox(height: 32),
          // Actions
          FilledButton.icon(
            onPressed: _restart,
            icon: const Icon(Icons.refresh),
            label: const Text('New Session'),
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF00695C),
              minimumSize: const Size.fromHeight(50),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
            ),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.arrow_back),
            label: const Text('Back to Home'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(50),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Discovery card — shows word + definition immediately
// ---------------------------------------------------------------------------

class _DiscoveryCard extends StatelessWidget {
  final WordNetEntry entry;
  final VoidCallback? onAdd;
  final VoidCallback onSkip;
  final bool saving;

  const _DiscoveryCard({
    required this.entry,
    required this.onAdd,
    required this.onSkip,
    required this.saving,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _WordHeader(entry: entry),
        const SizedBox(height: 16),
        _DefinitionPanel(entry: entry, showAll: false),
        const SizedBox(height: 28),
        _AddSkipButtons(
          onAdd: onAdd,
          onSkip: onSkip,
          saving: saving,
          addLabel: 'Add to My List',
          skipLabel: 'Skip',
        ),
        const SizedBox(height: 20),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Challenge card — word only → reveal → decide
// ---------------------------------------------------------------------------

class _ChallengeCard extends StatelessWidget {
  final WordNetEntry entry;
  final _CardStep step;
  final VoidCallback onReveal;
  final VoidCallback onKnewIt;
  final VoidCallback? onAdd;
  final VoidCallback onSkip;
  final bool saving;

  const _ChallengeCard({
    required this.entry,
    required this.step,
    required this.onReveal,
    required this.onKnewIt,
    required this.onAdd,
    required this.onSkip,
    required this.saving,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _WordHeader(entry: entry),
        const SizedBox(height: 24),
        if (step == _CardStep.word) ...[
          // Challenge prompt
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: Colors.orange[50],
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.orange[200]!),
            ),
            child: const Row(
              children: [
                Icon(Icons.psychology, color: Colors.orange, size: 22),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Do you know what this word means?',
                    style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: Colors.orange),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: onKnewIt,
            icon: const Icon(Icons.thumb_up_outlined),
            label: const Text('Yes, I know it!'),
            style: FilledButton.styleFrom(
              backgroundColor: Colors.green[700],
              minimumSize: const Size.fromHeight(52),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
              textStyle: const TextStyle(fontSize: 15),
            ),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: onReveal,
            icon: const Icon(Icons.visibility_outlined),
            label: const Text('Show me the definition'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(52),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
              textStyle: const TextStyle(fontSize: 15),
            ),
          ),
        ] else ...[
          // Definition revealed
          _DefinitionPanel(entry: entry, showAll: false),
          const SizedBox(height: 24),
          _AddSkipButtons(
            onAdd: onAdd,
            onSkip: onSkip,
            saving: saving,
            addLabel: 'Add to My List',
            skipLabel: 'Not for me — Skip',
          ),
        ],
        const SizedBox(height: 20),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Shared sub-widgets
// ---------------------------------------------------------------------------

class _WordHeader extends StatelessWidget {
  final WordNetEntry entry;
  const _WordHeader({required this.entry});

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 3,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Text(
                    entry.word,
                    style: const TextStyle(
                      fontSize: 34,
                      fontWeight: FontWeight.bold,
                      color: AppColors.primary,
                      letterSpacing: 0.5,
                    ),
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppColors.forPos(entry.partOfSpeech)
                        .withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                        color: AppColors.forPos(entry.partOfSpeech)
                            .withValues(alpha: 0.4)),
                  ),
                  child: Text(
                    entry.partOfSpeech,
                    style: TextStyle(
                      color: AppColors.forPos(entry.partOfSpeech),
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _DefinitionPanel extends StatelessWidget {
  final WordNetEntry entry;
  final bool showAll;
  const _DefinitionPanel({required this.entry, required this.showAll});

  @override
  Widget build(BuildContext context) {
    if (!entry.hasSenses) {
      return const Text('No definition available.',
          style: TextStyle(color: Colors.grey));
    }
    final sense = entry.primarySense;
    return Card(
      elevation: 1,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Definition
            const Text('Definition',
                style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.2,
                    color: Colors.grey)),
            const SizedBox(height: 6),
            Text(
              sense.definition,
              style: const TextStyle(fontSize: 15, height: 1.45),
            ),

            // Example
            if (sense.examples.isNotEmpty) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.blue[50],
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.format_quote,
                        size: 16, color: Colors.blue[400]),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        sense.examples.first,
                        style: TextStyle(
                            fontSize: 13,
                            fontStyle: FontStyle.italic,
                            color: Colors.blue[900]),
                      ),
                    ),
                  ],
                ),
              ),
            ],

            // Synonyms
            if (sense.synonyms.isNotEmpty) ...[
              const SizedBox(height: 12),
              const Text('Synonyms',
                  style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.2,
                      color: Colors.grey)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: sense.synonyms.take(5).map((syn) {
                  return Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: AppColors.synonymBg,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(syn,
                        style: const TextStyle(
                            fontSize: 12,
                            color: AppColors.synonymText,
                            fontWeight: FontWeight.w500)),
                  );
                }).toList(),
              ),
            ],

            // Antonyms
            if (sense.antonyms.isNotEmpty) ...[
              const SizedBox(height: 10),
              const Text('Antonyms',
                  style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.2,
                      color: Colors.grey)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: sense.antonyms.take(3).map((ant) {
                  return Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: AppColors.antonymBg,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(ant,
                        style: const TextStyle(
                            fontSize: 12,
                            color: AppColors.antonymText,
                            fontWeight: FontWeight.w500)),
                  );
                }).toList(),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _AddSkipButtons extends StatelessWidget {
  final VoidCallback? onAdd;
  final VoidCallback onSkip;
  final bool saving;
  final String addLabel;
  final String skipLabel;

  const _AddSkipButtons({
    required this.onAdd,
    required this.onSkip,
    required this.saving,
    required this.addLabel,
    required this.skipLabel,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          flex: 3,
          child: FilledButton.icon(
            onPressed: onAdd,
            icon: saving
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: Colors.white))
                : const Icon(Icons.playlist_add),
            label: Text(saving ? 'Saving…' : addLabel),
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF00695C),
              minimumSize: const Size.fromHeight(52),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
              textStyle: const TextStyle(fontSize: 14),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          flex: 2,
          child: OutlinedButton.icon(
            onPressed: onSkip,
            icon: const Icon(Icons.skip_next),
            label: Text(skipLabel),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(52),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
              textStyle: const TextStyle(fontSize: 13),
            ),
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Mode picker card
// ---------------------------------------------------------------------------

class _ModeCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  const _ModeCard({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: selected ? const Color(0xFF00695C).withValues(alpha: 0.07) : Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? const Color(0xFF00695C) : Colors.grey[300]!,
            width: selected ? 2 : 1,
          ),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: selected
                    ? const Color(0xFF00695C).withValues(alpha: 0.12)
                    : Colors.grey[100],
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon,
                  color: selected ? const Color(0xFF00695C) : Colors.grey[500],
                  size: 24),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                          color: selected
                              ? const Color(0xFF00695C)
                              : Colors.black87)),
                  const SizedBox(height: 3),
                  Text(subtitle,
                      style: const TextStyle(
                          fontSize: 12, color: Colors.grey)),
                ],
              ),
            ),
            if (selected)
              const Icon(Icons.check_circle,
                  color: Color(0xFF00695C), size: 22)
            else
              Icon(Icons.radio_button_unchecked,
                  color: Colors.grey[400], size: 22),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Summary tile
// ---------------------------------------------------------------------------

class _SummaryTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final int value;
  final Color color;

  const _SummaryTile({
    required this.icon,
    required this.label,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Card(
        elevation: 1,
        shape:
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            children: [
              Icon(icon, color: color, size: 26),
              const SizedBox(height: 8),
              Text(
                value.toString(),
                style: TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.bold,
                    color: color),
              ),
              Text(label,
                  style:
                      const TextStyle(fontSize: 12, color: Colors.grey)),
            ],
          ),
        ),
      ),
    );
  }
}
