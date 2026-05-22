import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/constants/app_colors.dart';
import '../../core/constants/review_mode.dart';
import '../../data/models/user_word.dart';
import '../../providers/user_word_provider.dart';
import '../review/review_screen.dart';
import '../spoken_review/spoken_review_screen.dart';
import '../word_challenge/word_challenge_screen.dart';

class HomeScreen extends StatelessWidget {
  /// Called when the user taps "Add Words" — switches to the Add Words tab.
  final VoidCallback? onGoToAddWords;

  /// Called when the user taps "View Word List" — switches to My Words tab.
  final VoidCallback? onGoToWordList;

  const HomeScreen({
    super.key,
    this.onGoToAddWords,
    this.onGoToWordList,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('GRE LexiCoach'),
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
      ),
      body: Consumer<UserWordProvider>(
        builder: (context, provider, _) {
          if (provider.loading) {
            return const Center(child: CircularProgressIndicator());
          }
          return _HomeBody(
            provider: provider,
            onGoToAddWords: onGoToAddWords,
            onGoToWordList: onGoToWordList,
          );
        },
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Body — separated so it can rebuild independently of the Consumer wrapper
// ---------------------------------------------------------------------------

class _HomeBody extends StatelessWidget {
  final UserWordProvider provider;
  final VoidCallback? onGoToAddWords;
  final VoidCallback? onGoToWordList;

  const _HomeBody({
    required this.provider,
    this.onGoToAddWords,
    this.onGoToWordList,
  });

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildWelcomeBanner(context),
          const SizedBox(height: 20),
          _buildStatsGrid(),
          const SizedBox(height: 20),
          _buildActionButtons(context),
          const SizedBox(height: 20),
          _buildStatusBreakdown(),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Welcome banner
  // ---------------------------------------------------------------------------

  Widget _buildWelcomeBanner(BuildContext context) {
    final due = provider.dueTodayCount;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [AppColors.primary, AppColors.primaryLight],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Welcome back!',
              style: TextStyle(color: Colors.white70, fontSize: 14)),
          const SizedBox(height: 6),
          Text(
            due == 0
                ? 'All caught up! \u{1F389}'
                : '$due word${due == 1 ? '' : 's'} due for review today',
            style: const TextStyle(
                color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Stats grid: Total, Due Today, New, Weak, Mastered
  // ---------------------------------------------------------------------------

  Widget _buildStatsGrid() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Overview',
            style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: AppColors.primary)),
        const SizedBox(height: 12),
        // Row 1: Due Today + Total Words
        Row(
          children: [
            Expanded(
              child: _StatCard(
                label: 'Due Today',
                value: provider.dueTodayCount.toString(),
                icon: Icons.today,
                color: const Color(0xFFE65100),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _StatCard(
                label: 'Total Words',
                value: provider.totalCount.toString(),
                icon: Icons.library_books,
                color: AppColors.primary,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        // Row 2: Weak/Learning + Mastered
        Row(
          children: [
            Expanded(
              child: _StatCard(
                label: 'Weak / Learning',
                value: provider.weakAndLearningCount.toString(),
                icon: Icons.warning_amber,
                color: AppColors.statusWeak,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _StatCard(
                label: 'Mastered',
                value: provider.masteredCount.toString(),
                icon: Icons.military_tech,
                color: AppColors.statusMastered,
              ),
            ),
          ],
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Action buttons
  // ---------------------------------------------------------------------------

  Widget _buildActionButtons(BuildContext context) {
    final dueWords = provider.getDueWords();
    final weakWords = provider.getWeakWords();
    final hasWords = provider.totalCount > 0;
    final dueLabel = dueWords.isEmpty
        ? 'No words due today'
        : '${dueWords.length} word${dueWords.length == 1 ? '' : 's'} due';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Quick Actions',
            style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: AppColors.primary)),
        const SizedBox(height: 12),

        // ── Flashcard review ───────────────────────────────────────────────
        _ActionButton(
          label: 'Start Flashcard Review',
          subtitle: dueLabel,
          icon: Icons.style,
          color: AppColors.primary,
          enabled: dueWords.isNotEmpty,
          onTap: () =>
              _startFlashcardReview(context, dueWords, 'Today\'s Review'),
        ),
        const SizedBox(height: 8),

        // ── Voice review buttons (side by side) ───────────────────────────
        Row(
          children: [
            Expanded(
              child: _ActionButton(
                label: 'Speak Meaning',
                subtitle: dueWords.isEmpty ? 'No words due' : dueLabel,
                icon: Icons.record_voice_over,
                color: const Color(0xFF7B1FA2), // deep purple
                enabled: dueWords.isNotEmpty,
                onTap: () => _startSpokenReview(
                    context, dueWords, ReviewMode.spokenMeaning),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _ActionButton(
                label: 'Speak Sentence',
                subtitle: dueWords.isEmpty ? 'No words due' : dueLabel,
                icon: Icons.chat_bubble_outline,
                color: const Color(0xFF00796B), // teal
                enabled: dueWords.isNotEmpty,
                onTap: () => _startSpokenReview(
                    context, dueWords, ReviewMode.spokenSentence),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),

        // ── Weak words review ──────────────────────────────────────────────
        _ActionButton(
          label: 'Review Weak Words',
          subtitle: weakWords.isEmpty
              ? 'No weak words'
              : '${weakWords.length} word${weakWords.length == 1 ? '' : 's'} to strengthen',
          icon: Icons.fitness_center,
          color: AppColors.statusWeak,
          enabled: weakWords.isNotEmpty,
          onTap: () =>
              _startFlashcardReview(context, weakWords, 'Weak Words Review'),
        ),
        const SizedBox(height: 8),

        // ── Word Challenge ─────────────────────────────────────────────────
        _ActionButton(
          label: 'Word Challenge',
          subtitle: 'Explore random GRE words from the dictionary',
          icon: Icons.explore,
          color: const Color(0xFF00695C),
          enabled: true,
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => const WordChallengeScreen(),
            ),
          ),
        ),
        const SizedBox(height: 12),

        // ── Navigation buttons (side by side) ─────────────────────────────
        Row(
          children: [
            Expanded(
              child: _ActionButton(
                label: 'Add Words',
                subtitle: 'Look up & save',
                icon: Icons.add_circle_outline,
                color: Colors.teal[700]!,
                enabled: true,
                onTap: onGoToAddWords ?? () {},
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _ActionButton(
                label: 'Word List',
                subtitle:
                    hasWords ? '${provider.totalCount} saved' : 'No words yet',
                icon: Icons.list_alt,
                color: AppColors.primaryLight,
                enabled: true,
                onTap: onGoToWordList ?? () {},
              ),
            ),
          ],
        ),
      ],
    );
  }

  void _startFlashcardReview(
      BuildContext context, List<UserWord> words, String title) {
    if (words.isEmpty) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ReviewScreen(words: words, title: title),
      ),
    );
  }

  void _startSpokenReview(
      BuildContext context, List<UserWord> words, ReviewMode mode) {
    if (words.isEmpty) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => SpokenReviewScreen(
          words: words,
          mode: mode,
          title: mode.label,
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Status breakdown bar chart
  // ---------------------------------------------------------------------------

  Widget _buildStatusBreakdown() {
    if (provider.totalCount == 0) return const SizedBox.shrink();

    final statuses = [
      ('New', provider.newCount, AppColors.statusNew),
      ('Learning', provider.learningCount, AppColors.statusLearning),
      ('Weak', provider.weakCount, AppColors.statusWeak),
      ('Familiar', provider.familiarCount, AppColors.statusFamiliar),
      ('Strong', provider.strongCount, AppColors.statusStrong),
      ('Mastered', provider.masteredCount, AppColors.statusMastered),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('By Status',
            style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: AppColors.primary)),
        const SizedBox(height: 12),
        Card(
          elevation: 1,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
            child: Column(
              children: statuses.map((s) {
                final (label, count, color) = s;
                if (count == 0) return const SizedBox.shrink();
                final pct = count / provider.totalCount;
                return Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 72,
                        child: Text(label,
                            style: TextStyle(fontSize: 13, color: color)),
                      ),
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: pct,
                            minHeight: 8,
                            backgroundColor: color.withValues(alpha: 0.15),
                            valueColor: AlwaysStoppedAnimation<Color>(color),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      SizedBox(
                        width: 28,
                        child: Text(
                          count.toString(),
                          textAlign: TextAlign.right,
                          style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: color),
                        ),
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Stat card — compact number + icon + label
// ---------------------------------------------------------------------------

class _StatCard extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  final Color color;

  const _StatCard({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 1,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(icon, color: color, size: 20),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(value,
                      style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                          color: color)),
                  Text(label,
                      style: const TextStyle(fontSize: 11, color: Colors.grey)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Action button — tappable card with label, subtitle, icon
// ---------------------------------------------------------------------------

class _ActionButton extends StatelessWidget {
  final String label;
  final String subtitle;
  final IconData icon;
  final Color color;
  final bool enabled;
  final VoidCallback onTap;

  const _ActionButton({
    required this.label,
    required this.subtitle,
    required this.icon,
    required this.color,
    required this.enabled,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final effectiveColor = enabled ? color : Colors.grey;
    return Card(
      elevation: enabled ? 2 : 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: InkWell(
        onTap: enabled ? onTap : null,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: effectiveColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(icon, color: effectiveColor, size: 22),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label,
                        style: TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 14,
                            color: enabled ? Colors.black87 : Colors.grey)),
                    const SizedBox(height: 2),
                    Text(subtitle,
                        style: TextStyle(
                            fontSize: 12,
                            color:
                                enabled ? effectiveColor : Colors.grey[400])),
                  ],
                ),
              ),
              Icon(Icons.chevron_right,
                  color: enabled ? effectiveColor : Colors.grey[300], size: 20),
            ],
          ),
        ),
      ),
    );
  }
}
