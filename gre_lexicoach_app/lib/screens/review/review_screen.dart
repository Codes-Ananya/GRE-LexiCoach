import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/constants/app_colors.dart';
import '../../data/models/user_word.dart';
import '../../data/models/word_sense.dart';
import '../../data/models/wordnet_entry.dart';
import '../../data/repositories/wordnet_repository.dart';
import '../../providers/user_word_provider.dart';

// ---------------------------------------------------------------------------
// ReviewScreen
// ---------------------------------------------------------------------------
// Accepts a pre-loaded list of words and a title string (e.g. "Today's Review"
// or "Weak Words Review"). Handles the full flashcard flow:
//   1. Show word front (word, POS, status, Reveal button)
//   2. After Reveal: show WordNet definition + answer buttons
//   3. User taps Again / Hard / Good / Easy
//   4. Save result via UserWordProvider → advance to next card
//   5. When all cards done: show completion summary
// ---------------------------------------------------------------------------

class ReviewScreen extends StatefulWidget {
  final List<UserWord> words;
  final String title;

  const ReviewScreen({
    super.key,
    required this.words,
    required this.title,
  });

  @override
  State<ReviewScreen> createState() => _ReviewScreenState();
}

class _ReviewScreenState extends State<ReviewScreen> {
  int _currentIndex = 0;
  bool _revealed = false;
  bool _saving = false;

  // Per-result tallies shown on the completion screen.
  final Map<String, int> _resultCounts = {
    'Again': 0,
    'Hard': 0,
    'Good': 0,
    'Easy': 0,
  };

  // Holds the Future for the current card's WordNet lookup.
  // Stored as a field so it doesn't re-fire on every setState().
  late Future<List<WordNetEntry>> _definitionFuture;
  final _wordNetRepo = WordNetRepository();

  @override
  void initState() {
    super.initState();
    _loadDefinitionForCurrent();
  }

  // ---------------------------------------------------------------------------
  // Helpers
  // ---------------------------------------------------------------------------

  UserWord get _currentWord => widget.words[_currentIndex];
  bool get _done => _currentIndex >= widget.words.length;

  /// Start fetching the WordNet definition for the current card.
  /// Called once on init and again each time we advance to the next card.
  void _loadDefinitionForCurrent() {
    if (!_done) {
      _definitionFuture = _wordNetRepo.lookupWord(_currentWord.normalizedWord);
    }
  }

  void _reveal() => setState(() => _revealed = true);

  /// Called when the user taps one of the four answer buttons.
  Future<void> _submitResult(String result) async {
    if (_saving) return; // Prevent double-tap
    setState(() => _saving = true);

    // Tally for the completion summary.
    _resultCounts[result] = (_resultCounts[result] ?? 0) + 1;

    // Persist the review result (updates word + inserts history row).
    await context.read<UserWordProvider>().reviewWord(_currentWord, result);

    setState(() {
      _currentIndex++;
      _revealed = false;
      _saving = false;
      _loadDefinitionForCurrent();
    });
  }

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        // Progress bar in the AppBar bottom slot shows how far along we are.
        bottom: _done
            ? null
            : PreferredSize(
                preferredSize: const Size.fromHeight(4),
                child: LinearProgressIndicator(
                  value: widget.words.isEmpty
                      ? 1.0
                      : _currentIndex / widget.words.length,
                  backgroundColor: Colors.white24,
                  valueColor:
                      const AlwaysStoppedAnimation<Color>(Colors.white70),
                ),
              ),
      ),
      body: _done ? _buildCompletion() : _buildCard(),
    );
  }

  // ---------------------------------------------------------------------------
  // Flashcard
  // ---------------------------------------------------------------------------

  Widget _buildCard() {
    final word = _currentWord;
    final statusColor = AppColors.forStatus(word.status);

    return Column(
      children: [
        // ── Progress label ─────────────────────────────────────────────────
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Text(
            '${_currentIndex + 1} of ${widget.words.length}',
            style: const TextStyle(color: Colors.grey, fontSize: 13),
          ),
        ),

        // ── Card content (scrollable so long definitions don't overflow) ───
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Front of card — always visible
                _buildFront(word, statusColor),
                const SizedBox(height: 16),

                // Back of card — animated fade+slide reveal
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 280),
                  switchInCurve: Curves.easeOut,
                  transitionBuilder: (child, animation) => FadeTransition(
                    opacity: animation,
                    child: SlideTransition(
                      position: Tween<Offset>(
                        begin: const Offset(0, 0.08),
                        end: Offset.zero,
                      ).animate(animation),
                      child: child,
                    ),
                  ),
                  child: !_revealed
                      ? Center(
                          key: const ValueKey('reveal-btn'),
                          child: ElevatedButton.icon(
                            onPressed: _reveal,
                            icon: const Icon(Icons.visibility),
                            label: const Text('Reveal Answer',
                                style: TextStyle(fontSize: 16)),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.primary,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 32, vertical: 14),
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12)),
                            ),
                          ),
                        )
                      : KeyedSubtree(
                          key: const ValueKey('definition'),
                          child: _buildDefinitionSection(),
                        ),
                ),
              ],
            ),
          ),
        ),

        // ── Answer buttons — only visible after Reveal ─────────────────────
        if (_revealed) _buildAnswerButtons(),
      ],
    );
  }

  Widget _buildFront(UserWord word, Color statusColor) {
    return Card(
      elevation: 3,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Word + POS badge on the same line
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 10,
              children: [
                Text(
                  word.word,
                  style: const TextStyle(
                      fontSize: 32,
                      fontWeight: FontWeight.bold,
                      color: AppColors.primary),
                ),
                if (word.selectedPartOfSpeech != null)
                  _PosBadge(word.selectedPartOfSpeech!),
              ],
            ),
            const SizedBox(height: 12),
            // Status badge
            _StatusChip(status: word.status, color: statusColor),
          ],
        ),
      ),
    );
  }

  /// Loads the WordNet definition for the current word and displays it.
  Widget _buildDefinitionSection() {
    return FutureBuilder<List<WordNetEntry>>(
      future: _definitionFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(
            child: Padding(
              padding: EdgeInsets.all(32),
              child: CircularProgressIndicator(),
            ),
          );
        }
        final entries = snapshot.data ?? [];
        if (entries.isEmpty) {
          return const Card(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Text('No definition found in WordNet.',
                  style: TextStyle(color: Colors.grey)),
            ),
          );
        }
        return _DefinitionCard(entry: entries.first);
      },
    );
  }

  // ---------------------------------------------------------------------------
  // Answer buttons
  // ---------------------------------------------------------------------------

  Widget _buildAnswerButtons() {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
      decoration: const BoxDecoration(
        color: Colors.white,
        boxShadow: [
          BoxShadow(color: Colors.black12, blurRadius: 8, offset: Offset(0, -2))
        ],
      ),
      child: _saving
          ? const Center(
              child: Padding(
              padding: EdgeInsets.all(12),
              child: CircularProgressIndicator(),
            ))
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'How well did you know this?',
                  style: TextStyle(fontSize: 12, color: Colors.grey),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    _ResultButton(
                      label: 'Again',
                      subtitle: 'Tomorrow',
                      color: Colors.red[400]!,
                      onTap: () => _submitResult('Again'),
                    ),
                    const SizedBox(width: 8),
                    _ResultButton(
                      label: 'Hard',
                      subtitle: 'Tomorrow',
                      color: Colors.orange[600]!,
                      onTap: () => _submitResult('Hard'),
                    ),
                    const SizedBox(width: 8),
                    _ResultButton(
                      label: 'Good',
                      subtitle: '3 days',
                      color: Colors.blue[500]!,
                      onTap: () => _submitResult('Good'),
                    ),
                    const SizedBox(width: 8),
                    _ResultButton(
                      label: 'Easy',
                      subtitle: '7 days',
                      color: Colors.green[600]!,
                      onTap: () => _submitResult('Easy'),
                    ),
                  ],
                ),
              ],
            ),
    );
  }

  // ---------------------------------------------------------------------------
  // Completion screen
  // ---------------------------------------------------------------------------

  Widget _buildCompletion() {
    final total = widget.words.length;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.celebration, size: 72, color: AppColors.primary),
            const SizedBox(height: 20),
            const Text(
              'Review Complete!',
              style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.bold,
                  color: AppColors.primary),
            ),
            const SizedBox(height: 6),
            Text(
              'You reviewed $total word${total == 1 ? '' : 's'}',
              style: const TextStyle(color: Colors.grey, fontSize: 15),
            ),
            const SizedBox(height: 28),

            // Result breakdown card
            Card(
              elevation: 1,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16)),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 20),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    _SummaryCount(
                        label: 'Again',
                        count: _resultCounts['Again']!,
                        color: Colors.red[400]!),
                    _SummaryCount(
                        label: 'Hard',
                        count: _resultCounts['Hard']!,
                        color: Colors.orange[600]!),
                    _SummaryCount(
                        label: 'Good',
                        count: _resultCounts['Good']!,
                        color: Colors.blue[500]!),
                    _SummaryCount(
                        label: 'Easy',
                        count: _resultCounts['Easy']!,
                        color: Colors.green[600]!),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 32),
            ElevatedButton.icon(
              onPressed: () => Navigator.pop(context),
              icon: const Icon(Icons.home),
              label: const Text('Return Home'),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
                padding:
                    const EdgeInsets.symmetric(horizontal: 36, vertical: 14),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Definition card — shows the primary (or all) WordNet senses
// ---------------------------------------------------------------------------

class _DefinitionCard extends StatefulWidget {
  final WordNetEntry entry;
  const _DefinitionCard({required this.entry});

  @override
  State<_DefinitionCard> createState() => _DefinitionCardState();
}

class _DefinitionCardState extends State<_DefinitionCard> {
  bool _showAll = false;

  @override
  Widget build(BuildContext context) {
    final entry = widget.entry;
    final senses = _showAll ? entry.senses : [entry.primarySense];

    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Definition',
              style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: Colors.grey,
                  letterSpacing: 0.5),
            ),
            const Divider(height: 16),
            ...senses.map((s) => _SenseBlock(sense: s)),
            if (entry.senses.length > 1)
              TextButton(
                onPressed: () => setState(() => _showAll = !_showAll),
                child: Text(
                  _showAll
                      ? 'Show primary meaning only'
                      : 'Show all ${entry.senses.length} meanings',
                  style: const TextStyle(color: AppColors.primary),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Answer button — one of the four result options
// ---------------------------------------------------------------------------

class _ResultButton extends StatelessWidget {
  final String label;
  final String subtitle;
  final Color color;
  final VoidCallback onTap;

  const _ResultButton({
    required this.label,
    required this.subtitle,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: color.withValues(alpha: 0.45)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(label,
                  style: TextStyle(
                      fontWeight: FontWeight.bold, color: color, fontSize: 14)),
              const SizedBox(height: 2),
              Text(subtitle, style: TextStyle(fontSize: 10, color: color)),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Completion summary — count per result type
// ---------------------------------------------------------------------------

class _SummaryCount extends StatelessWidget {
  final String label;
  final int count;
  final Color color;

  const _SummaryCount({
    required this.label,
    required this.count,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          count.toString(),
          style: TextStyle(
              fontSize: 28, fontWeight: FontWeight.bold, color: color),
        ),
        const SizedBox(height: 2),
        Text(label, style: TextStyle(fontSize: 12, color: color)),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Small display widgets — POS badge, status chip, sense block, chip row
// ---------------------------------------------------------------------------

class _PosBadge extends StatelessWidget {
  final String pos;
  const _PosBadge(this.pos);

  @override
  Widget build(BuildContext context) {
    final color = AppColors.forPos(pos);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.5)),
      ),
      child: Text(pos,
          style: TextStyle(
              fontSize: 11, color: color, fontWeight: FontWeight.w600)),
    );
  }
}

class _StatusChip extends StatelessWidget {
  final String status;
  final Color color;
  const _StatusChip({required this.status, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Text(status,
          style: TextStyle(color: color, fontWeight: FontWeight.w600)),
    );
  }
}

class _SenseBlock extends StatelessWidget {
  final WordSense sense;
  const _SenseBlock({required this.sense});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${sense.senseNumber}. ',
                style: const TextStyle(
                    fontWeight: FontWeight.bold, color: Colors.grey)),
            Expanded(
                child: Text(sense.definition,
                    style: const TextStyle(fontSize: 14))),
          ]),
          if (sense.examples.isNotEmpty) ...[
            const SizedBox(height: 4),
            ...sense.examples.map((ex) => Padding(
                  padding: const EdgeInsets.only(left: 16, bottom: 2),
                  child: Text('"$ex"',
                      style: const TextStyle(
                          fontStyle: FontStyle.italic,
                          color: Colors.black54,
                          fontSize: 12)),
                )),
          ],
          if (sense.synonyms.isNotEmpty) ...[
            const SizedBox(height: 4),
            _ChipRow(
                label: 'Syn',
                items: sense.synonyms,
                textColor: AppColors.synonymText,
                bgColor: AppColors.synonymBg),
          ],
          if (sense.antonyms.isNotEmpty) ...[
            const SizedBox(height: 2),
            _ChipRow(
                label: 'Ant',
                items: sense.antonyms,
                textColor: AppColors.antonymText,
                bgColor: AppColors.antonymBg),
          ],
        ],
      ),
    );
  }
}

class _ChipRow extends StatelessWidget {
  final String label;
  final List<String> items;
  final Color textColor;
  final Color bgColor;

  const _ChipRow({
    required this.label,
    required this.items,
    required this.textColor,
    required this.bgColor,
  });

  @override
  Widget build(BuildContext context) {
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 4,
      runSpacing: 2,
      children: [
        Text('$label: ',
            style: TextStyle(
                fontSize: 11, fontWeight: FontWeight.w600, color: textColor)),
        ...items.map((t) => Chip(
              label: Text(t, style: TextStyle(fontSize: 10, color: textColor)),
              backgroundColor: bgColor,
              side: BorderSide.none,
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 2),
            )),
      ],
    );
  }
}
