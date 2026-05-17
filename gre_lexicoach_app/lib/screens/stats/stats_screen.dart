import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/constants/app_colors.dart';
import '../../data/repositories/review_history_repository.dart';
import '../../providers/user_word_provider.dart';

// ---------------------------------------------------------------------------
// Data class that bundles the async review stats into one Future.
// ---------------------------------------------------------------------------

class _ReviewStats {
  final int totalReviews;
  final int correctReviews; // Good + Easy
  final int wrongReviews; // Again + Hard
  final int spokenReviews; // spoken_meaning + spoken_sentence
  final int aiCheckedReviews; // spoken reviews with AI feedback

  const _ReviewStats({
    required this.totalReviews,
    required this.correctReviews,
    required this.wrongReviews,
    required this.spokenReviews,
    required this.aiCheckedReviews,
  });

  /// Accuracy as a 0–100 percentage, or null if there are no reviews yet.
  double? get accuracyPercent =>
      totalReviews == 0 ? null : correctReviews / totalReviews * 100;
}

// ---------------------------------------------------------------------------
// StatsScreen
// ---------------------------------------------------------------------------

class StatsScreen extends StatelessWidget {
  const StatsScreen({super.key});

  Future<_ReviewStats> _loadReviewStats() async {
    final repo = ReviewHistoryRepository();
    final results = await Future.wait([
      repo.getResultCounts(),
      repo.getSpokenReviewsCount(),
      repo.getAiCheckedCount(),
    ]);

    final counts = results[0] as Map<String, int>;
    final spokenCount = results[1] as int;
    final aiCount = results[2] as int;

    final correct = (counts['Good'] ?? 0) + (counts['Easy'] ?? 0);
    final wrong = (counts['Again'] ?? 0) + (counts['Hard'] ?? 0);
    final total = correct + wrong;

    return _ReviewStats(
      totalReviews: total,
      correctReviews: correct,
      wrongReviews: wrong,
      spokenReviews: spokenCount,
      aiCheckedReviews: aiCount,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Statistics'),
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
      ),
      body: Consumer<UserWordProvider>(
        builder: (context, provider, _) {
          if (provider.loading) {
            return const Center(child: CircularProgressIndicator());
          }
          return FutureBuilder<_ReviewStats>(
            future: _loadReviewStats(),
            builder: (context, snapshot) {
              final reviewStats = snapshot.data;
              return _StatsBody(
                provider: provider,
                reviewStats: reviewStats,
                reviewStatsLoading:
                    snapshot.connectionState == ConnectionState.waiting,
              );
            },
          );
        },
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Body
// ---------------------------------------------------------------------------

class _StatsBody extends StatelessWidget {
  final UserWordProvider provider;
  final _ReviewStats? reviewStats;
  final bool reviewStatsLoading;

  const _StatsBody({
    required this.provider,
    required this.reviewStats,
    required this.reviewStatsLoading,
  });

  @override
  Widget build(BuildContext context) {
    if (provider.totalCount == 0) {
      return _buildEmpty();
    }
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildOverviewSection(),
          const SizedBox(height: 24),
          _buildStatusSection(),
          const SizedBox(height: 24),
          _buildReviewSection(),
          const SizedBox(height: 24),
          _buildVoiceAiSection(),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Empty state
  // ---------------------------------------------------------------------------

  Widget _buildEmpty() {
    return const Center(
      child: Padding(
        padding: EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.bar_chart, size: 64, color: Colors.grey),
            SizedBox(height: 16),
            Text(
              'No stats yet',
              style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: Colors.grey),
            ),
            SizedBox(height: 8),
            Text(
              'Add some words and start reviewing\nto see your progress here.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.grey),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Overview section: total, due today, mastered %
  // ---------------------------------------------------------------------------

  Widget _buildOverviewSection() {
    final mastered = provider.masteredCount;
    final total = provider.totalCount;
    final masteredPct = total == 0 ? 0.0 : mastered / total;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionTitle('Your Progress'),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _BigStatCard(
                label: 'Total Words',
                value: total.toString(),
                icon: Icons.library_books,
                color: AppColors.primary,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _BigStatCard(
                label: 'Due Today',
                value: provider.dueTodayCount.toString(),
                icon: Icons.today,
                color: const Color(0xFFE65100),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        // Mastered progress bar
        Card(
          elevation: 1,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Mastered',
                        style: TextStyle(
                            fontWeight: FontWeight.w600,
                            color: AppColors.statusMastered)),
                    Text(
                      '$mastered / $total words'
                      ' (${(masteredPct * 100).toStringAsFixed(0)}%)',
                      style: const TextStyle(fontSize: 13, color: Colors.grey),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: masteredPct,
                    minHeight: 10,
                    backgroundColor:
                        AppColors.statusMastered.withValues(alpha: 0.15),
                    valueColor: const AlwaysStoppedAnimation<Color>(
                        AppColors.statusMastered),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Status breakdown section
  // ---------------------------------------------------------------------------

  Widget _buildStatusSection() {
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
        _sectionTitle('By Status'),
        const SizedBox(height: 12),
        Card(
          elevation: 1,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
            child: Column(
              children: statuses.map((s) {
                final (label, count, color) = s;
                final pct = provider.totalCount == 0
                    ? 0.0
                    : count / provider.totalCount;
                return Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 72,
                        child: Text(label,
                            style: TextStyle(
                                fontSize: 13,
                                color: color,
                                fontWeight: FontWeight.w500)),
                      ),
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: pct,
                            minHeight: 10,
                            backgroundColor: color.withValues(alpha: 0.12),
                            valueColor: AlwaysStoppedAnimation<Color>(color),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      SizedBox(
                        width: 32,
                        child: Text(
                          count.toString(),
                          textAlign: TextAlign.right,
                          style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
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

  // ---------------------------------------------------------------------------
  // Review activity section
  // ---------------------------------------------------------------------------

  Widget _buildReviewSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionTitle('Review Activity'),
        const SizedBox(height: 12),
        Card(
          elevation: 1,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: reviewStatsLoading
                ? const Center(
                    child: Padding(
                    padding: EdgeInsets.all(16),
                    child: CircularProgressIndicator(),
                  ))
                : _buildReviewStatsContent(),
          ),
        ),
      ],
    );
  }

  Widget _buildReviewStatsContent() {
    final stats = reviewStats;
    if (stats == null || stats.totalReviews == 0) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(8),
          child: Text(
            'No reviews yet.\nStart reviewing to see your accuracy.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.grey, fontSize: 14),
          ),
        ),
      );
    }

    final accuracy = stats.accuracyPercent;
    final accuracyStr =
        accuracy == null ? '—' : '${accuracy.toStringAsFixed(0)}%';

    return Column(
      children: [
        _ReviewStatRow(
          label: 'Total Reviews',
          value: stats.totalReviews.toString(),
          icon: Icons.replay,
          color: AppColors.primary,
        ),
        const Divider(height: 16),
        _ReviewStatRow(
          label: 'Correct  (Good + Easy)',
          value: stats.correctReviews.toString(),
          icon: Icons.check_circle_outline,
          color: Colors.green[600]!,
        ),
        const SizedBox(height: 8),
        _ReviewStatRow(
          label: 'Wrong  (Again + Hard)',
          value: stats.wrongReviews.toString(),
          icon: Icons.cancel_outlined,
          color: Colors.red[400]!,
        ),
        const Divider(height: 16),
        // Accuracy highlight
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: _accuracyColor(accuracy).withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
                color: _accuracyColor(accuracy).withValues(alpha: 0.3)),
          ),
          child: Row(
            children: [
              Icon(Icons.auto_graph, color: _accuracyColor(accuracy), size: 22),
              const SizedBox(width: 12),
              const Text('Accuracy',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
              const Spacer(),
              Text(
                accuracyStr,
                style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                    color: _accuracyColor(accuracy)),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Voice & AI section
  // ---------------------------------------------------------------------------

  Widget _buildVoiceAiSection() {
    final stats = reviewStats;
    final loading = reviewStatsLoading;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionTitle('Voice & AI'),
        const SizedBox(height: 12),
        Card(
          elevation: 1,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: loading
                ? const Center(
                    child: Padding(
                    padding: EdgeInsets.all(16),
                    child: CircularProgressIndicator(),
                  ))
                : (stats == null
                    ? const SizedBox.shrink()
                    : Column(
                        children: [
                          _ReviewStatRow(
                            label: 'Voice Reviews',
                            value: stats.spokenReviews.toString(),
                            icon: Icons.mic,
                            color: Colors.teal[600]!,
                          ),
                          const SizedBox(height: 8),
                          _ReviewStatRow(
                            label: 'AI Checked',
                            value: stats.aiCheckedReviews.toString(),
                            icon: Icons.auto_awesome,
                            color: Colors.deepPurple[600]!,
                          ),
                          if (stats.spokenReviews > 0) ...[
                            const SizedBox(height: 12),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(4),
                              child: LinearProgressIndicator(
                                value: stats.spokenReviews == 0
                                    ? 0
                                    : stats.aiCheckedReviews /
                                        stats.spokenReviews,
                                minHeight: 8,
                                backgroundColor:
                                    Colors.deepPurple.withValues(alpha: 0.12),
                                valueColor: AlwaysStoppedAnimation<Color>(
                                    Colors.deepPurple[600]!),
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              stats.spokenReviews == 0
                                  ? ''
                                  : '${(stats.aiCheckedReviews / stats.spokenReviews * 100).toStringAsFixed(0)}% of voice reviews checked by AI',
                              style: const TextStyle(
                                  fontSize: 12, color: Colors.grey),
                            ),
                          ] else
                            const Padding(
                              padding: EdgeInsets.only(top: 8),
                              child: Text(
                                'No voice reviews yet.\nTap "Speak Meaning" or "Speak Sentence" on the Home screen to start.',
                                textAlign: TextAlign.center,
                                style:
                                    TextStyle(color: Colors.grey, fontSize: 13),
                              ),
                            ),
                        ],
                      )),
          ),
        ),
      ],
    );
  }

  Color _accuracyColor(double? pct) {
    if (pct == null) return Colors.grey;
    if (pct >= 70) return Colors.green[600]!;
    if (pct >= 40) return Colors.orange[600]!;
    return Colors.red[400]!;
  }

  Widget _sectionTitle(String title) => Text(
        title,
        style: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.bold,
            color: AppColors.primary),
      );
}

// ---------------------------------------------------------------------------
// Small widgets
// ---------------------------------------------------------------------------

class _BigStatCard extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  final Color color;

  const _BigStatCard({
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
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: color, size: 22),
            ),
            const SizedBox(width: 12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(value,
                    style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                        color: color)),
                Text(label,
                    style: const TextStyle(fontSize: 12, color: Colors.grey)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ReviewStatRow extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  final Color color;

  const _ReviewStatRow({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, color: color, size: 18),
        const SizedBox(width: 10),
        Expanded(
          child: Text(label,
              style: const TextStyle(fontSize: 14, color: Colors.black87)),
        ),
        Text(value,
            style: TextStyle(
                fontSize: 16, fontWeight: FontWeight.bold, color: color)),
      ],
    );
  }
}
