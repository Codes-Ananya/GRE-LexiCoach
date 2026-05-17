import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/constants/app_colors.dart';
import '../../data/models/user_word.dart';
import '../../providers/user_word_provider.dart';
import '../word_detail/word_detail_screen.dart';

class WordListScreen extends StatefulWidget {
  const WordListScreen({super.key});

  @override
  State<WordListScreen> createState() => _WordListScreenState();
}

class _WordListScreenState extends State<WordListScreen> {
  String _searchQuery = '';
  String _filterStatus = 'All';
  String _sortBy = 'recent'; // 'recent' | 'alpha' | 'due'
  final _searchController = TextEditingController();

  static const _statuses = [
    'All',
    'Due Today',
    'New',
    'Learning',
    'Weak',
    'Familiar',
    'Strong',
    'Mastered'
  ];

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<UserWord> _filtered(List<UserWord> all) {
    final filtered = all.where((w) {
      final matchesSearch = _searchQuery.isEmpty ||
          w.word.toLowerCase().contains(_searchQuery.toLowerCase());
      final matchesStatus = _filterStatus == 'All' ||
          (_filterStatus == 'Due Today' && w.isDueNow) ||
          w.status == _filterStatus;
      return matchesSearch && matchesStatus;
    }).toList();

    // Apply sort
    switch (_sortBy) {
      case 'alpha':
        filtered.sort((a, b) => a.word.compareTo(b.word));
      case 'due':
        filtered.sort((a, b) => a.nextReviewAt.compareTo(b.nextReviewAt));
      case 'recent':
      default:
        filtered.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    }
    return filtered;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('My Words'),
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        actions: [
          PopupMenuButton<String>(
            icon: const Icon(Icons.sort, color: Colors.white),
            tooltip: 'Sort',
            onSelected: (v) => setState(() => _sortBy = v),
            itemBuilder: (_) => [
              PopupMenuItem(
                value: 'recent',
                child: Row(children: [
                  Icon(Icons.access_time,
                      size: 18,
                      color: _sortBy == 'recent'
                          ? AppColors.primary
                          : Colors.grey),
                  const SizedBox(width: 10),
                  Text('Recently Added',
                      style: TextStyle(
                          color: _sortBy == 'recent' ? AppColors.primary : null,
                          fontWeight:
                              _sortBy == 'recent' ? FontWeight.bold : null)),
                ]),
              ),
              PopupMenuItem(
                value: 'alpha',
                child: Row(children: [
                  Icon(Icons.sort_by_alpha,
                      size: 18,
                      color:
                          _sortBy == 'alpha' ? AppColors.primary : Colors.grey),
                  const SizedBox(width: 10),
                  Text('Alphabetical',
                      style: TextStyle(
                          color: _sortBy == 'alpha' ? AppColors.primary : null,
                          fontWeight:
                              _sortBy == 'alpha' ? FontWeight.bold : null)),
                ]),
              ),
              PopupMenuItem(
                value: 'due',
                child: Row(children: [
                  Icon(Icons.calendar_today,
                      size: 18,
                      color:
                          _sortBy == 'due' ? AppColors.primary : Colors.grey),
                  const SizedBox(width: 10),
                  Text('Due Date',
                      style: TextStyle(
                          color: _sortBy == 'due' ? AppColors.primary : null,
                          fontWeight:
                              _sortBy == 'due' ? FontWeight.bold : null)),
                ]),
              ),
            ],
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(56),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: TextField(
              controller: _searchController,
              onChanged: (v) => setState(() => _searchQuery = v),
              decoration: InputDecoration(
                hintText: 'Search words…',
                prefixIcon: const Icon(Icons.search, size: 20),
                suffixIcon: _searchQuery.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear, size: 18),
                        onPressed: () {
                          _searchController.clear();
                          setState(() => _searchQuery = '');
                        })
                    : null,
                filled: true,
                fillColor: Colors.white,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: BorderSide.none,
                ),
                contentPadding: const EdgeInsets.symmetric(vertical: 0),
                isDense: true,
              ),
            ),
          ),
        ),
      ),
      body: Consumer<UserWordProvider>(
        builder: (context, provider, _) {
          if (provider.loading) {
            return const Center(child: CircularProgressIndicator());
          }

          final filtered = _filtered(provider.words);

          return Column(
            children: [
              _buildFilterChips(provider.words),
              Expanded(
                child: filtered.isEmpty
                    ? _buildEmpty(provider.words.isEmpty)
                    : ListView.builder(
                        itemCount: filtered.length,
                        itemBuilder: (_, i) => _WordTile(word: filtered[i]),
                      ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildFilterChips(List<UserWord> all) {
    return Container(
      height: 46,
      color: Colors.white,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        itemCount: _statuses.length,
        itemBuilder: (_, i) {
          final s = _statuses[i];
          final selected = _filterStatus == s;
          final color = s == 'All' ? AppColors.primary : AppColors.forStatus(s);
          return Padding(
            padding: const EdgeInsets.only(right: 6),
            child: FilterChip(
              label: Text(s, style: const TextStyle(fontSize: 12)),
              selected: selected,
              onSelected: (_) => setState(() => _filterStatus = s),
              selectedColor: color.withValues(alpha: 0.2),
              checkmarkColor: color,
              side: BorderSide(color: selected ? color : Colors.grey.shade300),
              labelStyle: TextStyle(color: selected ? color : Colors.black54),
              visualDensity: VisualDensity.compact,
            ),
          );
        },
      ),
    );
  }

  Widget _buildEmpty(bool noWordsAtAll) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              noWordsAtAll ? Icons.library_books_outlined : Icons.search_off,
              size: 56,
              color: Colors.grey.shade400,
            ),
            const SizedBox(height: 16),
            Text(
              noWordsAtAll
                  ? 'No words saved yet.\nGo to Add Words to get started.'
                  : 'No words match your filter.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.grey.shade500, fontSize: 15),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Word tile
// ---------------------------------------------------------------------------

class _WordTile extends StatelessWidget {
  final UserWord word;
  const _WordTile({required this.word});

  @override
  Widget build(BuildContext context) {
    final statusColor = AppColors.forStatus(word.status);
    final posColor = AppColors.forPos(word.selectedPartOfSpeech ?? '');

    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      title: Row(
        children: [
          Text(
            word.word,
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16),
          ),
          const SizedBox(width: 8),
          if (word.selectedPartOfSpeech != null)
            _Badge(
              label: word.selectedPartOfSpeech!,
              color: posColor,
            ),
        ],
      ),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Row(
          children: [
            _Badge(label: word.status, color: statusColor),
            const SizedBox(width: 8),
            Text(
              word.nextReviewLabel,
              style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
            ),
          ],
        ),
      ),
      trailing: const Icon(Icons.chevron_right, color: Colors.grey),
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => WordDetailScreen(userWord: word),
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  final String label;
  final Color color;
  const _Badge({required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Text(
        label,
        style:
            TextStyle(fontSize: 11, color: color, fontWeight: FontWeight.w600),
      ),
    );
  }
}
