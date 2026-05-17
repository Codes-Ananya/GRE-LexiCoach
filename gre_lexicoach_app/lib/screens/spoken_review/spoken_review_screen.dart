import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';

import '../../core/constants/ai_constants.dart';
import '../../core/constants/app_colors.dart';
import '../../core/constants/review_mode.dart';
import '../../core/services/gemini_validation_service.dart';
import '../../core/services/settings_storage_service.dart';
import '../../core/services/speech_recognition_service.dart';
import '../../data/models/ai_validation_result.dart';
import '../../data/models/user_word.dart';
import '../../data/models/word_sense.dart';
import '../../data/models/wordnet_entry.dart';
import '../../data/repositories/wordnet_repository.dart';
import '../../providers/user_word_provider.dart';

// ---------------------------------------------------------------------------
// Phase of the current card's review flow.
//
//   prompt      → user sees word, decides how to answer (speak / type / skip)
//   listening   → microphone is active, partial text shown live
//   recognized  → speech done or manually typed, editable text box visible
//   aiChecking  → answer submitted, AI validation request in flight
//   aiResult    → AI responded; shows feedback + Accept/Manual buttons
//   grading     → manual grading: definition shown, user rates themselves
// ---------------------------------------------------------------------------
enum _CardPhase { prompt, listening, recognized, aiChecking, aiResult, grading }

// ---------------------------------------------------------------------------
// SpokenReviewScreen
// ---------------------------------------------------------------------------

/// Handles both "Speak Meaning" and "Speak Sentence" review modes.
///
/// Flow per word (AI enabled):
///   1. Show word + prompt  →  user speaks (or types) an answer
///   2. Submit              →  AI checks the answer against WordNet data
///   3. AI result shown     →  "Accept AI Grade" applies auto-grade, OR
///                             "Grade Manually" falls back to self-rating
///   4. Advance to next word
///
/// Flow per word (AI disabled or unavailable):
///   Steps 1→2 skip to manual grading — same as Phase 5.
///
/// Manual typing is ALWAYS available as a fallback.
class SpokenReviewScreen extends StatefulWidget {
  final List<UserWord> words;
  final ReviewMode mode;
  final String title;

  const SpokenReviewScreen({
    super.key,
    required this.words,
    required this.mode,
    required this.title,
  });

  @override
  State<SpokenReviewScreen> createState() => _SpokenReviewScreenState();
}

class _SpokenReviewScreenState extends State<SpokenReviewScreen>
    with WidgetsBindingObserver {
  // ── Card navigation ────────────────────────────────────────────────────────
  int _currentIndex = 0;
  _CardPhase _phase = _CardPhase.prompt;

  // ── Speech engine ──────────────────────────────────────────────────────────
  final _speechService = SpeechRecognitionService();
  SpeechInitResult? _speechInitResult; // null while initializing
  bool _speechInitializing = true;

  // ── Answer text ───────────────────────────────────────────────────────────
  /// Holds the last partial or final text from the recognizer.
  String _recognizedText = '';

  /// Controller for the editable text field shown in the recognized phase.
  late TextEditingController _answerController;
  late FocusNode _textFocusNode;

  // ── AI state ──────────────────────────────────────────────────────────────
  /// Null until first submit — loaded lazily from SettingsStorageService.
  bool? _aiAvailable;

  /// The AI validation result for the current card (cleared on next word).
  AiValidationResult? _aiResult;

  // ── UI toggles ────────────────────────────────────────────────────────────
  bool _hintVisible = false;

  // ── Completion tracking ───────────────────────────────────────────────────
  int _skippedCount = 0;
  final Map<String, int> _resultCounts = {
    'Again': 0,
    'Hard': 0,
    'Good': 0,
    'Easy': 0,
  };

  // ── WordNet lookup ────────────────────────────────────────────────────────
  late Future<List<WordNetEntry>> _definitionFuture;
  final _wordNetRepo = WordNetRepository();

  // ---------------------------------------------------------------------------
  // Lifecycle
  // ---------------------------------------------------------------------------

  @override
  void initState() {
    super.initState();
    _answerController = TextEditingController();
    _textFocusNode = FocusNode();
    WidgetsBinding.instance.addObserver(this);
    _loadDefinitionForCurrent();
    _initSpeech();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _speechService.dispose();
    _answerController.dispose();
    _textFocusNode.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if ((state == AppLifecycleState.paused ||
            state == AppLifecycleState.inactive) &&
        _phase == _CardPhase.listening) {
      _handleListeningEnded();
    }
  }

  // ---------------------------------------------------------------------------
  // Helpers
  // ---------------------------------------------------------------------------

  UserWord get _currentWord => widget.words[_currentIndex];
  bool get _done => _currentIndex >= widget.words.length;
  bool get _speechReady =>
      _speechInitResult == SpeechInitResult.success && !_speechInitializing;

  void _loadDefinitionForCurrent() {
    if (!_done) {
      _definitionFuture = _wordNetRepo.lookupWord(_currentWord.normalizedWord);
    }
  }

  Future<void> _initSpeech() async {
    final result = await _speechService.initialize();
    if (mounted) {
      setState(() {
        _speechInitResult = result;
        _speechInitializing = false;
      });
    }
  }

  // ---------------------------------------------------------------------------
  // Speech actions
  // ---------------------------------------------------------------------------

  Future<void> _startListening() async {
    if (!_speechReady) return;
    setState(() {
      _phase = _CardPhase.listening;
      _recognizedText = '';
    });
    await _speechService.startListening(
      onResult: (text, isFinal) {
        if (mounted) setState(() => _recognizedText = text);
      },
      onDone: () {
        if (mounted) _handleListeningEnded();
      },
    );
  }

  Future<void> _stopListening() async {
    await _speechService.stopListening();
    _handleListeningEnded();
  }

  Future<void> _cancelListening() async {
    await _speechService.cancel();
    if (mounted) {
      setState(() {
        _phase = _CardPhase.prompt;
        _recognizedText = '';
      });
    }
  }

  void _handleListeningEnded() {
    if (!mounted || _phase != _CardPhase.listening) return;
    if (_recognizedText.trim().isNotEmpty) {
      setState(() {
        _phase = _CardPhase.recognized;
        _answerController.text = _recognizedText;
      });
    } else {
      setState(() {
        _phase = _CardPhase.prompt;
        _recognizedText = '';
      });
      _showSnack(
        'I could not hear anything. Please try again, or type your answer.',
        icon: Icons.mic_off,
      );
    }
  }

  // ---------------------------------------------------------------------------
  // Answer actions
  // ---------------------------------------------------------------------------

  void _switchToManualTyping() {
    setState(() {
      _phase = _CardPhase.recognized;
      _answerController.clear();
      _recognizedText = '';
    });
    Future.delayed(
        const Duration(milliseconds: 150), () => _textFocusNode.requestFocus());
  }

  /// Submit the answer — either via AI validation or directly to grading.
  Future<void> _submitAnswer() async {
    final text = _answerController.text.trim();
    if (text.isEmpty) {
      _showSnack('Please speak or type an answer before submitting.',
          isError: true);
      return;
    }

    // Load AI availability once per session (lazy).
    if (_aiAvailable == null) {
      final settings = await SettingsStorageService.instance.loadAll();
      final aiEnabled = (settings['aiEnabled'] as bool?) ?? false;
      final apiKey = (settings['apiKey'] as String?) ?? '';
      _aiAvailable = aiEnabled && apiKey.isNotEmpty;
    }

    if (_aiAvailable == true) {
      setState(() => _phase = _CardPhase.aiChecking);
      await _checkWithAi();
    } else {
      setState(() => _phase = _CardPhase.grading);
    }
  }

  /// Call the Gemini API to validate the user's answer.
  Future<void> _checkWithAi() async {
    try {
      // Load credentials (already validated in _submitAnswer).
      final settings = await SettingsStorageService.instance.loadAll();
      final apiKey = settings['apiKey'] as String;
      final modelName = (settings['modelName'] as String?)?.trim().isEmpty ==
              true
          ? AiConstants.defaultModelName
          : (settings['modelName'] as String?) ?? AiConstants.defaultModelName;

      // Load WordNet definition for the current word.
      final entries = await _definitionFuture;
      if (entries.isEmpty) {
        // No definition — fall back to manual grading.
        if (mounted) {
          setState(() => _phase = _CardPhase.grading);
          _showSnack('No WordNet entry found — please grade manually.');
        }
        return;
      }

      final entry = entries.first;
      final sense = entry.primarySense;
      final service =
          GeminiValidationService(apiKey: apiKey, modelName: modelName);
      final userText = _answerController.text.trim();

      AiValidationResult result;
      if (widget.mode == ReviewMode.spokenMeaning) {
        result = await service.validateMeaning(
          word: entry.word,
          partOfSpeech: entry.partOfSpeech,
          primaryDefinition: sense.definition,
          synonyms: sense.synonyms,
          antonyms: sense.antonyms,
          examples: sense.examples,
          userAnswerText: userText,
        );
      } else {
        result = await service.validateSentence(
          word: entry.word,
          partOfSpeech: entry.partOfSpeech,
          primaryDefinition: sense.definition,
          synonyms: sense.synonyms,
          examples: sense.examples,
          userSentenceText: userText,
        );
      }

      if (!mounted) return;

      if (result.result == 'error') {
        // AI failed — fall back silently to manual grading.
        setState(() => _phase = _CardPhase.grading);
        _showSnack('AI unavailable: ${result.feedback}  Grading manually.');
      } else {
        setState(() {
          _aiResult = result;
          _phase = _CardPhase.aiResult;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _phase = _CardPhase.grading);
        _showSnack('AI error — grading manually.', isError: false);
      }
    }
  }

  /// Rate the answer and apply spaced repetition.
  ///
  /// [aiFeedbackText] — optional AI result JSON from [AiValidationResult.toJsonString()].
  Future<void> _rateAnswer(String result, {String? aiFeedbackText}) async {
    _resultCounts[result] = (_resultCounts[result] ?? 0) + 1;

    await context.read<UserWordProvider>().reviewWordSpoken(
          _currentWord,
          result,
          widget.mode.historyType,
          _answerController.text.trim().isEmpty
              ? null
              : _answerController.text.trim(),
          aiFeedbackText: aiFeedbackText,
        );

    _advanceToNext();
  }

  /// Accept the AI's suggested grade.
  Future<void> _acceptAiGrade() async {
    final result = _aiResult;
    if (result == null) return;
    await _rateAnswer(result.autoGrade, aiFeedbackText: result.toJsonString());
  }

  void _skipWord() {
    _skippedCount++;
    _advanceToNext();
  }

  void _advanceToNext() {
    if (!mounted) return;
    setState(() {
      _currentIndex++;
      _phase = _CardPhase.prompt;
      _hintVisible = false;
      _recognizedText = '';
      _answerController.clear();
      _aiResult = null;
    });
    if (!_done) _loadDefinitionForCurrent();
  }

  // ---------------------------------------------------------------------------
  // Snack bar helper
  // ---------------------------------------------------------------------------

  void _showSnack(String message,
      {bool isError = false, IconData icon = Icons.info_outline}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(children: [
          Icon(icon, color: Colors.white, size: 18),
          const SizedBox(width: 8),
          Expanded(child: Text(message)),
        ]),
        backgroundColor: isError ? Colors.red[700] : Colors.blueGrey[700],
        duration: const Duration(seconds: 4),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (_phase == _CardPhase.listening) _speechService.cancel();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.title),
          backgroundColor: AppColors.primary,
          foregroundColor: Colors.white,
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
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Card layout
  // ---------------------------------------------------------------------------

  Widget _buildCard() {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Text(
            '${_currentIndex + 1} of ${widget.words.length}',
            style: const TextStyle(color: Colors.grey, fontSize: 13),
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildWordCard(),
                const SizedBox(height: 16),
                _buildPhaseContent(),
              ],
            ),
          ),
        ),
        _buildBottomActions(),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Word card — always visible at the top
  // ---------------------------------------------------------------------------

  Widget _buildWordCard() {
    final word = _currentWord;
    final statusColor = AppColors.forStatus(word.status);
    return Card(
      elevation: 3,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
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
            const SizedBox(height: 10),
            _StatusChip(status: word.status, color: statusColor),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Phase-specific content
  // ---------------------------------------------------------------------------

  Widget _buildPhaseContent() {
    switch (_phase) {
      case _CardPhase.prompt:
        return _buildPromptContent();
      case _CardPhase.listening:
        return _buildListeningContent();
      case _CardPhase.recognized:
        return _buildRecognizedContent();
      case _CardPhase.aiChecking:
        return _buildAiCheckingContent();
      case _CardPhase.aiResult:
        return _buildAiResultContent();
      case _CardPhase.grading:
        return _buildGradingContent();
    }
  }

  // ── PROMPT ─────────────────────────────────────────────────────────────────

  Widget _buildPromptContent() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          elevation: 1,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              children: [
                Icon(
                  widget.mode == ReviewMode.spokenMeaning
                      ? Icons.record_voice_over
                      : Icons.chat_bubble_outline,
                  size: 40,
                  color: AppColors.primary,
                ),
                const SizedBox(height: 12),
                Text(
                  widget.mode.prompt,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 16, color: Colors.black87),
                ),
              ],
            ),
          ),
        ),
        if (!_speechInitializing && !_speechReady) ...[
          const SizedBox(height: 12),
          _buildSpeechUnavailableNotice(),
        ],
        if (_hintVisible) ...[
          const SizedBox(height: 12),
          _buildHintCard(),
        ],
      ],
    );
  }

  Widget _buildSpeechUnavailableNotice() {
    String message;
    bool showSettingsButton = false;
    switch (_speechInitResult) {
      case SpeechInitResult.permissionDenied:
        message =
            'Microphone permission is required for voice review. Tap "Type Instead" to answer manually.';
        break;
      case SpeechInitResult.permissionPermanentlyDenied:
        message =
            'Microphone permission was denied. Go to device Settings to enable it, or type your answer below.';
        showSettingsButton = true;
        break;
      case SpeechInitResult.notAvailable:
        message =
            'Speech recognition is not available on this device. You can type your answer manually.';
        break;
      default:
        message = 'Voice not available. You can type your answer manually.';
    }
    return Card(
      color: Colors.orange[50],
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Icon(Icons.mic_off, color: Colors.orange[700], size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text(message,
                    style: TextStyle(fontSize: 13, color: Colors.orange[900])),
              ),
            ]),
            if (showSettingsButton) ...[
              const SizedBox(height: 8),
              TextButton.icon(
                onPressed: openAppSettings,
                icon: const Icon(Icons.settings, size: 16),
                label: const Text('Open Device Settings'),
                style: TextButton.styleFrom(
                    foregroundColor: Colors.orange[700],
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(0, 30)),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildHintCard() {
    return FutureBuilder<List<WordNetEntry>>(
      future: _definitionFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(
              child: Padding(
                  padding: EdgeInsets.all(16),
                  child: CircularProgressIndicator()));
        }
        final entries = snapshot.data ?? [];
        if (entries.isEmpty) {
          return const Card(
            child: Padding(
                padding: EdgeInsets.all(16),
                child: Text('No hint available.',
                    style: TextStyle(color: Colors.grey))),
          );
        }
        final sense = entries.first.primarySense;
        final isSpokenMeaning = widget.mode == ReviewMode.spokenMeaning;
        return Card(
          color: Colors.blue[50],
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isSpokenMeaning ? 'Hint' : 'Meaning',
                  style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                      color: AppColors.primary),
                ),
                const Divider(height: 14),
                if (isSpokenMeaning) ...[
                  _HintInfoRow(
                      label: 'Part of speech',
                      value: entries.first.partOfSpeech),
                  if (sense.synonyms.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    _ChipRowSmall(
                        label: 'Synonyms',
                        items: sense.synonyms,
                        textColor: AppColors.synonymText,
                        bgColor: AppColors.synonymBg),
                  ] else
                    const Text('No synonyms in WordNet.',
                        style: TextStyle(fontSize: 12, color: Colors.grey)),
                ],
                if (!isSpokenMeaning) ...[
                  Text(sense.definition, style: const TextStyle(fontSize: 14)),
                  if (sense.examples.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text('"${sense.examples.first}"',
                        style: const TextStyle(
                            fontStyle: FontStyle.italic,
                            color: Colors.black54,
                            fontSize: 12)),
                  ],
                  if (sense.synonyms.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    _ChipRowSmall(
                        label: 'Syn',
                        items: sense.synonyms,
                        textColor: AppColors.synonymText,
                        bgColor: AppColors.synonymBg),
                  ],
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  // ── LISTENING ───────────────────────────────────────────────────────────────

  Widget _buildListeningContent() {
    return Card(
      elevation: 1,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0.85, end: 1.0),
              duration: const Duration(milliseconds: 700),
              curve: Curves.easeInOut,
              builder: (_, scale, child) =>
                  Transform.scale(scale: scale, child: child),
              onEnd: () => setState(() {}),
              child: Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                  color: Colors.red.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                  border: Border.all(
                      color: Colors.red.withValues(alpha: 0.5), width: 2),
                ),
                child: const Icon(Icons.mic, size: 36, color: Colors.red),
              ),
            ),
            const SizedBox(height: 16),
            const Text('Listening… speak now',
                style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                    color: Colors.black87)),
            const SizedBox(height: 6),
            const Text('Tap "Stop" when you are done.',
                style: TextStyle(fontSize: 12, color: Colors.grey)),
            if (_recognizedText.isNotEmpty) ...[
              const SizedBox(height: 16),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.grey[100],
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(_recognizedText,
                    style:
                        const TextStyle(fontSize: 14, color: Colors.black54)),
              ),
            ],
          ],
        ),
      ),
    );
  }

  // ── RECOGNIZED ──────────────────────────────────────────────────────────────

  Widget _buildRecognizedContent() {
    final isTyped = _recognizedText.isEmpty && _answerController.text.isEmpty;
    return Card(
      elevation: 1,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              const Icon(Icons.edit_note, color: AppColors.primary, size: 18),
              const SizedBox(width: 6),
              Text(
                isTyped ? 'Type your answer below' : 'Your answer:',
                style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                    color: AppColors.primary),
              ),
            ]),
            const SizedBox(height: 10),
            TextField(
              controller: _answerController,
              focusNode: _textFocusNode,
              maxLines: 4,
              minLines: 2,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                hintText: widget.mode == ReviewMode.spokenMeaning
                    ? 'e.g. using very few words…'
                    : 'e.g. Her laconic reply surprised everyone…',
                border:
                    OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                contentPadding: const EdgeInsets.all(12),
              ),
              style: const TextStyle(fontSize: 15),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 6),
            const Text('You can edit the text before submitting.',
                style: TextStyle(fontSize: 11, color: Colors.grey)),
          ],
        ),
      ),
    );
  }

  // ── AI CHECKING ─────────────────────────────────────────────────────────────

  Widget _buildAiCheckingContent() {
    return Card(
      elevation: 1,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: const Padding(
        padding: EdgeInsets.all(40),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 20),
            Text(
              'AI is checking your answer…',
              style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                  color: Colors.black87),
            ),
            SizedBox(height: 6),
            Text(
              'This usually takes 2–5 seconds.',
              style: TextStyle(fontSize: 12, color: Colors.grey),
            ),
          ],
        ),
      ),
    );
  }

  // ── AI RESULT ───────────────────────────────────────────────────────────────

  Widget _buildAiResultContent() {
    final result = _aiResult;
    if (result == null) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildYourAnswerCard(),
        const SizedBox(height: 12),
        _AiResultCard(result: result),
        const SizedBox(height: 12),
        _buildDefinitionForGrading(),
      ],
    );
  }

  // ── GRADING ─────────────────────────────────────────────────────────────────

  Widget _buildGradingContent() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildYourAnswerCard(),
        const SizedBox(height: 12),
        _buildDefinitionForGrading(),
      ],
    );
  }

  Widget _buildYourAnswerCard() {
    final text = _answerController.text.trim();
    return Card(
      elevation: 1,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Your answer',
                style: TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 12,
                    color: Colors.grey,
                    letterSpacing: 0.3)),
            const SizedBox(height: 6),
            Text(
              text.isEmpty ? '(no answer provided)' : text,
              style: TextStyle(
                  fontSize: 14,
                  color: text.isEmpty ? Colors.grey : Colors.black87,
                  fontStyle:
                      text.isEmpty ? FontStyle.italic : FontStyle.normal),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDefinitionForGrading() {
    return FutureBuilder<List<WordNetEntry>>(
      future: _definitionFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Card(
            child: Padding(
                padding: EdgeInsets.all(20),
                child: Center(child: CircularProgressIndicator())),
          );
        }
        final entries = snapshot.data ?? [];
        if (entries.isEmpty) {
          return const Card(
            child: Padding(
                padding: EdgeInsets.all(16),
                child: Text('No definition found in WordNet.',
                    style: TextStyle(color: Colors.grey))),
          );
        }
        return _GradingDefinitionCard(entry: entries.first);
      },
    );
  }

  // ---------------------------------------------------------------------------
  // Bottom action buttons
  // ---------------------------------------------------------------------------

  Widget _buildBottomActions() {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
      decoration: const BoxDecoration(
        color: Colors.white,
        boxShadow: [
          BoxShadow(color: Colors.black12, blurRadius: 8, offset: Offset(0, -2))
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          switch (_phase) {
            _CardPhase.prompt => _buildPromptButtons(),
            _CardPhase.listening => _buildListeningButtons(),
            _CardPhase.recognized => _buildRecognizedButtons(),
            _CardPhase.aiChecking => const SizedBox(
                height: 48,
                child: Center(
                    child: Text('Waiting for AI…',
                        style: TextStyle(color: Colors.grey)))),
            _CardPhase.aiResult => _buildAiResultButtons(),
            _CardPhase.grading => _buildGradingButtons(),
          },
        ],
      ),
    );
  }

  // ── Prompt buttons ──────────────────────────────────────────────────────────

  Widget _buildPromptButtons() {
    final isMicLoading = _speechInitializing;
    final micAvailable = _speechReady;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              flex: 3,
              child: ElevatedButton.icon(
                onPressed: isMicLoading
                    ? null
                    : (micAvailable ? _startListening : null),
                icon: isMicLoading
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.white))
                    : const Icon(Icons.mic),
                label: Text(isMicLoading ? 'Initializing…' : 'Start Speaking'),
                style: ElevatedButton.styleFrom(
                  backgroundColor:
                      micAvailable ? Colors.red[600] : Colors.grey[300],
                  foregroundColor: micAvailable ? Colors.white : Colors.grey,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10)),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: 2,
              child: OutlinedButton.icon(
                onPressed: _switchToManualTyping,
                icon: const Icon(Icons.keyboard, size: 18),
                label: const Text('Type Instead'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.primary,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10)),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextButton.icon(
                onPressed: () => setState(() => _hintVisible = !_hintVisible),
                icon: Icon(
                  _hintVisible ? Icons.visibility_off : Icons.lightbulb_outline,
                  size: 16,
                ),
                label: Text(
                    _hintVisible ? 'Hide Hint' : widget.mode.hintButtonLabel),
                style: TextButton.styleFrom(foregroundColor: Colors.amber[800]),
              ),
            ),
            Expanded(
              child: TextButton.icon(
                onPressed: _skipWord,
                icon: const Icon(Icons.skip_next, size: 16),
                label: const Text('Skip'),
                style: TextButton.styleFrom(foregroundColor: Colors.grey[600]),
              ),
            ),
          ],
        ),
      ],
    );
  }

  // ── Listening buttons ───────────────────────────────────────────────────────

  Widget _buildListeningButtons() {
    return Row(
      children: [
        Expanded(
          flex: 3,
          child: ElevatedButton.icon(
            onPressed: _stopListening,
            icon: const Icon(Icons.stop_circle_outlined),
            label: const Text('Stop Listening', style: TextStyle(fontSize: 15)),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red[700],
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10)),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          flex: 2,
          child: OutlinedButton.icon(
            onPressed: _cancelListening,
            icon: const Icon(Icons.cancel_outlined, size: 18),
            label: const Text('Cancel'),
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.grey[700],
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10)),
            ),
          ),
        ),
      ],
    );
  }

  // ── Recognized buttons ──────────────────────────────────────────────────────

  Widget _buildRecognizedButtons() {
    final hasText = _answerController.text.trim().isNotEmpty;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: double.infinity,
          child: ElevatedButton.icon(
            onPressed: hasText ? _submitAnswer : null,
            icon: const Icon(Icons.check_circle_outline),
            label: const Text('Submit Answer', style: TextStyle(fontSize: 16)),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10)),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed:
                    _speechReady ? _startListening : _switchToManualTyping,
                icon: Icon(
                  _speechReady ? Icons.mic : Icons.keyboard,
                  size: 16,
                ),
                label: Text(_speechReady ? 'Try Again' : 'Retype'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.primary,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10)),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextButton.icon(
                onPressed: _skipWord,
                icon: const Icon(Icons.skip_next, size: 16),
                label: const Text('Skip'),
                style: TextButton.styleFrom(foregroundColor: Colors.grey[600]),
              ),
            ),
          ],
        ),
      ],
    );
  }

  // ── AI result buttons ────────────────────────────────────────────────────────

  Widget _buildAiResultButtons() {
    final result = _aiResult;
    if (result == null) return const SizedBox.shrink();

    final autoGradeLabel = result.autoGrade; // e.g. 'Easy', 'Good', …
    final autoGradeColor = _colorForGrade(autoGradeLabel);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Accept AI grade (prominent, colored by grade)
        SizedBox(
          width: double.infinity,
          child: ElevatedButton.icon(
            onPressed: _acceptAiGrade,
            icon: const Icon(Icons.auto_awesome, size: 18),
            label: Text(
              'Accept AI Grade: $autoGradeLabel',
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: autoGradeColor,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10)),
            ),
          ),
        ),
        const SizedBox(height: 8),
        // Grade manually (fall back to self-rating)
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            onPressed: () => setState(() => _phase = _CardPhase.grading),
            icon: const Icon(Icons.edit, size: 16),
            label: const Text('Grade Manually Instead'),
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.grey[700],
              padding: const EdgeInsets.symmetric(vertical: 12),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10)),
            ),
          ),
        ),
      ],
    );
  }

  // ── Grading buttons ─────────────────────────────────────────────────────────

  Widget _buildGradingButtons() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text(
          'How well did you know this?',
          style: TextStyle(fontSize: 12, color: Colors.grey),
        ),
        const SizedBox(height: 10),
        Row(children: [
          _ResultButton(
              label: 'Again',
              subtitle: 'Tomorrow',
              color: Colors.red[400]!,
              onTap: () => _rateAnswer('Again')),
          const SizedBox(width: 8),
          _ResultButton(
              label: 'Hard',
              subtitle: 'Tomorrow',
              color: Colors.orange[600]!,
              onTap: () => _rateAnswer('Hard')),
          const SizedBox(width: 8),
          _ResultButton(
              label: 'Good',
              subtitle: '3 days',
              color: Colors.blue[500]!,
              onTap: () => _rateAnswer('Good')),
          const SizedBox(width: 8),
          _ResultButton(
              label: 'Easy',
              subtitle: '7 days',
              color: Colors.green[600]!,
              onTap: () => _rateAnswer('Easy')),
        ]),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Helpers
  // ---------------------------------------------------------------------------

  Color _colorForGrade(String grade) {
    switch (grade) {
      case 'Easy':
        return Colors.green[600]!;
      case 'Good':
        return Colors.blue[500]!;
      case 'Hard':
        return Colors.orange[600]!;
      default:
        return Colors.red[400]!; // Again
    }
  }

  // ---------------------------------------------------------------------------
  // Completion screen
  // ---------------------------------------------------------------------------

  Widget _buildCompletion() {
    final total = widget.words.length;
    final reviewed = total - _skippedCount;

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.celebration, size: 72, color: AppColors.primary),
            const SizedBox(height: 20),
            Text(
              '${widget.mode.label} Complete!',
              style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                  color: AppColors.primary),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 6),
            Text(
              '$reviewed reviewed, $_skippedCount skipped',
              style: const TextStyle(color: Colors.grey, fontSize: 15),
            ),
            const SizedBox(height: 28),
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
                    if (_skippedCount > 0)
                      _SummaryCount(
                          label: 'Skip',
                          count: _skippedCount,
                          color: Colors.grey),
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
// AI Result Card
// ---------------------------------------------------------------------------

class _AiResultCard extends StatelessWidget {
  final AiValidationResult result;
  const _AiResultCard({required this.result});

  @override
  Widget build(BuildContext context) {
    final (color, icon, label) = switch (result.result) {
      'correct' => (Colors.green[700]!, Icons.check_circle, 'Correct'),
      'almost' => (Colors.orange[700]!, Icons.adjust, 'Almost'),
      _ => (Colors.red[700]!, Icons.cancel, 'Wrong'),
    };

    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: color.withValues(alpha: 0.4)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header row: AI result badge + score
            Row(children: [
              Icon(Icons.auto_awesome, size: 16, color: Colors.deepPurple[600]),
              const SizedBox(width: 6),
              const Text('AI Feedback',
                  style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: Colors.grey,
                      letterSpacing: 0.3)),
              const Spacer(),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: color.withValues(alpha: 0.5)),
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(icon, size: 14, color: color),
                  const SizedBox(width: 4),
                  Text(label,
                      style: TextStyle(
                          color: color,
                          fontWeight: FontWeight.bold,
                          fontSize: 13)),
                ]),
              ),
              const SizedBox(width: 8),
              Text('${result.score}/100',
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: Colors.grey[700])),
            ]),

            const Divider(height: 16),

            // Feedback text
            Text(
              result.feedback,
              style: const TextStyle(fontSize: 14, color: Colors.black87),
            ),

            // Better answer (if provided)
            if (result.betterAnswer != null &&
                result.betterAnswer!.isNotEmpty) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.blue[50],
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Better answer:',
                        style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: Colors.blue[800])),
                    const SizedBox(height: 4),
                    Text(result.betterAnswer!,
                        style: const TextStyle(
                            fontSize: 13, fontStyle: FontStyle.italic)),
                  ],
                ),
              ),
            ],

            // Suggested grade chip
            const SizedBox(height: 10),
            Row(children: [
              Text('Suggested grade: ',
                  style: TextStyle(
                      fontSize: 12,
                      color: Colors.grey[600],
                      fontWeight: FontWeight.w500)),
              Text(result.autoGrade,
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: _gradeColor(result.autoGrade))),
            ]),
          ],
        ),
      ),
    );
  }

  Color _gradeColor(String grade) {
    switch (grade) {
      case 'Easy':
        return Colors.green[700]!;
      case 'Good':
        return Colors.blue[600]!;
      case 'Hard':
        return Colors.orange[700]!;
      default:
        return Colors.red[600]!;
    }
  }
}

// ---------------------------------------------------------------------------
// Definition card used in the grading phase
// ---------------------------------------------------------------------------

class _GradingDefinitionCard extends StatefulWidget {
  final WordNetEntry entry;
  const _GradingDefinitionCard({required this.entry});

  @override
  State<_GradingDefinitionCard> createState() => _GradingDefinitionCardState();
}

class _GradingDefinitionCardState extends State<_GradingDefinitionCard> {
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
              'ACTUAL DEFINITION',
              style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  color: Colors.grey,
                  letterSpacing: 0.8),
            ),
            const Divider(height: 14),
            ...senses.map((s) => _SenseBlockLocal(sense: s)),
            if (entry.senses.length > 1)
              TextButton(
                onPressed: () => setState(() => _showAll = !_showAll),
                child: Text(
                  _showAll
                      ? 'Show primary only'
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
// Small shared display widgets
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

class _SummaryCount extends StatelessWidget {
  final String label;
  final int count;
  final Color color;

  const _SummaryCount(
      {required this.label, required this.count, required this.color});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          count.toString(),
          style: TextStyle(
              fontSize: 26, fontWeight: FontWeight.bold, color: color),
        ),
        const SizedBox(height: 2),
        Text(label, style: TextStyle(fontSize: 11, color: color)),
      ],
    );
  }
}

class _HintInfoRow extends StatelessWidget {
  final String label;
  final String value;
  const _HintInfoRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(children: [
        Text('$label: ',
            style: const TextStyle(
                fontSize: 12, color: Colors.grey, fontWeight: FontWeight.w600)),
        Text(value,
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500)),
      ]),
    );
  }
}

class _ChipRowSmall extends StatelessWidget {
  final String label;
  final List<String> items;
  final Color textColor;
  final Color bgColor;

  const _ChipRowSmall({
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

class _SenseBlockLocal extends StatelessWidget {
  final WordSense sense;
  const _SenseBlockLocal({required this.sense});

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
            _ChipRowSmall(
                label: 'Syn',
                items: sense.synonyms,
                textColor: AppColors.synonymText,
                bgColor: AppColors.synonymBg),
          ],
        ],
      ),
    );
  }
}
