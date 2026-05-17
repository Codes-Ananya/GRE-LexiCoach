import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/constants/app_colors.dart';
import '../../data/models/wordnet_entry.dart';
import '../../data/models/word_sense.dart';
import '../../data/repositories/wordnet_repository.dart';
import '../../providers/user_word_provider.dart';

// ---------------------------------------------------------------------------
// Add state per WordNetEntry card
// ---------------------------------------------------------------------------
enum _CardState { idle, loading, added, duplicate, error }

class _LookupResult {
  final String rawWord;
  final List<WordNetEntry> entries; // empty = not found in WordNet
  _LookupResult({required this.rawWord, required this.entries});
  bool get found => entries.isNotEmpty;
}

// ---------------------------------------------------------------------------
// Screen
// ---------------------------------------------------------------------------

class AddWordsScreen extends StatefulWidget {
  const AddWordsScreen({super.key});

  @override
  State<AddWordsScreen> createState() => _AddWordsScreenState();
}

class _AddWordsScreenState extends State<AddWordsScreen> {
  final _controller = TextEditingController();
  final _wordNetRepo = WordNetRepository();

  bool _lookingUp = false;
  List<_LookupResult> _results = [];

  /// Per-card add state.  Key = "normalizedWord|partOfSpeech"
  final Map<String, _CardState> _cardStates = {};

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // Lookup
  // ---------------------------------------------------------------------------

  Future<void> _lookup() async {
    final raw = _controller.text.trim();
    if (raw.isEmpty) return;

    // Split on newlines, commas, or semicolons; strip blanks
    final words = raw
        .split(RegExp(r'[\n,;]+'))
        .map((w) => w.trim())
        .where((w) => w.isNotEmpty)
        .toList();

    setState(() {
      _lookingUp = true;
      _results = [];
      _cardStates.clear();
    });

    final provider = context.read<UserWordProvider>();
    final results = <_LookupResult>[];

    for (final word in words) {
      final entries = await _wordNetRepo.lookupWord(word);
      results.add(_LookupResult(rawWord: word, entries: entries));

      // Pre-mark cards that are already saved
      for (final entry in entries) {
        final key = _key(entry);
        if (provider.isInList(entry.normalizedWord, entry.partOfSpeech)) {
          _cardStates[key] = _CardState.duplicate;
        }
      }
    }

    setState(() {
      _results = results;
      _lookingUp = false;
    });
  }

  // ---------------------------------------------------------------------------
  // Add one entry
  // ---------------------------------------------------------------------------

  Future<void> _addEntry(WordNetEntry entry) async {
    final key = _key(entry);
    setState(() => _cardStates[key] = _CardState.loading);

    final provider = context.read<UserWordProvider>();
    final result = await provider.addFromEntry(entry);

    setState(() {
      if (result == null) {
        _cardStates[key] = _CardState.added;
      } else if (result == 'duplicate') {
        _cardStates[key] = _CardState.duplicate;
      } else {
        _cardStates[key] = _CardState.error;
      }
    });
  }

  // ---------------------------------------------------------------------------
  // Add all found & not-yet-added
  // ---------------------------------------------------------------------------

  Future<void> _addAll() async {
    final toAdd = <WordNetEntry>[];
    for (final result in _results) {
      for (final entry in result.entries) {
        final key = _key(entry);
        final state = _cardStates[key] ?? _CardState.idle;
        if (state == _CardState.idle) toAdd.add(entry);
      }
    }
    for (final entry in toAdd) {
      await _addEntry(entry);
    }
  }

  String _key(WordNetEntry e) => '${e.normalizedWord}|${e.partOfSpeech}';

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Add Words'),
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
      ),
      body: Column(
        children: [
          _buildInputBar(),
          Expanded(child: _buildBody()),
        ],
      ),
    );
  }

  Widget _buildInputBar() {
    return Container(
      color: AppColors.background,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _controller,
            maxLines: 3,
            minLines: 1,
            textInputAction: TextInputAction.done,
            decoration: InputDecoration(
              hintText:
                  'Enter one or more words\n(separate by comma or new line)',
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: BorderSide.none,
              ),
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: _lookingUp ? null : _lookup,
                  icon: _lookingUp
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                              color: Colors.white, strokeWidth: 2))
                      : const Icon(Icons.search),
                  label: const Text('Look Up'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8)),
                  ),
                ),
              ),
              if (_hasAddableEntries()) ...[
                const SizedBox(width: 10),
                ElevatedButton.icon(
                  onPressed: _addAll,
                  icon: const Icon(Icons.playlist_add),
                  label: const Text('Add All'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.green[700],
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                        vertical: 14, horizontal: 16),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8)),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  bool _hasAddableEntries() {
    for (final r in _results) {
      for (final e in r.entries) {
        final state = _cardStates[_key(e)] ?? _CardState.idle;
        if (state == _CardState.idle) return true;
      }
    }
    return false;
  }

  Widget _buildBody() {
    if (_lookingUp) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_results.isEmpty) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.add_circle_outline, size: 64, color: AppColors.primary),
            SizedBox(height: 16),
            Text(
              'Type a word above and tap Look Up',
              style: TextStyle(color: Colors.grey, fontSize: 15),
            ),
            SizedBox(height: 6),
            Text(
              'You can enter multiple words at once',
              style: TextStyle(color: Colors.grey, fontSize: 13),
            ),
          ],
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.all(16),
      // +1 for the summary banner at the top
      itemCount: _results.length + 1,
      itemBuilder: (_, i) {
        if (i == 0) return _buildResultsSummary();
        return _buildResultBlock(_results[i - 1]);
      },
    );
  }

  /// Counts Added / Already saved / Not found across all results and shows
  /// a compact summary banner at the top of the list.
  Widget _buildResultsSummary() {
    int added = 0, duplicate = 0, notFound = 0;
    for (final r in _results) {
      if (!r.found) {
        notFound++;
      } else {
        for (final e in r.entries) {
          final state = _cardStates[_key(e)] ?? _CardState.idle;
          if (state == _CardState.added) added++;
          if (state == _CardState.duplicate) duplicate++;
        }
      }
    }

    // Only show once at least one final state has been set
    if (added == 0 && duplicate == 0 && notFound == 0) {
      return const SizedBox.shrink();
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Card(
        color: AppColors.background,
        elevation: 0,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: BorderSide(color: Colors.grey.shade200)),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              if (added > 0)
                _SummaryChip(
                    label: 'Added', count: added, color: Colors.green[700]!),
              if (duplicate > 0)
                _SummaryChip(
                    label: 'Already saved',
                    count: duplicate,
                    color: AppColors.primaryLight),
              if (notFound > 0)
                _SummaryChip(
                    label: 'Not found', count: notFound, color: Colors.grey),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildResultBlock(_LookupResult result) {
    if (!result.found) {
      return Card(
        margin: const EdgeInsets.only(bottom: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              const Icon(Icons.search_off, color: Colors.grey),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  '”${result.rawWord}” — not found in WordNet',
                  style: const TextStyle(color: Colors.grey),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Column(
      children: result.entries
          .map((e) => _EntryCard(
                entry: e,
                cardState: _cardStates[_key(e)] ?? _CardState.idle,
                onAdd: () => _addEntry(e),
              ))
          .toList(),
    );
  }
}

// ---------------------------------------------------------------------------
// Entry card â€” one per WordNetEntry (word + part-of-speech)
// ---------------------------------------------------------------------------

class _EntryCard extends StatefulWidget {
  final WordNetEntry entry;
  final _CardState cardState;
  final VoidCallback onAdd;

  const _EntryCard({
    required this.entry,
    required this.cardState,
    required this.onAdd,
  });

  @override
  State<_EntryCard> createState() => _EntryCardState();
}

class _EntryCardState extends State<_EntryCard> {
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
            // Header row: word + POS badge + Add button
            Row(
              children: [
                Expanded(
                  child: Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    children: [
                      Text(
                        entry.word,
                        style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                            color: AppColors.primary),
                      ),
                      _PosBadge(entry.partOfSpeech),
                    ],
                  ),
                ),
                _AddButton(
                  state: widget.cardState,
                  onAdd: widget.onAdd,
                ),
              ],
            ),
            const Divider(height: 20),

            // Senses
            ...senses.map((s) => _SenseBlock(sense: s)),

            // Show more toggle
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
// Add button â€” changes appearance based on card state
// ---------------------------------------------------------------------------

class _AddButton extends StatelessWidget {
  final _CardState state;
  final VoidCallback onAdd;
  const _AddButton({required this.state, required this.onAdd});

  @override
  Widget build(BuildContext context) {
    switch (state) {
      case _CardState.loading:
        return const SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(strokeWidth: 2));

      case _CardState.added:
        return Chip(
          avatar: const Icon(Icons.check, size: 14, color: Colors.white),
          label: const Text('Added',
              style: TextStyle(color: Colors.white, fontSize: 12)),
          backgroundColor: Colors.green[700],
          side: BorderSide.none,
          visualDensity: VisualDensity.compact,
        );

      case _CardState.duplicate:
        return const Chip(
          avatar: Icon(Icons.bookmark, size: 14, color: Colors.white),
          label: Text('Saved',
              style: TextStyle(color: Colors.white, fontSize: 12)),
          backgroundColor: AppColors.primaryLight,
          side: BorderSide.none,
          visualDensity: VisualDensity.compact,
        );

      case _CardState.error:
        return const Chip(
          label: Text('Error',
              style: TextStyle(color: Colors.white, fontSize: 12)),
          backgroundColor: Colors.red,
          side: BorderSide.none,
          visualDensity: VisualDensity.compact,
        );

      case _CardState.idle:
        return ElevatedButton.icon(
          onPressed: onAdd,
          icon: const Icon(Icons.add, size: 16),
          label: const Text('Add', style: TextStyle(fontSize: 13)),
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.primary,
            foregroundColor: Colors.white,
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          ),
        );
    }
  }
}

// ---------------------------------------------------------------------------
// Shared display widgets (reused in Word Detail too)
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
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${sense.senseNumber}. ',
                  style: const TextStyle(
                      fontWeight: FontWeight.bold, color: Colors.grey)),
              Expanded(
                child: Text(sense.definition,
                    style: const TextStyle(fontSize: 14)),
              ),
            ],
          ),
          if (sense.examples.isNotEmpty) ...[
            const SizedBox(height: 4),
            ...sense.examples.map(
              (ex) => Padding(
                padding: const EdgeInsets.only(left: 16, bottom: 2),
                child: Text('"$ex"',
                    style: const TextStyle(
                        fontStyle: FontStyle.italic,
                        color: Colors.black54,
                        fontSize: 12)),
              ),
            ),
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
  const _ChipRow(
      {required this.label,
      required this.items,
      required this.textColor,
      required this.bgColor});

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

/// Small count chip used in the results summary banner.
class _SummaryChip extends StatelessWidget {
  final String label;
  final int count;
  final Color color;
  const _SummaryChip(
      {required this.label, required this.count, required this.color});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 28,
          height: 28,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.15),
            shape: BoxShape.circle,
          ),
          child: Text(count.toString(),
              style: TextStyle(
                  fontSize: 13, fontWeight: FontWeight.bold, color: color)),
        ),
        const SizedBox(width: 6),
        Text(label,
            style: TextStyle(
                fontSize: 12, color: color, fontWeight: FontWeight.w500)),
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
      child: Text(
        pos,
        style:
            TextStyle(fontSize: 11, color: color, fontWeight: FontWeight.w600),
      ),
    );
  }
}
