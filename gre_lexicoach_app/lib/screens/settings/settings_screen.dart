import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../../core/constants/ai_constants.dart';
import '../../core/constants/app_colors.dart';
import '../../core/services/gemini_validation_service.dart';
import '../../core/services/settings_storage_service.dart';
import '../../data/database/wordnet_database.dart';
import '../../data/repositories/wordnet_repository.dart';
import '../../providers/user_word_provider.dart';

// ---------------------------------------------------------------------------
// Data classes for async-loaded settings info
// ---------------------------------------------------------------------------

/// Holds microphone permission + STT availability status.
class _VoiceInfo {
  final bool micPermissionGranted;
  final bool sttAvailable;

  const _VoiceInfo({
    required this.micPermissionGranted,
    required this.sttAvailable,
  });
}

class _DbInfo {
  final bool wordNetAvailable;
  final String wordNetPath;
  final int wordNetWordCount;
  final bool userDbAvailable;

  const _DbInfo({
    required this.wordNetAvailable,
    required this.wordNetPath,
    required this.wordNetWordCount,
    required this.userDbAvailable,
  });
}

// ---------------------------------------------------------------------------
// SettingsScreen
// ---------------------------------------------------------------------------

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _exporting = false;

  // Nullable so it is initialized lazily on first use.
  // Using `late` caused a LateInitializationError on hot reload because
  // hot reload preserves the existing State object and does NOT re-call
  // initState() — so the `late` field was never assigned.
  // The ??= pattern below initializes it on the first build() instead.
  Future<_VoiceInfo>? _voiceInfoFuture;

  // ---------------------------------------------------------------------------
  // Async data loaders
  // ---------------------------------------------------------------------------

  /// Check microphone permission status and whether STT is available.
  /// Does NOT request any permission — read-only check.
  Future<_VoiceInfo> _loadVoiceInfo() async {
    try {
      final micStatus = await Permission.microphone.status;
      final speech = SpeechToText();
      // Use a quick availability check without triggering the permission dialog.
      final sttAvailable = await speech.initialize(
        onError: (_) {},
        onStatus: (_) {},
      );
      return _VoiceInfo(
        micPermissionGranted: micStatus.isGranted,
        sttAvailable: sttAvailable,
      );
    } catch (_) {
      return const _VoiceInfo(micPermissionGranted: false, sttAvailable: false);
    }
  }

  Future<_DbInfo> _loadDbInfo() async {
    final dir = await getApplicationDocumentsDirectory();
    final wordNetPath = p.join(dir.path, 'wordnet_app.db');
    final wordNetAvailable = File(wordNetPath).existsSync();

    int wordNetCount = 0;
    bool userDbAvailable = false;

    if (wordNetAvailable) {
      try {
        wordNetCount = await WordNetRepository().getTotalWordCount();
        userDbAvailable = true; // If WordNet opened, user DB is also fine
      } catch (_) {
        userDbAvailable = false;
      }
    }

    // Check user DB separately in case WordNet had an issue
    try {
      await WordNetDatabase.instance.database; // already open, fast
      userDbAvailable = true;
    } catch (_) {
      userDbAvailable = false;
    }

    return _DbInfo(
      wordNetAvailable: wordNetAvailable,
      wordNetPath: wordNetPath,
      wordNetWordCount: wordNetCount,
      userDbAvailable: userDbAvailable,
    );
  }

  // ---------------------------------------------------------------------------
  // JSON export
  // ---------------------------------------------------------------------------

  Future<void> _exportWords() async {
    setState(() => _exporting = true);

    try {
      final provider = context.read<UserWordProvider>();
      final words = provider.words;

      if (words.isEmpty) {
        _showSnack('No words to export.', isError: true);
        return;
      }

      // Build a clean JSON list — only user-facing fields.
      final data = words
          .map((w) => {
                'word': w.word,
                'part_of_speech': w.selectedPartOfSpeech,
                'status': w.status,
                'review_count': w.reviewCount,
                'correct_count': w.correctCount,
                'wrong_count': w.wrongCount,
                'next_review_at': w.nextReviewAt,
                'added_at': w.createdAt,
              })
          .toList();

      final json = const JsonEncoder.withIndent('  ').convert(data);

      final dir = await getApplicationDocumentsDirectory();
      final file = File(p.join(dir.path, 'gre_lexicoach_export.json'));
      await file.writeAsString(json, flush: true);

      if (mounted) {
        _showSnack(
          'Exported ${words.length} words to:\n${file.path}',
        );
      }
    } catch (e) {
      if (mounted) {
        _showSnack('Export failed: $e', isError: true);
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  void _showSnack(String message, {bool isError = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? Colors.red[700] : Colors.green[700],
        duration: const Duration(seconds: 4),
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
        title: const Text('Settings'),
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
      ),
      body: FutureBuilder<_DbInfo>(
        future: _loadDbInfo(),
        builder: (context, snapshot) {
          final dbInfo = snapshot.data;
          final loading = snapshot.connectionState == ConnectionState.waiting;
          return _buildBody(dbInfo, loading);
        },
      ),
    );
  }

  Widget _buildBody(_DbInfo? dbInfo, bool loading) {
    return Consumer<UserWordProvider>(
      builder: (context, provider, _) {
        return ListView(
          children: [
            _buildAboutSection(),
            _buildDatabaseSection(dbInfo, loading, provider.totalCount),
            _buildVoiceSection(),
            const _AiSettingsSection(),
            _buildDataSection(provider.totalCount),
            _buildComingSoonSection(),
          ],
        );
      },
    );
  }

  // ---------------------------------------------------------------------------
  // About section
  // ---------------------------------------------------------------------------

  Widget _buildAboutSection() {
    return const _Section(
      title: 'About',
      children: [
        _SettingsTile(
          icon: Icons.school,
          iconColor: AppColors.primary,
          title: 'App',
          subtitle: 'GRE LexiCoach',
        ),
        _SettingsTile(
          icon: Icons.wifi_off,
          iconColor: Colors.teal,
          title: 'Mode',
          subtitle: 'Local-first — optional AI requires internet',
        ),
        _SettingsTile(
          icon: Icons.info_outline,
          iconColor: Colors.grey,
          title: 'Version',
          subtitle: '1.0.0 (Phase 6)',
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Database section
  // ---------------------------------------------------------------------------

  Widget _buildDatabaseSection(_DbInfo? info, bool loading, int userWordCount) {
    return _Section(
      title: 'Databases',
      children: [
        _SettingsTile(
          icon: Icons.storage,
          iconColor: info?.wordNetAvailable == true
              ? Colors.green[600]!
              : Colors.red[400]!,
          title: 'WordNet DB',
          subtitle: loading
              ? 'Checking…'
              : (info?.wordNetAvailable == true
                  ? 'Available'
                  : 'Not found — restart app'),
          trailing: loading
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2))
              : Icon(
                  info?.wordNetAvailable == true
                      ? Icons.check_circle
                      : Icons.error,
                  color: info?.wordNetAvailable == true
                      ? Colors.green[600]
                      : Colors.red[400],
                  size: 20,
                ),
        ),
        _SettingsTile(
          icon: Icons.library_books,
          iconColor: AppColors.primaryLight,
          title: 'WordNet entries',
          subtitle: loading
              ? 'Loading…'
              : (info == null
                  ? 'Unknown'
                  : '${_formatCount(info.wordNetWordCount)} word forms'),
        ),
        _SettingsTile(
          icon: Icons.person,
          iconColor: info?.userDbAvailable == true
              ? Colors.green[600]!
              : Colors.red[400]!,
          title: 'User DB',
          subtitle: loading
              ? 'Checking…'
              : (info?.userDbAvailable == true ? 'Available' : 'Error'),
          trailing: loading
              ? null
              : Icon(
                  info?.userDbAvailable == true
                      ? Icons.check_circle
                      : Icons.error,
                  color: info?.userDbAvailable == true
                      ? Colors.green[600]
                      : Colors.red[400],
                  size: 20,
                ),
        ),
        _SettingsTile(
          icon: Icons.book,
          iconColor: AppColors.statusStrong,
          title: 'Your words',
          subtitle: '$userWordCount saved',
        ),
        if (info?.wordNetPath != null)
          _SettingsTile(
            icon: Icons.folder_outlined,
            iconColor: Colors.grey,
            title: 'DB path',
            subtitle: info!.wordNetPath,
            subtitleMaxLines: 3,
          ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Voice Review section
  // ---------------------------------------------------------------------------

  Widget _buildVoiceSection() {
    return FutureBuilder<_VoiceInfo>(
      future: _voiceInfoFuture ??= _loadVoiceInfo(),
      builder: (context, snapshot) {
        final info = snapshot.data;
        final loading = snapshot.connectionState == ConnectionState.waiting;

        return _Section(
          title: 'Voice Review',
          children: [
            // Microphone permission status
            _SettingsTile(
              icon: Icons.mic,
              iconColor: info?.micPermissionGranted == true
                  ? Colors.green[600]!
                  : Colors.orange[700]!,
              title: 'Microphone Permission',
              subtitle: loading
                  ? 'Checking…'
                  : (info?.micPermissionGranted == true
                      ? 'Granted'
                      : 'Not granted — tap "Start Speaking" in review to request'),
              trailing: loading
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : Icon(
                      info?.micPermissionGranted == true
                          ? Icons.check_circle
                          : Icons.warning_amber,
                      color: info?.micPermissionGranted == true
                          ? Colors.green[600]
                          : Colors.orange[700],
                      size: 20,
                    ),
            ),

            // STT engine availability
            _SettingsTile(
              icon: Icons.record_voice_over,
              iconColor: info?.sttAvailable == true
                  ? Colors.green[600]!
                  : Colors.orange[700]!,
              title: 'Speech Recognition',
              subtitle: loading
                  ? 'Checking…'
                  : (info?.sttAvailable == true
                      ? 'Available on this device'
                      : 'Not available — manual typing fallback will be used'),
              trailing: loading
                  ? null
                  : Icon(
                      info?.sttAvailable == true
                          ? Icons.check_circle
                          : Icons.warning_amber,
                      color: info?.sttAvailable == true
                          ? Colors.green[600]
                          : Colors.orange[700],
                      size: 20,
                    ),
            ),
          ],
        );
      },
    );
  }

  String _formatCount(int n) {
    if (n >= 1000) {
      return '${(n / 1000).toStringAsFixed(1)}k';
    }
    return n.toString();
  }

  // ---------------------------------------------------------------------------
  // Data section (export)
  // ---------------------------------------------------------------------------

  Widget _buildDataSection(int wordCount) {
    return _Section(
      title: 'Data',
      children: [
        ListTile(
          leading: Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: Colors.blue[50],
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(Icons.download, color: Colors.blue[700], size: 22),
          ),
          title: const Text('Export My Words',
              style: TextStyle(fontWeight: FontWeight.w500)),
          subtitle: Text(
            wordCount == 0
                ? 'Add words first'
                : 'Save $wordCount words as JSON to device',
            style: const TextStyle(fontSize: 13),
          ),
          trailing: _exporting
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.chevron_right, color: Colors.grey),
          onTap: wordCount == 0 ? null : _exportWords,
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Coming soon section
  // ---------------------------------------------------------------------------

  Widget _buildComingSoonSection() {
    return const _Section(
      title: 'Coming Soon',
      children: [
        _SettingsTile(
          icon: Icons.cloud_upload_outlined,
          iconColor: Colors.grey,
          title: 'Backup & Sync',
          subtitle: 'Not enabled in local-only mode',
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// AI Settings Section (StatefulWidget — manages its own form state)
// ---------------------------------------------------------------------------

class _AiSettingsSection extends StatefulWidget {
  const _AiSettingsSection();

  @override
  State<_AiSettingsSection> createState() => _AiSettingsSectionState();
}

class _AiSettingsSectionState extends State<_AiSettingsSection> {
  final _apiKeyController = TextEditingController();
  final _modelController = TextEditingController();
  bool _obscureKey = true;
  bool _loading = true;
  bool _saving = false;
  bool _testing = false;
  bool _aiEnabled = false;
  bool? _lastTestStatus;
  String? _lastTestAt;

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  @override
  void dispose() {
    _apiKeyController.dispose();
    _modelController.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // Data loading
  // ---------------------------------------------------------------------------

  Future<void> _loadSettings() async {
    final data = await SettingsStorageService.instance.loadAll();
    if (!mounted) return;
    setState(() {
      _apiKeyController.text = (data['apiKey'] as String?) ?? '';
      _modelController.text =
          (data['modelName'] as String?) ?? AiConstants.defaultModelName;
      _aiEnabled = (data['aiEnabled'] as bool?) ?? false;
      _lastTestStatus = data['testStatus'] as bool?;
      _lastTestAt = data['testAt'] as String?;
      _loading = false;
    });
  }

  // ---------------------------------------------------------------------------
  // Actions
  // ---------------------------------------------------------------------------

  Future<void> _saveSettings() async {
    setState(() => _saving = true);
    final key = _apiKeyController.text.trim();
    final model = _modelController.text.trim();

    if (key.isNotEmpty) {
      await SettingsStorageService.instance.saveApiKey(key);
    }
    await SettingsStorageService.instance.saveModelName(
      model.isEmpty ? AiConstants.defaultModelName : model,
    );

    if (!mounted) return;
    setState(() => _saving = false);
    _showSnack('Settings saved.', isSuccess: true);
  }

  Future<void> _clearApiKey() async {
    await SettingsStorageService.instance.clearApiKey();
    if (!mounted) return;
    setState(() {
      _apiKeyController.clear();
      _aiEnabled = false;
      _lastTestStatus = null;
      _lastTestAt = null;
    });
    _showSnack('API key cleared. AI validation disabled.');
  }

  Future<void> _testConnection() async {
    final key = _apiKeyController.text.trim();
    if (key.isEmpty) {
      _showSnack('Enter an API key first.', isWarning: true);
      return;
    }
    final model = _modelController.text.trim();
    setState(() => _testing = true);

    final result = await GeminiValidationService.testConnection(
      key,
      model.isEmpty ? AiConstants.defaultModelName : model,
    );

    await SettingsStorageService.instance.saveTestResult(
        success: result.success);
    if (!mounted) return;
    setState(() {
      _testing = false;
      _lastTestStatus = result.success;
      _lastTestAt = DateTime.now().toIso8601String();
    });

    if (result.success) {
      _showSnack('Connection successful! API key is valid.', isSuccess: true);
    } else {
      _showSnack(result.reason ?? 'Connection failed.', isError: true);
    }
  }

  Future<void> _toggleAi(bool value) async {
    if (value && _apiKeyController.text.trim().isEmpty) {
      _showSnack('Enter and save an API key first.', isWarning: true);
      return;
    }
    await SettingsStorageService.instance.setAiEnabled(value);
    if (!mounted) return;
    setState(() => _aiEnabled = value);
  }

  void _showSnack(
    String message, {
    bool isSuccess = false,
    bool isError = false,
    bool isWarning = false,
  }) {
    Color? bg;
    if (isSuccess) bg = Colors.green[700];
    if (isError) bg = Colors.red[700];
    if (isWarning) bg = Colors.orange[700];
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: bg,
        duration: const Duration(seconds: 3),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return _Section(
      title: 'AI Validation (Gemini)',
      children: [
        if (_loading)
          const Padding(
            padding: EdgeInsets.all(16),
            child: Center(child: CircularProgressIndicator()),
          )
        else ...[
          // ── AI enabled toggle ──────────────────────────────────────────────
          SwitchListTile(
            secondary: Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: Colors.deepPurple.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(Icons.psychology,
                  color: Colors.deepPurple[700], size: 20),
            ),
            title: const Text('Enable AI Grading',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
            subtitle: Text(
              _aiEnabled
                  ? 'Spoken answers will be checked by Gemini'
                  : 'Manual grading only — AI not active',
              style: const TextStyle(fontSize: 12, color: Colors.grey),
            ),
            value: _aiEnabled,
            onChanged: _toggleAi,
            activeThumbColor: Colors.deepPurple[600],
          ),

          const Divider(height: 1, indent: 16, endIndent: 16),

          // ── API Key field ──────────────────────────────────────────────────
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: TextField(
              controller: _apiKeyController,
              obscureText: _obscureKey,
              decoration: InputDecoration(
                labelText: 'Gemini API Key',
                hintText: 'Paste your key here',
                helperText: 'Get a free key at aistudio.google.com/app/apikey',
                helperMaxLines: 2,
                border: const OutlineInputBorder(),
                isDense: true,
                suffixIcon: IconButton(
                  icon: Icon(
                      _obscureKey ? Icons.visibility : Icons.visibility_off),
                  tooltip: _obscureKey ? 'Show key' : 'Hide key',
                  onPressed: () => setState(() => _obscureKey = !_obscureKey),
                ),
              ),
              style: const TextStyle(fontSize: 13, fontFamily: 'monospace'),
            ),
          ),

          // ── Model name field ───────────────────────────────────────────────
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: TextField(
              controller: _modelController,
              decoration: const InputDecoration(
                labelText: 'Model Name',
                hintText: AiConstants.defaultModelName,
                helperText: 'Default: ${AiConstants.defaultModelName}',
                border: OutlineInputBorder(),
                isDense: true,
              ),
              style: const TextStyle(fontSize: 13),
            ),
          ),

          // ── Last test status ───────────────────────────────────────────────
          if (_lastTestStatus != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
              child: Row(
                children: [
                  Icon(
                    _lastTestStatus! ? Icons.check_circle : Icons.cancel,
                    size: 14,
                    color:
                        _lastTestStatus! ? Colors.green[700] : Colors.red[700],
                  ),
                  const SizedBox(width: 6),
                  Text(
                    _lastTestStatus!
                        ? 'Last test: passed'
                        : 'Last test: failed',
                    style: TextStyle(
                      fontSize: 12,
                      color: _lastTestStatus!
                          ? Colors.green[700]
                          : Colors.red[700],
                    ),
                  ),
                  if (_lastTestAt != null) ...[
                    const SizedBox(width: 4),
                    Text(
                      '(${_formatTestTime(_lastTestAt!)})',
                      style: const TextStyle(fontSize: 11, color: Colors.grey),
                    ),
                  ],
                ],
              ),
            ),

          // ── Action buttons ─────────────────────────────────────────────────
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            child: Row(
              children: [
                // Save
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _saving ? null : _saveSettings,
                    icon: _saving
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(
                                strokeWidth: 2, color: Colors.white))
                        : const Icon(Icons.save, size: 16),
                    label: const Text('Save'),
                    style: FilledButton.styleFrom(
                        backgroundColor: AppColors.primary),
                  ),
                ),
                const SizedBox(width: 8),
                // Test
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _testing ? null : _testConnection,
                    icon: _testing
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.wifi_tethering, size: 16),
                    label: const Text('Test'),
                  ),
                ),
                const SizedBox(width: 8),
                // Clear
                OutlinedButton(
                  onPressed:
                      _apiKeyController.text.isEmpty ? null : _clearApiKey,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.red[700],
                    side: BorderSide(color: Colors.red[300]!),
                  ),
                  child: const Text('Clear'),
                ),
              ],
            ),
          ),

          // ── Privacy notice ─────────────────────────────────────────────────
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Text(
              'Your API key is stored in Android\'s encrypted storage '
              '(Keystore) and never leaves this device except to call '
              'the Gemini API directly.',
              style: TextStyle(fontSize: 11, color: Colors.grey[500]),
            ),
          ),
        ],
      ],
    );
  }

  /// Format ISO-8601 timestamp as a human-readable relative time.
  String _formatTestTime(String iso) {
    try {
      final dt = DateTime.parse(iso);
      final diff = DateTime.now().difference(dt);
      if (diff.inMinutes < 1) return 'just now';
      if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
      if (diff.inHours < 24) return '${diff.inHours}h ago';
      return '${diff.inDays}d ago';
    } catch (_) {
      return '';
    }
  }
}

// ---------------------------------------------------------------------------
// Reusable section wrapper
// ---------------------------------------------------------------------------

class _Section extends StatelessWidget {
  final String title;
  final List<Widget> children;

  const _Section({required this.title, required this.children});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 6),
          child: Text(
            title.toUpperCase(),
            style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.bold,
                color: Colors.grey[600],
                letterSpacing: 1.0),
          ),
        ),
        Card(
          margin: const EdgeInsets.symmetric(horizontal: 12),
          elevation: 1,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          child: Column(children: children),
        ),
        const SizedBox(height: 4),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Individual settings tile
// ---------------------------------------------------------------------------

class _SettingsTile extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String title;
  final String subtitle;
  final Widget? trailing;
  final int subtitleMaxLines;

  const _SettingsTile({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.subtitle,
    this.trailing,
    this.subtitleMaxLines = 1,
  });

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: iconColor.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Icon(icon, color: iconColor, size: 20),
      ),
      title: Text(title,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
      subtitle: Text(
        subtitle,
        style: const TextStyle(fontSize: 12, color: Colors.grey),
        maxLines: subtitleMaxLines,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: trailing,
    );
  }
}
