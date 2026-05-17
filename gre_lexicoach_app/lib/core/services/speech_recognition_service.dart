import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

// ---------------------------------------------------------------------------
// Result type returned by initialize()
// ---------------------------------------------------------------------------

/// Describes what happened when we tried to start the speech recognizer.
///
/// The UI uses this to show the right error message or proceed normally.
enum SpeechInitResult {
  /// Microphone permission granted and STT engine is ready to use.
  success,

  /// User tapped "Deny" on the permission dialog.
  permissionDenied,

  /// User tapped "Don't ask again" — app must direct them to device Settings.
  permissionPermanentlyDenied,

  /// The device does not have a speech recognition service installed.
  notAvailable,
}

// ---------------------------------------------------------------------------
// SpeechRecognitionService
// ---------------------------------------------------------------------------

/// Wraps the speech_to_text package with a simple, error-safe interface.
///
/// How to use:
///   1. Create ONE instance per review session (store it in State).
///   2. Call [initialize] once — this requests microphone permission and
///      warms up the speech engine. Result tells you whether voice is usable.
///   3. Call [startListening] when the user taps the microphone button.
///      Provide [onResult] (called for each partial/final recognition) and
///      [onDone] (called when the session ends for any reason).
///   4. Call [stopListening] if the user taps "Stop Listening".
///   5. Call [dispose] when the widget is disposed.
///
/// This class does NOT touch Flutter widgets — pure service logic only.
class SpeechRecognitionService {
  final SpeechToText _speech = SpeechToText();

  /// True after [initialize] succeeds.
  bool _initialized = false;

  /// True while the recognizer is actively capturing audio.
  bool get isListening => _speech.isListening;

  /// True if the engine was successfully initialized.
  bool get isAvailable => _initialized;

  // Per-session done handler — updated on each [startListening] call.
  // Stored here so the onStatus callback (set in initialize) can call it.
  VoidCallback? _onSessionDone;
  bool _sessionDoneFired = false;

  // ---------------------------------------------------------------------------
  // Initialize
  // ---------------------------------------------------------------------------

  /// Request the RECORD_AUDIO permission and initialize the STT engine.
  ///
  /// Returns a [SpeechInitResult] the UI can use to show appropriate feedback.
  /// Safe to call multiple times — re-initialization is a no-op if already ready.
  Future<SpeechInitResult> initialize() async {
    // If already initialized, return immediately.
    if (_initialized) return SpeechInitResult.success;

    try {
      // ── Step 1: Request microphone permission ──────────────────────────────
      final permStatus = await Permission.microphone.request();

      if (permStatus.isPermanentlyDenied) {
        return SpeechInitResult.permissionPermanentlyDenied;
      }
      if (permStatus.isDenied) {
        return SpeechInitResult.permissionDenied;
      }

      // ── Step 2: Initialize the speech_to_text engine ──────────────────────
      // onError fires if the recognizer encounters a hardware/network error.
      // onStatus fires on state changes: 'listening', 'notListening', 'done'.
      _initialized = await _speech.initialize(
        onError: _onError,
        onStatus: _onStatus,
        debugLogging: kDebugMode,
      );

      return _initialized
          ? SpeechInitResult.success
          : SpeechInitResult.notAvailable;
    } catch (e) {
      debugPrint('[SpeechService] Initialize error: $e');
      return SpeechInitResult.notAvailable;
    }
  }

  // ---------------------------------------------------------------------------
  // Listening
  // ---------------------------------------------------------------------------

  /// Start a listening session.
  ///
  /// [onResult] is called repeatedly with the currently recognized text.
  ///   - [isFinal] = false  → partial result (update the UI live)
  ///   - [isFinal] = true   → final result (speech paused or stopped)
  ///
  /// [onDone] is called exactly ONCE when the session ends, regardless of
  /// whether it was stopped manually, via timeout, or due to silence.
  ///
  /// [listenFor] — hard maximum duration before auto-stop (default 60 s).
  /// [pauseFor]  — silence duration before auto-stop (default 3 s).
  Future<void> startListening({
    required void Function(String text, bool isFinal) onResult,
    required VoidCallback onDone,
    Duration listenFor = const Duration(seconds: 60),
    Duration pauseFor = const Duration(seconds: 3),
  }) async {
    if (!_initialized) return;

    // If already listening, stop the previous session first.
    if (_speech.isListening) {
      await _speech.cancel();
    }

    // Register the done callback for this session.
    _onSessionDone = onDone;
    _sessionDoneFired = false;

    try {
      await _speech.listen(
        onResult: (SpeechRecognitionResult result) {
          onResult(result.recognizedWords, result.finalResult);
          // Fire done as soon as we get a confirmed final result.
          if (result.finalResult) _fireDone();
        },
        listenFor: listenFor,
        pauseFor: pauseFor,
        listenOptions: SpeechListenOptions(
          partialResults: true,
          cancelOnError: false,
        ),
      );
    } catch (e) {
      debugPrint('[SpeechService] startListening error: $e');
      // Something went wrong starting the recognizer — tell the UI.
      _fireDone();
    }
  }

  /// Stop the recognizer gracefully (keeps the last recognized text).
  /// The [onDone] callback from [startListening] will be called afterward.
  Future<void> stopListening() async {
    try {
      if (_speech.isListening) await _speech.stop();
    } catch (e) {
      debugPrint('[SpeechService] stopListening error: $e');
    }
  }

  /// Cancel the recognizer and discard any partial result.
  Future<void> cancel() async {
    try {
      if (_speech.isListening) await _speech.cancel();
      // Discard session callbacks so no stale onDone fires later.
      _onSessionDone = null;
      _sessionDoneFired = true;
    } catch (e) {
      debugPrint('[SpeechService] cancel error: $e');
    }
  }

  /// Release resources. Must be called from the widget's dispose().
  void dispose() {
    cancel();
  }

  // ---------------------------------------------------------------------------
  // Private helpers
  // ---------------------------------------------------------------------------

  /// Fire the session's done callback exactly once.
  void _fireDone() {
    if (!_sessionDoneFired) {
      _sessionDoneFired = true;
      _onSessionDone?.call();
    }
  }

  /// Called by the STT engine when an error occurs mid-session.
  void _onError(SpeechRecognitionError error) {
    debugPrint(
        '[SpeechService] Error: ${error.errorMsg} permanent=${error.permanent}');
    // Transition the UI out of the "listening" state.
    _fireDone();
  }

  /// Called by the STT engine when its status changes.
  ///
  /// Status values:
  ///   'listening'     — microphone is open and receiving audio
  ///   'notListening'  — microphone is closed (after stop() or cancel())
  ///   'done'          — session fully complete
  void _onStatus(String status) {
    debugPrint('[SpeechService] Status: $status');
    if (status == SpeechToText.doneStatus ||
        status == SpeechToText.notListeningStatus) {
      // The engine stopped on its own (silence timeout, listenFor reached,
      // or stop() was called). Ensure the UI gets notified.
      _fireDone();
    }
  }
}
