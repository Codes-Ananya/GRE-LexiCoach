/// AI-related constants for GRE LexiCoach Phase 6.
///
/// All Gemini-specific defaults live here so they are easy to update
/// without digging through service or UI files.
class AiConstants {
  AiConstants._();

  // ---------------------------------------------------------------------------
  // Model
  // ---------------------------------------------------------------------------

  /// Default Gemini model used for validation prompts.
  ///
  /// This is a lightweight, low-cost model that is well-suited to the
  /// short classification prompts used here (meaning check, sentence check).
  /// The user can override this in Settings → AI → Model Name.
  ///
  /// Other options to try:
  ///   gemini-2.0-flash       — slightly heavier, still free tier
  ///   gemini-1.5-flash       — older fallback
  static const String defaultModelName = 'gemini-2.5-flash-lite';

  // ---------------------------------------------------------------------------
  // Timeouts
  // ---------------------------------------------------------------------------

  /// How long to wait for a Gemini response before giving up.
  static const Duration requestTimeout = Duration(seconds: 30);

  /// Shorter timeout used for the "Test Connection" button.
  static const Duration testTimeout = Duration(seconds: 15);

  // ---------------------------------------------------------------------------
  // Auto-grade thresholds
  // ---------------------------------------------------------------------------

  /// AI score (0–100) at or above which a 'correct' result maps to Easy.
  static const int easyThreshold = 85;

  /// AI score below [easyThreshold] where a 'correct' result maps to Good.
  /// (Anything from 80 to 84 is Good; anything below 80 maps via result.)
  static const int goodThreshold = 80;

  // ---------------------------------------------------------------------------
  // SharedPreferences keys (non-sensitive settings)
  // ---------------------------------------------------------------------------

  static const String keyModelName = 'gemini_model_name';
  static const String keyAiEnabled = 'ai_validation_enabled';
  static const String keyLastTestStatus = 'last_ai_test_status';
  static const String keyLastTestAt = 'last_ai_test_at';

  // ---------------------------------------------------------------------------
  // FlutterSecureStorage key (sensitive)
  // ---------------------------------------------------------------------------

  static const String keyApiKey = 'gemini_api_key';
}
