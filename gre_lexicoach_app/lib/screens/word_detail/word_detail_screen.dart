import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/constants/app_colors.dart';
import '../../data/models/ai_validation_result.dart';
import '../../data/models/review_history.dart';
import '../../data/models/user_word.dart';
import '../../data/models/wordnet_entry.dart';
import '../../data/models/word_sense.dart';
import '../../data/repositories/review_history_repository.dart';
import '../../data/repositories/wordnet_repository.dart';
import '../../providers/user_word_provider.dart';

class WordDetailScreen extends StatelessWidget {
  final UserWord userWord;
  const WordDetailScreen({super.key, required this.userWord});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(userWord.word),
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            icon: const Icon(Icons.delete_outline),
            tooltip: 'Delete word',
            onPressed: () => _confirmDelete(context),
          ),
        ],
      ),
      body: FutureBuilder<List<WordNetEntry>>(
        future: WordNetRepository().lookupWord(userWord.normalizedWord),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          final entries = snapshot.data ?? [];
          return _WordDetailBody(userWord: userWord, entries: entries);
        },
      ),
    );
  }

  Future<void> _confirmDelete(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Delete word?'),
        content: Text('Remove "${userWord.word}" from your GRE list? '
            'All review history for this word will also be removed.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel')),
          TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Delete', style: TextStyle(color: Colors.red))),
        ],
      ),
    );

    if (confirmed == true && context.mounted) {
      await context.read<UserWordProvider>().deleteWord(userWord.id!);
      if (context.mounted) Navigator.pop(context);
    }
  }
}

// ---------------------------------------------------------------------------
// Body
// ---------------------------------------------------------------------------

class _WordDetailBody extends StatelessWidget {
  final UserWord userWord;
  final List<WordNetEntry> entries;

  const _WordDetailBody({required this.userWord, required this.entries});

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _buildUserInfoCard(),
        const SizedBox(height: 16),
        // Review history — loaded async from DB
        if (userWord.id != null) _buildReviewHistoryCard(),
        if (userWord.id != null) const SizedBox(height: 16),
        // WordNet definitions
        if (entries.isEmpty)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Text('WordNet definition not available.',
                  style: TextStyle(color: Colors.grey)),
            ),
          )
        else
          ...entries.map((e) => _WordNetCard(entry: e)),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // User info card — status, scheduling, review stats
  // ---------------------------------------------------------------------------

  Widget _buildUserInfoCard() {
    final statusColor = AppColors.forStatus(userWord.status);
    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Word + POS
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 10,
              children: [
                Text(
                  userWord.word,
                  style: const TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                      color: AppColors.primary),
                ),
                if (userWord.selectedPartOfSpeech != null)
                  _PosBadge(userWord.selectedPartOfSpeech!),
              ],
            ),
            const SizedBox(height: 12),
            const Divider(),
            const SizedBox(height: 8),

            // Status
            _InfoRow(
              label: 'Status',
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: statusColor.withValues(alpha: 0.5)),
                ),
                child: Text(userWord.status,
                    style: TextStyle(
                        color: statusColor, fontWeight: FontWeight.w600)),
              ),
            ),
            const SizedBox(height: 8),

            // Scheduling
            _InfoRow(label: 'Next review', text: userWord.nextReviewLabel),
            _InfoRow(
                label: 'Last reviewed',
                text: userWord.lastReviewedAt != null
                    ? _formatDate(userWord.lastReviewedAt!)
                    : 'Never'),
            _InfoRow(label: 'Added', text: _formatDate(userWord.createdAt)),

            const Divider(height: 20),

            // Review counts
            _InfoRow(
                label: 'Total reviews', text: userWord.reviewCount.toString()),
            _InfoRow(label: 'Correct', text: userWord.correctCount.toString()),
            _InfoRow(label: 'Wrong', text: userWord.wrongCount.toString()),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Review history card
  // ---------------------------------------------------------------------------

  Widget _buildReviewHistoryCard() {
    return FutureBuilder<List<ReviewHistory>>(
      future:
          ReviewHistoryRepository().getRecentByWordId(userWord.id!, limit: 10),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Card(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Center(child: CircularProgressIndicator()),
            ),
          );
        }

        final history = snapshot.data ?? [];
        return Card(
          elevation: 1,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Review History',
                    style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                        color: AppColors.primary)),
                const SizedBox(height: 8),
                if (history.isEmpty)
                  const Text('No reviews yet.',
                      style: TextStyle(color: Colors.grey, fontSize: 13))
                else
                  ...history.map((h) => _HistoryRow(history: h)),
              ],
            ),
          ),
        );
      },
    );
  }

  // ---------------------------------------------------------------------------
  // Helpers
  // ---------------------------------------------------------------------------

  String _formatDate(String iso) {
    try {
      final d = DateTime.parse(iso);
      return '${d.day}/${d.month}/${d.year}';
    } catch (_) {
      return iso;
    }
  }
}

// ---------------------------------------------------------------------------
// Review history row
// ---------------------------------------------------------------------------

class _HistoryRow extends StatelessWidget {
  final ReviewHistory history;
  const _HistoryRow({required this.history});

  @override
  Widget build(BuildContext context) {
    final color = _resultColor(history.result);
    String dateLabel = '';
    try {
      final d = DateTime.parse(history.reviewedAt);
      dateLabel = '${d.day}/${d.month}/${d.year}';
    } catch (_) {}

    final typeLabel = _reviewTypeLabel(history.reviewType);
    final hasAnswer =
        history.userAnswerText != null && history.userAnswerText!.isNotEmpty;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Row 1: result chip + type badge + date
          Row(
            children: [
              // Result chip (Again / Hard / Good / Easy)
              Container(
                width: 60,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: color.withValues(alpha: 0.4)),
                ),
                alignment: Alignment.center,
                child: Text(history.result,
                    style: TextStyle(
                        fontSize: 11,
                        color: color,
                        fontWeight: FontWeight.w600)),
              ),
              const SizedBox(width: 8),
              // Review type badge
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: Colors.grey[100],
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(typeLabel,
                    style:
                        const TextStyle(fontSize: 10, color: Colors.black54)),
              ),
              const Spacer(),
              Text(dateLabel,
                  style: const TextStyle(fontSize: 11, color: Colors.grey)),
            ],
          ),

          // Row 2: user's spoken/typed answer (if any)
          if (hasAnswer) ...[
            const SizedBox(height: 4),
            Padding(
              padding: const EdgeInsets.only(left: 4),
              child: Text(
                '”${history.userAnswerText}”',
                style: const TextStyle(
                    fontSize: 12,
                    color: Colors.black54,
                    fontStyle: FontStyle.italic),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],

          // Row 3: AI feedback (if any)
          if (history.aiFeedbackText != null &&
              history.aiFeedbackText!.isNotEmpty)
            _buildAiFeedback(history.aiFeedbackText!),
        ],
      ),
    );
  }

  /// Parse stored AI feedback JSON and show a compact summary.
  Widget _buildAiFeedback(String aiFeedbackJson) {
    try {
      final ai = AiValidationResult.fromJsonString(aiFeedbackJson);
      if (ai.result == 'error') return const SizedBox.shrink();
      final (color, icon) = switch (ai.result) {
        'correct' => (Colors.green[700]!, Icons.check_circle_outline),
        'almost' => (Colors.orange[700]!, Icons.adjust),
        _ => (Colors.red[700]!, Icons.cancel_outlined),
      };
      return Padding(
        padding: const EdgeInsets.only(left: 4, top: 4),
        child: Row(children: [
          Icon(Icons.auto_awesome, size: 12, color: Colors.deepPurple[400]),
          const SizedBox(width: 4),
          Icon(icon, size: 12, color: color),
          const SizedBox(width: 4),
          Text('${ai.score}/100',
              style: TextStyle(
                  fontSize: 11, color: color, fontWeight: FontWeight.w600)),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              ai.feedback,
              style: const TextStyle(fontSize: 11, color: Colors.black54),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ]),
      );
    } catch (_) {
      return const SizedBox.shrink();
    }
  }

  /// Map the stored review_type string to a short human-readable label.
  String _reviewTypeLabel(String reviewType) {
    switch (reviewType) {
      case 'flashcard':
        return 'Flashcard';
      case 'spoken_meaning':
        return 'Spoken Meaning';
      case 'spoken_sentence':
        return 'Spoken Sentence';
      default:
        return reviewType;
    }
  }

  Color _resultColor(String result) {
    switch (result) {
      case 'Again':
        return Colors.red[400]!;
      case 'Hard':
        return Colors.orange[600]!;
      case 'Good':
        return Colors.blue[500]!;
      case 'Easy':
        return Colors.green[600]!;
      default:
        return Colors.grey;
    }
  }
}

// ---------------------------------------------------------------------------
// Info row — label + value
// ---------------------------------------------------------------------------

class _InfoRow extends StatelessWidget {
  final String label;
  final String? text;
  final Widget? child;
  const _InfoRow({required this.label, this.text, this.child});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          SizedBox(
            width: 110,
            child: Text(label,
                style: const TextStyle(color: Colors.grey, fontSize: 13)),
          ),
          if (text != null)
            Text(text!,
                style:
                    const TextStyle(fontWeight: FontWeight.w500, fontSize: 13)),
          if (child != null) child!,
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// WordNet definition card
// ---------------------------------------------------------------------------

class _WordNetCard extends StatefulWidget {
  final WordNetEntry entry;
  const _WordNetCard({required this.entry});

  @override
  State<_WordNetCard> createState() => _WordNetCardState();
}

class _WordNetCardState extends State<_WordNetCard> {
  bool _showAll = false;

  @override
  Widget build(BuildContext context) {
    final entry = widget.entry;
    final senses = _showAll ? entry.senses : [entry.primarySense];

    return Card(
      margin: const EdgeInsets.only(bottom: 14),
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              const Text('WordNet',
                  style: TextStyle(fontSize: 11, color: Colors.grey)),
              const SizedBox(width: 8),
              _PosBadge(entry.partOfSpeech),
            ]),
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
// Shared display widgets
// ---------------------------------------------------------------------------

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
